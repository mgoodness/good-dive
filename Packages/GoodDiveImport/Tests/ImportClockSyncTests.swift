import Foundation
import Testing
import GoodDiveDomain
@testable import GoodDiveImport

/// Automatic **Clock sync** at the start of an import (#83).
@Suite("Import clock sync")
struct ImportClockSyncTests {
    private static let fixedDate = Date(timeIntervalSince1970: 1_800_000_000)
    private static let localSeconds: UInt32 = 0x6B31_84FB
    private static let handshakeExchangeCount = 4

    private func notifications(for exchanges: ArraySlice<TranscriptFixture.Exchange>) -> [FakeBleTransport.Event] {
        exchanges.flatMap { $0.reads.map { FakeBleTransport.Event.notification(Data(hex: $0)) } }
    }

    private func clockResponse(_ payload: [UInt8]) throws -> [FakeBleTransport.Event] {
        let packet = TranscriptGenerator.devicePacket(payload: Data(payload))
        return try BleSegmentation.encodeSegments(frame: SLIP.encode(packet), payloadSize: 75)
            .map { .notification($0) }
    }

    /// Recorded import transcript with `clockEvents` spliced in after the handshake.
    private func transport(clockEvents: [FakeBleTransport.Event]) throws -> FakeBleTransport {
        let exchanges = try FixtureLoader.loadTranscript().exchanges
        return FakeBleTransport(
            events: notifications(for: exchanges.prefix(Self.handshakeExchangeCount))
                + clockEvents
                + notifications(for: exchanges.dropFirst(Self.handshakeExchangeCount))
        )
    }

    private func commandPayloads(_ transport: FakeBleTransport) async throws -> [[UInt8]] {
        try await transport.writes.map { chunk in
            var decoder = SlipStreamDecoder()
            let frames = try decoder.feed(BleSegmentation.stripReadPrefix(chunk))
            return [UInt8](try #require(frames.first).dropFirst(4))
        }
    }

    private func makePipeline(log: ImportDiagnosticsLog? = nil) -> ImportPipeline {
        ImportPipeline(
            store: InMemoryGoodDiveStore(),
            diagnosticsLog: log,
            now: { Self.fixedDate }
        )
    }

    private let testComputerName: @Sendable (DiveComputerSerial) async -> String? = { _ in
        "Test Computer"
    }

    @Test func syncRunsAfterHandshakeAndBeforeManifestOverTheSameTransport() async throws {
        let transport = try transport(clockEvents: clockResponse([0x6E, 0x90, 0x30]))

        let result = try await makePipeline().run(
            transport: transport,
            autoClockSync: { Self.localSeconds },
            requestComputerName: testComputerName
        )

        let commands = try await commandPayloads(transport)
        let ids = commands.map { Array($0.prefix(3)) }
        #expect(
            Array(ids.prefix(5)) == [
                [0x22, 0x80, 0x10], [0x22, 0x80, 0x11], [0x22, 0x80, 0x60], [0x22, 0x80, 0x21],
                [0x2E, 0x90, 0x30],
            ])
        #expect(commands[4] == [0x2E, 0x90, 0x30, 0x6B, 0x31, 0x84, 0xFB])
        #expect(commands.filter { $0.prefix(3) == [0x2E, 0x90, 0x30] }.count == 1)
        #expect(commands.last == [0x2E, 0x90, 0x20, 0x00])
        #expect(result.summary.imported == 2)
        #expect(result.clockSync == .synced(localSeconds: Self.localSeconds))
        #expect(result.warnings.isEmpty)
        #expect(await transport.isClosed)
    }

    @Test func noClockWriteWhenSyncIsNotRequested() async throws {
        let exchanges = try FixtureLoader.loadTranscript().exchanges
        let transport = FakeBleTransport(events: notifications(for: exchanges[...]))

        let result = try await makePipeline().run(
            transport: transport,
            requestComputerName: testComputerName
        )

        let commands = try await commandPayloads(transport)
        #expect(!commands.contains { $0.prefix(3) == [0x2E, 0x90, 0x30] })
        #expect(result.clockSync == nil)
        #expect(result.summary.imported == 2)
    }

    @Test func nakWarnsAndTheImportStillCompletes() async throws {
        let log = ImportDiagnosticsLog()
        let transport = try transport(clockEvents: clockResponse([0x7F, 0x2E, 0x22]))

        let result = try await makePipeline(log: log).run(
            transport: transport,
            autoClockSync: { Self.localSeconds },
            requestComputerName: testComputerName
        )

        #expect(result.summary.imported == 2)
        #expect(result.clockSync == .failed(.rejected(code: "nak")))
        let warning = try #require(result.warnings.first)
        #expect(warning.kind == .clockSyncFailed)
        #expect(warning.message == ClockSyncFailure.rejected(code: "nak").message)
        let session = try #require(await log.latestSession())
        #expect(session.outcome == .completed)
        #expect(session.steps.contains { $0.command == "WDBI 0x9030" && $0.outcome != "ok" })
        #expect(session.errorCodes.contains("nak"))
    }

    @Test func timeoutWarnsAndTheImportStillCompletes() async throws {
        let transport = try transport(clockEvents: [.timeout, .timeout, .timeout])

        let result = try await makePipeline().run(
            transport: transport,
            autoClockSync: { Self.localSeconds },
            requestComputerName: testComputerName
        )

        #expect(result.summary.imported == 2)
        #expect(result.clockSync == .failed(.sessionTimeout))
        #expect(result.warnings.map(\.kind) == [.clockSyncFailed])
    }

    @Test func successIsRecordedAsADiagnosticsStep() async throws {
        let log = ImportDiagnosticsLog()
        let transport = try transport(clockEvents: clockResponse([0x6E, 0x90, 0x30]))

        _ = try await makePipeline(log: log).run(
            transport: transport,
            autoClockSync: { Self.localSeconds },
            requestComputerName: testComputerName
        )

        let session = try #require(await log.latestSession())
        let commands = session.steps.map(\.command)
        let ble = commands.filter { $0 != "store-commit" }
        #expect(
            Array(ble.prefix(6)) == [
                "RDBI 0x8010", "RDBI 0x8011", "RDBI 0x8060", "RDBI 0x8021", "WDBI 0x9030", "upload-init raw",
            ])
        let clock = try #require(session.steps.first { $0.command == "WDBI 0x9030" })
        #expect(clock.outcome == BleStepOutcome.ok.rawValue)
    }
}
