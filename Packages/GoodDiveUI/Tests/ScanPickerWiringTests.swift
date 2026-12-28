import Foundation
import Testing
import GoodDiveDomain
import GoodDiveImport
@testable import GoodDiveUI

private let fixedDate = Date(timeIntervalSince1970: 1_800_000_000)

private func handshakeEvents(serial: String) throws -> [FakeBleTransport.Event] {
    let payloads: [[UInt8]] = [
        [0x62, 0x80, 0x10] + Array(serial.utf8),
        [0x62, 0x80, 0x11] + Array("V105 Classic".utf8),
        [0x62, 0x80, 0x60, 0x0D],
        [0x62, 0x80, 0x21, 0x01, 0x80, 0x00, 0x00, 0x00, 0x00, 0x02, 0x00, 0x80],
    ]
    return try payloads.flatMap { payload -> [FakeBleTransport.Event] in
        let packet = Data([0x01, 0xFF, UInt8(payload.count + 1), 0x00]) + Data(payload)
        return try BleSegmentation.encodeSegments(frame: SLIP.encode(packet), payloadSize: 75)
            .map { .notification($0) }
    }
}

/// Scripted central: returns a fixed scan result and a transport per
/// peripheral identifier, recording what the session asked it to do.
private actor FakeBleCentral: BleCentral {
    let discoveries: [PeripheralDiscovery]
    let transports: [String: FakeBleTransport]
    private(set) var scanCount = 0
    private(set) var connectedIdentifiers: [String] = []

    init(discoveries: [PeripheralDiscovery], transports: [String: FakeBleTransport] = [:]) {
        self.discoveries = discoveries
        self.transports = transports
    }

    func environmentState() async -> ImportEnvironmentState { .ready }

    func scan(timeout: Duration) async throws -> [PeripheralDiscovery] {
        scanCount += 1
        return discoveries
    }

    func connect(identifier: String, timeout: Duration) async throws -> any BleTransport {
        connectedIdentifiers.append(identifier)
        guard let transport = transports[identifier] else {
            throw ImportFailure.connectionTimeout
        }
        return transport
    }

    func openBluetoothSettings() async {}
}

private actor ChoiceRecorder {
    private(set) var offersShown: [[PeripheralOffer]] = []
    private let answer: String?

    init(answer: String?) {
        self.answer = answer
    }

    func choose(_ offers: [PeripheralOffer]) -> String? {
        offersShown.append(offers)
        return answer
    }
}

/// Fake-central wiring of the scan picker and preferred computer (#87,
/// ADR-0016): nothing connects until the scan policy or the diver decides.
@Suite("Scan picker session wiring")
struct ScanPickerWiringTests {
    private let near = PeripheralDiscovery(identifier: "peripheral-a", rssi: -42)
    private let far = PeripheralDiscovery(identifier: "peripheral-b", rssi: -67)

    private func makePreferences() -> (PeripheralPreferences, UserDefaults, String) {
        let suite = "ScanPickerWiringTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return (PeripheralPreferences(defaults: defaults), defaults, suite)
    }

    private func makeSession(
        store: InMemoryGoodDiveStore,
        central: FakeBleCentral,
        preferences: PeripheralPreferences,
        name: @escaping @Sendable (DiveComputerSerial) async -> String? = { _ in nil }
    ) -> PipelineImportSession {
        PipelineImportSession(
            pipeline: ImportPipeline(store: store, now: { fixedDate }),
            central: central,
            preferences: preferences,
            resolveComputerName: name,
            now: { fixedDate }
        )
    }

    @Test("two matching peripherals and no preference ask the diver and connect nothing")
    func twoMatchesNoPreferenceAsksAndConnectsNothing() async throws {
        let store = InMemoryGoodDiveStore()
        let (preferences, defaults, suite) = makePreferences()
        defer { defaults.removePersistentDomain(forName: suite) }
        let central = FakeBleCentral(
            discoveries: [near, far],
            transports: [
                "peripheral-a": FakeBleTransport(),
                "peripheral-b": FakeBleTransport(),
            ]
        )
        let chooser = ChoiceRecorder(answer: nil)
        let session = makeSession(store: store, central: central, preferences: preferences)

        let result = try await session.runImport(
            onProgress: { _ in },
            requestPeripheralChoice: { offers in await chooser.choose(offers) },
            requestComputerName: { _ in "Should not be used" }
        )

        #expect(result.wasCancelled)
        #expect(await central.scanCount == 1)
        #expect(await central.connectedIdentifiers.isEmpty)
        let shown = try #require(await chooser.offersShown.first)
        #expect(shown.map(\.identifier) == ["peripheral-a", "peripheral-b"])
        #expect(shown.map(\.signalText) == ["-42 dBm", "-67 dBm"])
        #expect(shown.allSatisfy { $0.displayName == "Unknown computer" })
        #expect(try await store.allDiveComputers().isEmpty)
    }

    @Test("the diver's choice connects that peripheral and records the identifier→serial map")
    func chosenPeripheralConnectsAndRecordsMap() async throws {
        let store = InMemoryGoodDiveStore()
        let serial = DiveComputerSerial("AB12CD34")
        try await store.setDiveComputerName("My Peregrine TX", for: serial)
        let (preferences, defaults, suite) = makePreferences()
        defer { defaults.removePersistentDomain(forName: suite) }
        // The identifier→serial map is only learned after an earlier connect.
        preferences.record(serial: serial, forPeripheral: "peripheral-b")
        let transport = FakeBleTransport(events: try handshakeEvents(serial: serial.rawValue))
        let central = FakeBleCentral(
            discoveries: [near, far],
            transports: ["peripheral-b": transport]
        )
        let chooser = ChoiceRecorder(answer: "peripheral-b")
        let session = makeSession(
            store: store,
            central: central,
            preferences: preferences,
            name: { _ in "My Peregrine TX" }
        )

        // Named computer proceeds past the guard; the manifest never arrives, so
        // the session times out after the serial has been read.
        do {
            _ = try await session.runImport(
                onProgress: { _ in },
                requestPeripheralChoice: { offers in await chooser.choose(offers) },
                requestComputerName: { _ in "Should not be used" }
            )
            Issue.record("expected manifest timeout")
        } catch let failure as ImportFailure {
            #expect(failure == .sessionTimeout(importedCount: 0))
        }

        #expect(await central.connectedIdentifiers == ["peripheral-b"])
        #expect(preferences.serial(forPeripheral: "peripheral-b") == serial)
        #expect(preferences.serial(forPeripheral: "peripheral-a") == nil)
        let shown = try #require(await chooser.offersShown.first)
        #expect(shown.first { $0.identifier == "peripheral-b" }?.displayName == "My Peregrine TX")
        #expect(shown.first { $0.identifier == "peripheral-a" }?.displayName == "Unknown computer")
    }

    @Test("a first connect learns the identifier→serial map for the next scan")
    func firstConnectLearnsMapForNextScan() async throws {
        let store = InMemoryGoodDiveStore()
        let serial = DiveComputerSerial("AB12CD34")
        try await store.setDiveComputerName("My Peregrine TX", for: serial)
        let (preferences, defaults, suite) = makePreferences()
        defer { defaults.removePersistentDomain(forName: suite) }
        #expect(preferences.serial(forPeripheral: "peripheral-a") == nil)
        let central = FakeBleCentral(
            discoveries: [near],
            transports: [
                "peripheral-a": FakeBleTransport(events: try handshakeEvents(serial: serial.rawValue))
            ]
        )
        let session = makeSession(store: store, central: central, preferences: preferences)

        _ = try? await session.runImport(
            onProgress: { _ in },
            requestPeripheralChoice: { _ in nil },
            requestComputerName: { _ in "Should not be used" }
        )

        #expect(preferences.serial(forPeripheral: "peripheral-a") == serial)
        let offers = PeripheralSelection.offers(
            for: [near],
            serial: { preferences.serial(forPeripheral: $0) },
            name: { _ in "My Peregrine TX" }
        )
        #expect(offers.first?.displayName == "My Peregrine TX")
    }

    @Test("a preferred peripheral in range connects to it without asking")
    func preferredPeripheralConnectsWithoutAsking() async throws {
        let store = InMemoryGoodDiveStore()
        try await store.setDiveComputerName("Backup", for: DiveComputerSerial("AB12CD34"))
        let (preferences, defaults, suite) = makePreferences()
        defer { defaults.removePersistentDomain(forName: suite) }
        preferences.setPreferredPeripheral("peripheral-b")
        let transport = FakeBleTransport(
            events: try handshakeEvents(serial: "AB12CD34")
        )
        let central = FakeBleCentral(
            discoveries: [near, far],
            transports: ["peripheral-b": transport]
        )
        let chooser = ChoiceRecorder(answer: "peripheral-a")
        let session = makeSession(store: store, central: central, preferences: preferences)

        _ = try? await session.runImport(
            onProgress: { _ in },
            requestPeripheralChoice: { offers in await chooser.choose(offers) },
            requestComputerName: { _ in "Should not be used" }
        )

        #expect(await central.connectedIdentifiers == ["peripheral-b"])
        #expect(await chooser.offersShown.isEmpty)
    }

    @Test("a single match with no preference connects as before")
    func singleMatchConnectsAsBefore() async throws {
        let store = InMemoryGoodDiveStore()
        try await store.setDiveComputerName("Solo", for: DiveComputerSerial("AB12CD34"))
        let (preferences, defaults, suite) = makePreferences()
        defer { defaults.removePersistentDomain(forName: suite) }
        let central = FakeBleCentral(
            discoveries: [near],
            transports: ["peripheral-a": FakeBleTransport(events: try handshakeEvents(serial: "AB12CD34"))]
        )
        let chooser = ChoiceRecorder(answer: nil)
        let session = makeSession(store: store, central: central, preferences: preferences)

        _ = try? await session.runImport(
            onProgress: { _ in },
            requestPeripheralChoice: { offers in await chooser.choose(offers) },
            requestComputerName: { _ in "Should not be used" }
        )

        #expect(await central.connectedIdentifiers == ["peripheral-a"])
        #expect(await chooser.offersShown.isEmpty)
    }

    @Test("the preferred computer label resolves through the map and clears")
    func preferredLabelResolvesAndClears() async throws {
        let store = InMemoryGoodDiveStore()
        let serial = DiveComputerSerial("AB12CD34")
        let (preferences, defaults, suite) = makePreferences()
        defer { defaults.removePersistentDomain(forName: suite) }
        preferences.record(serial: serial, forPeripheral: "peripheral-b")
        preferences.setPreferredPeripheral("peripheral-b")
        let session = makeSession(
            store: store,
            central: FakeBleCentral(discoveries: []),
            preferences: preferences,
            name: { _ in "My Peregrine TX" }
        )

        #expect(await session.preferredComputerLabel() == "My Peregrine TX")

        await session.clearPreferredComputer()
        #expect(await session.preferredComputerLabel() == nil)
        #expect(preferences.preferredPeripheral == nil)
    }

    @Test("a preferred peripheral with no recorded serial yet shows a generic label")
    func preferredLabelWithoutSerial() async {
        let (preferences, defaults, suite) = makePreferences()
        defer { defaults.removePersistentDomain(forName: suite) }
        preferences.setPreferredPeripheral("peripheral-new")
        let session = makeSession(
            store: InMemoryGoodDiveStore(),
            central: FakeBleCentral(discoveries: []),
            preferences: preferences
        )

        #expect(await session.preferredComputerLabel() == "Preferred computer")
    }

    @Test("the production session resolves picker names from the registry")
    func productionWiringResolvesRegistryNames() async throws {
        let store = InMemoryGoodDiveStore()
        let serial = DiveComputerSerial("AB12CD34")
        try await store.setDiveComputerName("My Peregrine TX", for: serial)
        let (preferences, defaults, suite) = makePreferences()
        defer { defaults.removePersistentDomain(forName: suite) }
        preferences.record(serial: serial, forPeripheral: "peripheral-b")
        let central = FakeBleCentral(
            discoveries: [near, far],
            transports: ["peripheral-b": FakeBleTransport()]
        )
        let session = ImportSessionDefaults.makeSessionDriver(
            store: store,
            central: central,
            diagnosticsLog: ImportDiagnosticsLog(),
            preferences: preferences
        )
        let chooser = ChoiceRecorder(answer: nil)

        _ = try? await session.runImport(
            onProgress: { _ in },
            requestPeripheralChoice: { offers in await chooser.choose(offers) },
            requestComputerName: { _ -> String? in nil }
        )

        let shown = try #require(await chooser.offersShown.first)
        #expect(shown.first { $0.identifier == "peripheral-b" }?.displayName == "My Peregrine TX")
    }

    @Test("no matching peripherals fails with the bounded connect guidance")
    func noMatchesFailsWithConnectTimeout() async throws {
        let store = InMemoryGoodDiveStore()
        let (preferences, defaults, suite) = makePreferences()
        defer { defaults.removePersistentDomain(forName: suite) }
        let central = FakeBleCentral(discoveries: [])
        let chooser = ChoiceRecorder(answer: nil)
        let session = makeSession(store: store, central: central, preferences: preferences)

        do {
            _ = try await session.runImport(
                onProgress: { _ in },
                requestPeripheralChoice: { offers in await chooser.choose(offers) },
                requestComputerName: { _ in "Should not be used" }
            )
            Issue.record("expected connection timeout")
        } catch let failure as ImportFailure {
            #expect(failure == .connectionTimeout)
        }

        #expect(await central.connectedIdentifiers.isEmpty)
        #expect(await chooser.offersShown.isEmpty)
    }
}
