import Foundation
import Testing
import GoodDiveDomain
@testable import GoodDiveImport

private func responseEvents(_ payloads: [[UInt8]]) throws -> [FakeBleTransport.Event] {
    try payloads.flatMap { payload -> [FakeBleTransport.Event] in
        let packet = TranscriptGenerator.devicePacket(payload: Data(payload))
        return try BleSegmentation.encodeSegments(frame: SLIP.encode(packet), payloadSize: 75)
            .map { .notification($0) }
    }
}

private func writtenPayloads(_ writes: [Data]) throws -> [Data] {
    // Each request fits one GATT write in these tests; strip the write prefix,
    // SLIP framing and V1 packet header to recover the command payload.
    try writes.map { chunk in
        var decoder = SlipStreamDecoder()
        let frames = try decoder.feed(BleSegmentation.stripReadPrefix(chunk))
        let frame = try #require(frames.first)
        return Data(frame.dropFirst(4))
    }
}

private let serialResponse: [UInt8] = [0x62, 0x80, 0x10] + Array("00000000".utf8)
private let firmwareResponse: [UInt8] = [0x62, 0x80, 0x11] + Array("V105 Classic".utf8)
private let logUploadResponse: [UInt8] = [
    0x62, 0x80, 0x21, 0x01, 0x80, 0x00, 0x00, 0x00, 0x00, 0x02, 0x00, 0x80,
]

private func handshake(model: UInt8 = 0x0D) -> [[UInt8]] {
    [serialResponse, firmwareResponse, [0x62, 0x80, 0x60, model], logUploadResponse]
}

@Suite("Clock sync session")
struct ClockSyncSessionTests {
    private static let fixedDate = Date(timeIntervalSince1970: 1_800_000_000)
    private static let localSeconds: UInt32 = 0x6B31_84FB

    private func makePipeline(log: ImportDiagnosticsLog = ImportDiagnosticsLog()) -> ImportPipeline {
        ImportPipeline(
            store: InMemoryGoodDiveStore(),
            diagnosticsLog: log,
            now: { Self.fixedDate }
        )
    }

    @Test func handshakeThenWriteThenEndSessionThenClose() async throws {
        let transport = FakeBleTransport(
            events: try responseEvents(handshake() + [[0x6E, 0x90, 0x30]])
        )

        let result = try await makePipeline().syncClock(
            transport: transport,
            localSeconds: { Self.localSeconds }
        )

        #expect(result.localSeconds == Self.localSeconds)
        let commands = try writtenPayloads(await transport.writes)
        let expected: [[UInt8]] = [
            [0x22, 0x80, 0x10],
            [0x22, 0x80, 0x11],
            [0x22, 0x80, 0x60],
            [0x22, 0x80, 0x21],
            [0x2E, 0x90, 0x30, 0x6B, 0x31, 0x84, 0xFB],
            [0x2E, 0x90, 0x20, 0x00],
        ]
        #expect(commands.map { [UInt8]($0) } == expected)
        #expect(await transport.isClosed)
    }

    @Test func unsupportedModelIsRefusedBeforeAnyWrite() async throws {
        let transport = FakeBleTransport(
            events: try responseEvents([serialResponse, firmwareResponse, [0x62, 0x80, 0x60, 0x0A]])
        )

        do {
            _ = try await makePipeline().syncClock(
                transport: transport,
                localSeconds: { Self.localSeconds }
            )
            Issue.record("expected refusal")
        } catch let failure as ClockSyncFailure {
            #expect(failure == .unsupportedModel(0x0A))
        }

        let commands = try writtenPayloads(await transport.writes)
        #expect(!commands.contains { $0.first == 0x2E })
        #expect(await transport.isClosed)
    }

    @Test func nakIsReportedAsRejectedAndTransportClosed() async throws {
        let transport = FakeBleTransport(
            events: try responseEvents(handshake() + [[0x7F, 0x2E, 0x22]])
        )

        do {
            _ = try await makePipeline().syncClock(
                transport: transport,
                localSeconds: { Self.localSeconds }
            )
            Issue.record("expected failure")
        } catch let failure as ClockSyncFailure {
            #expect(failure == .rejected(code: "nak"))
        }
        #expect(await transport.isClosed)
    }

    @Test func timeoutAfterConnectIsReportedAsSessionTimeout() async throws {
        let transport = FakeBleTransport(events: try responseEvents(handshake()) + [.timeout, .timeout, .timeout])

        do {
            _ = try await makePipeline().syncClock(
                transport: transport,
                localSeconds: { Self.localSeconds }
            )
            Issue.record("expected failure")
        } catch let failure as ClockSyncFailure {
            #expect(failure == .sessionTimeout)
        }
        #expect(await transport.isClosed)
    }

    @Test func cancellationClosesTransportAndRethrows() async throws {
        let transport = FakeBleTransport(events: try responseEvents(handshake() + [[0x6E, 0x90, 0x30]]))
        let pipeline = makePipeline()

        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await pipeline.syncClock(
                transport: transport,
                localSeconds: { Self.localSeconds }
            )
        }
        do {
            _ = try await task.value
            Issue.record("expected cancellation")
        } catch is CancellationError {
        }
        #expect(await transport.isClosed)
        #expect(try writtenPayloads(await transport.writes).isEmpty)
    }

    @Test func syncIsRecordedAsItsOwnDiagnosticsSessionWithoutDiveContent() async throws {
        let log = ImportDiagnosticsLog()
        let transport = FakeBleTransport(
            events: try responseEvents(handshake() + [[0x6E, 0x90, 0x30]])
        )

        _ = try await makePipeline(log: log).syncClock(
            transport: transport,
            localSeconds: { Self.localSeconds }
        )

        let session = try #require(await log.latestSession())
        #expect(session.kind == .clockSync)
        #expect(session.outcome == .completed)
        #expect(session.deviceSerial == "00000000")
        #expect(session.deviceModel == 13)
        #expect(session.firmware == "V105 Classic")
        let expectedSteps: [String] = [
            "RDBI 0x8010", "RDBI 0x8011", "RDBI 0x8060", "RDBI 0x8021", "WDBI 0x9030", "WDBI 0x9020",
        ]
        #expect(session.steps.map(\.command) == expectedSteps)
        let text = await log.exportText()
        #expect(text.contains("Kind: clock sync"))
    }

    @Test func failedSyncIsRecordedAsFailedClockSyncSession() async throws {
        let log = ImportDiagnosticsLog()
        let transport = FakeBleTransport(
            events: try responseEvents(handshake() + [[0x7F, 0x2E, 0x22]])
        )

        _ = try? await makePipeline(log: log).syncClock(
            transport: transport,
            localSeconds: { Self.localSeconds }
        )

        let session = try #require(await log.latestSession())
        #expect(session.kind == .clockSync)
        #expect(session.outcome == .failed)
        #expect(session.errorCodes.contains("nak"))
    }

    @Test func importSessionsKeepImportKindInExport() async throws {
        let session = ImportDiagnosticsSession(startedAt: Self.fixedDate, appVersion: "1", osVersion: "1")
        #expect(session.kind == .importSession)
        let log = ImportDiagnosticsLog()
        await log.append(session)
        #expect(await log.exportText().contains("Kind: import"))
    }

    @Test func localWallClockSecondsAreNotUtcConverted() {
        // 2026-12-28T02:36:59Z is 21:36:59 on the 27th in New York (UTC-5).
        let instant = Date(timeIntervalSince1970: 1_798_425_419)
        let newYork = TimeZone(identifier: "America/New_York")!
        let tokyo = TimeZone(identifier: "Asia/Tokyo")!

        #expect(LocalWallClock.seconds(at: instant, in: newYork) == 0x6B31_84FB)
        let tokyoExpected: UInt32 = 1_798_425_419 + 9 * 3600
        #expect(LocalWallClock.seconds(at: instant, in: tokyo) == tokyoExpected)
        let utc = TimeZone(secondsFromGMT: 0)!
        #expect(LocalWallClock.seconds(at: instant, in: utc) == 1_798_425_419)
    }
}
