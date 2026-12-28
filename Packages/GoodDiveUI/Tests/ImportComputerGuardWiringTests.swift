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

private struct HandshakeBleCentral: BleCentral {
    let transport: FakeBleTransport

    func environmentState() async -> ImportEnvironmentState { .ready }

    func scan(timeout: Duration) async throws -> [PeripheralDiscovery] {
        [PeripheralDiscovery(identifier: "peripheral-a", rssi: -50)]
    }

    func connect(identifier: String, timeout: Duration) async throws -> any BleTransport {
        transport
    }

    func openBluetoothSettings() async {}
}

private actor NamePromptRecorder {
    private(set) var serials: [DiveComputerSerial] = []
    private let answer: String?

    init(answer: String? = nil) {
        self.answer = answer
    }

    func record(_ serial: DiveComputerSerial) -> String? {
        serials.append(serial)
        return answer
    }
}

private func commands(in transport: FakeBleTransport) async throws -> [[UInt8]] {
    try await transport.writes.map { chunk in
        var decoder = SlipStreamDecoder()
        let frames = try decoder.feed(BleSegmentation.stripReadPrefix(chunk))
        return [UInt8](try #require(frames.first).dropFirst(4))
    }
}

/// Production session wiring for the wrong-computer guard (#85).
@Suite("Import computer guard session wiring")
struct ImportComputerGuardWiringTests {
    private func makeSession(
        store: InMemoryGoodDiveStore,
        transport: FakeBleTransport
    ) -> PipelineImportSession {
        PipelineImportSession(
            pipeline: ImportPipeline(store: store, now: { fixedDate }),
            central: HandshakeBleCentral(transport: transport),
            now: { fixedDate }
        )
    }

    @Test("Unknown serial cancel forwards the prompt and stops before the manifest")
    func unknownSerialCancelForwardsPromptAndStops() async throws {
        let store = InMemoryGoodDiveStore()
        let transport = FakeBleTransport(events: try handshakeEvents(serial: "00000000"))
        let session = makeSession(store: store, transport: transport)
        let prompts = NamePromptRecorder()

        let result = try await session.runImport(
            onProgress: { _ in },
            requestComputerName: { serial in await prompts.record(serial) }
        )

        #expect(result.wasCancelled)
        #expect(await prompts.serials == [DiveComputerSerial("00000000")])
        #expect(try await store.allDiveComputers().isEmpty)
        #expect(await transport.isClosed)
        let written = try await commands(in: transport)
        #expect(written.count == 5)
        #expect(written.dropLast().allSatisfy { $0.first == 0x22 })
        #expect(!written.contains { $0.first == 0x35 })
        #expect(written.last == [0x2E, 0x90, 0x20, 0x00])
    }

    @Test("Cancelling the naming prompt ends the session so the computer leaves its command state")
    func cancellingNamePromptEndsSession() async throws {
        let store = InMemoryGoodDiveStore()
        let transport = FakeBleTransport(events: try handshakeEvents(serial: "00000000"))
        let session = makeSession(store: store, transport: transport)

        let result = try await session.runImport(
            onProgress: { _ in },
            requestComputerName: { _ in nil }
        )

        #expect(result.wasCancelled)
        let written = try await commands(in: transport)
        #expect(written.last == [0x2E, 0x90, 0x20, 0x00])
        #expect(try await store.allDiveComputers().isEmpty)
        #expect(await transport.isClosed)
    }

    @Test("Known named serial proceeds to the manifest with no prompt and refreshes metadata")
    func knownNamedSerialProceedsWithoutPrompt() async throws {
        let store = InMemoryGoodDiveStore()
        let serial = DiveComputerSerial("00000000")
        try await store.setDiveComputerName("My Peregrine TX", for: serial)
        // No manifest notifications: the session times out only after reaching the manifest request.
        let transport = FakeBleTransport(events: try handshakeEvents(serial: serial.rawValue))
        let session = makeSession(store: store, transport: transport)
        let prompts = NamePromptRecorder(answer: "Should not be used")

        do {
            _ = try await session.runImport(
                onProgress: { _ in },
                requestComputerName: { serial in await prompts.record(serial) }
            )
            Issue.record("expected manifest timeout")
        } catch let failure as ImportFailure {
            #expect(failure == .sessionTimeout(importedCount: 0))
        }

        #expect(await prompts.serials.isEmpty)
        let computer = try #require(try await store.diveComputer(serial: serial))
        #expect(computer.name == "My Peregrine TX")
        #expect(computer.model == "Peregrine TX")
        #expect(computer.firmware == "V105 Classic")
        #expect(computer.lastSeen == fixedDate)
        let written = try await commands(in: transport)
        #expect(written.dropFirst(4).contains { $0.first == 0x35 })
    }
}
