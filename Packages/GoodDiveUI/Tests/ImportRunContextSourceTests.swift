import Foundation
import Testing
import GoodDiveDomain
import GoodDiveImport
@testable import GoodDiveUI

private let fixedDate = Date(timeIntervalSince1970: 1_800_000_000)

private let testContext = ImportRunContext(
    appVersion: "1.2.3 (456)",
    osVersion: "Version 18.0 (Build 22A3354)",
    deviceName: "Michael's Studio"
)

private func deviceEvents(_ payloads: [[UInt8]]) throws -> [FakeBleTransport.Event] {
    try payloads.flatMap { payload -> [FakeBleTransport.Event] in
        let packet = Data([0x01, 0xFF, UInt8(payload.count + 1), 0x00]) + Data(payload)
        return try BleSegmentation.encodeSegments(frame: SLIP.encode(packet), payloadSize: 75)
            .map { .notification($0) }
    }
}

/// An import that completes with zero dives: handshake then an empty manifest.
private func completedImportEvents(serial: String = "00000000") throws -> [FakeBleTransport.Event] {
    let handshake: [[UInt8]] = [
        [0x62, 0x80, 0x10] + Array(serial.utf8),
        [0x62, 0x80, 0x11] + Array("V105 Classic".utf8),
        [0x62, 0x80, 0x60, 0x0D],
        [0x62, 0x80, 0x21, 0x01, 0x80, 0x00, 0x00, 0x00, 0x00, 0x02, 0x00, 0x80],
    ]
    var payloads: [[UInt8]] = [[0x75, 0x10, 0x82]]
    let page = Data(count: 48 * 32)
    let blockSize = 128
    for index in 0..<(page.count / blockSize) {
        let start = index * blockSize
        payloads.append([0x76, UInt8(index + 1)] + [UInt8](page[start..<(start + blockSize)]))
    }
    payloads.append([0x77, 0x00])
    return try deviceEvents(handshake + payloads)
}

private enum ConnectOutcome: Sendable {
    case transport(FakeBleTransport)
    case failure(ImportFailure)
    case cancelled
}

private struct StubBleCentral: BleCentral {
    let outcome: ConnectOutcome

    func environmentState() async -> ImportEnvironmentState { .ready }

    func scan(timeout: Duration) async throws -> [PeripheralDiscovery] {
        [PeripheralDiscovery(identifier: "peripheral-a", rssi: -50)]
    }

    func connect(identifier: String, timeout: Duration) async throws -> any BleTransport {
        switch outcome {
        case .transport(let transport):
            return transport
        case .failure(let failure):
            throw failure
        case .cancelled:
            throw CancellationError()
        }
    }

    func openBluetoothSettings() async {}
}

@Suite("Import run context source")
struct ImportRunContextSourceTests {
    @Test("Bundle short version and build format together with the OS and device name")
    func formatsAppVersionAndCarriesOsAndDevice() {
        let context = ImportRunContextSource(
            shortVersion: "1.2.3",
            buildVersion: "456",
            osVersion: "Version 18.0 (Build 22A3354)",
            deviceName: "Michael's Studio"
        ).context

        #expect(
            context
                == ImportRunContext(
                    appVersion: "1.2.3 (456)",
                    osVersion: "Version 18.0 (Build 22A3354)",
                    deviceName: "Michael's Studio"
                ))
    }

    @Test("Missing build omits the parentheses, missing bundle info stays unknown, blank device is omitted")
    func missingPiecesDegradeCleanly() {
        let shortOnly = ImportRunContextSource(
            shortVersion: "1.2.3",
            buildVersion: nil,
            osVersion: "Version 18.0",
            deviceName: ""
        ).context
        #expect(shortOnly.appVersion == "1.2.3")
        #expect(shortOnly.deviceName == nil)

        let none = ImportRunContextSource(
            shortVersion: nil,
            buildVersion: nil,
            osVersion: "Version 18.0",
            deviceName: nil
        ).context
        #expect(none.appVersion == "unknown")
        #expect(none.osVersion == "Version 18.0")
        #expect(none.deviceName == nil)
    }

    @Test("The production session driver supplies the context to a completed import and its export text")
    func completedImportRecordsSuppliedContext() async throws {
        let store = InMemoryGoodDiveStore()
        let log = ImportDiagnosticsLog()
        let transport = FakeBleTransport(events: try completedImportEvents())
        let session = ImportSessionDefaults.makeSessionDriver(
            store: store,
            central: StubBleCentral(outcome: .transport(transport)),
            diagnosticsLog: log,
            context: testContext,
            now: { fixedDate }
        )

        let result = try await session.runImport(
            onProgress: { _ in },
            requestPeripheralChoice: { _ in "peripheral-a" },
            requestComputerName: { _ in "Test Computer" }
        )

        #expect(!result.wasCancelled)
        let entry = try #require(await log.latestSession())
        #expect(entry.outcome == .completed)
        #expect(entry.appVersion == testContext.appVersion)
        #expect(entry.osVersion == testContext.osVersion)
        #expect(entry.deviceName == testContext.deviceName)
        let text = await log.exportText()
        #expect(text.contains("App: 1.2.3 (456); OS: Version 18.0 (Build 22A3354)"))
        #expect(text.contains("Device: name=Michael's Studio, serial=00000000"))
    }

    @Test("The production session driver supplies the context to a pre-pipeline connect failure")
    func connectFailureRecordsSuppliedContext() async throws {
        let log = ImportDiagnosticsLog()
        let session = ImportSessionDefaults.makeSessionDriver(
            store: InMemoryGoodDiveStore(),
            central: StubBleCentral(outcome: .failure(.connectionTimeout)),
            diagnosticsLog: log,
            context: testContext,
            now: { fixedDate }
        )

        do {
            _ = try await session.runImport { _ in }
            Issue.record("expected ImportFailure.connectionTimeout")
        } catch let failure as ImportFailure {
            #expect(failure == .connectionTimeout)
        }

        let entry = try #require(await log.latestSession())
        #expect(entry.outcome == .failed)
        #expect(entry.appVersion == testContext.appVersion)
        #expect(entry.osVersion == testContext.osVersion)
        #expect(entry.deviceName == testContext.deviceName)
        let text = await log.exportText()
        #expect(text.contains("App: 1.2.3 (456); OS: Version 18.0 (Build 22A3354)"))
        #expect(text.contains("Device: name=Michael's Studio"))
    }

    @Test("The production session driver supplies the context to a pre-pipeline connect cancel")
    func connectCancelRecordsSuppliedContext() async throws {
        let log = ImportDiagnosticsLog()
        let session = ImportSessionDefaults.makeSessionDriver(
            store: InMemoryGoodDiveStore(),
            central: StubBleCentral(outcome: .cancelled),
            diagnosticsLog: log,
            context: testContext,
            now: { fixedDate }
        )

        let result = try await session.runImport { _ in }

        #expect(result.wasCancelled)
        let entry = try #require(await log.latestSession())
        #expect(entry.outcome == .cancelled)
        #expect(entry.appVersion == testContext.appVersion)
        #expect(entry.osVersion == testContext.osVersion)
        #expect(entry.deviceName == testContext.deviceName)
        let text = await log.exportText()
        #expect(text.contains("App: 1.2.3 (456); OS: Version 18.0 (Build 22A3354)"))
        #expect(text.contains("Device: name=Michael's Studio"))
    }
}
