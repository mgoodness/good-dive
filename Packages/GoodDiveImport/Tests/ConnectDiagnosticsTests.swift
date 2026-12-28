import Foundation
import Testing
import GoodDiveDomain
@testable import GoodDiveImport

@Suite("Connect diagnostics")
struct ConnectDiagnosticsTests {
    private static let fixedDate = Date(timeIntervalSince1970: 1_800_000_000)
    private static let context = ImportRunContext(
        appVersion: "1.2.3",
        osVersion: "macOS 15.0",
        deviceName: "Peregrine TX"
    )

    private func makePipeline(log: ImportDiagnosticsLog?) -> ImportPipeline {
        ImportPipeline(
            store: InMemoryGoodDiveStore(),
            diagnosticsLog: log,
            now: { Self.fixedDate }
        )
    }

    @Test func failedImportConnectRecordsPreStepSessionWithMappedCode() async throws {
        let log = ImportDiagnosticsLog()
        let pipeline = makePipeline(log: log)

        await pipeline.recordConnectFailure(
            kind: .importSession,
            context: Self.context,
            startedAt: Self.fixedDate.addingTimeInterval(-20),
            endedAt: Self.fixedDate,
            error: ImportFailure.refused(.unsupportedModel(0x0A))
        )

        let session = try #require(await log.latestSession())
        #expect(session.kind == .importSession)
        #expect(session.startedAt == Self.fixedDate.addingTimeInterval(-20))
        #expect(session.endedAt == Self.fixedDate)
        #expect(session.appVersion == "1.2.3")
        #expect(session.osVersion == "macOS 15.0")
        #expect(session.deviceName == "Peregrine TX")
        #expect(session.deviceSerial == nil)
        #expect(session.deviceModel == nil)
        #expect(session.firmware == nil)
        #expect(session.logversion == nil)
        #expect(session.steps.isEmpty)
        #expect(session.totalBytesReceived == 0)
        #expect(session.errorCodes == ["refused_unsupported_model"])
        #expect(session.outcome == .failed)
    }

    @Test func failedClockSyncConnectUsesClockSyncFailureCode() async throws {
        let log = ImportDiagnosticsLog()
        let pipeline = makePipeline(log: log)

        await pipeline.recordConnectFailure(
            kind: .clockSync,
            context: Self.context,
            startedAt: Self.fixedDate,
            endedAt: Self.fixedDate,
            error: ImportFailure.refused(.unsupportedModel(0x0A))
        )

        let session = try #require(await log.latestSession())
        #expect(session.kind == .clockSync)
        #expect(session.errorCodes == ["unsupported_model"])
        #expect(session.outcome == .failed)
    }

    @Test func cancelledConnectRecordsCancelledSessionWithNoErrorCode() async throws {
        let log = ImportDiagnosticsLog()
        let pipeline = makePipeline(log: log)

        await pipeline.recordCancelledConnect(
            kind: .clockSync,
            context: Self.context,
            startedAt: Self.fixedDate,
            endedAt: Self.fixedDate
        )

        let session = try #require(await log.latestSession())
        #expect(session.kind == .clockSync)
        #expect(session.outcome == .cancelled)
        #expect(session.errorCodes.isEmpty)
        #expect(session.steps.isEmpty)
        #expect(session.deviceName == "Peregrine TX")
    }

    @Test func connectRecordingIsANoOpWithoutADiagnosticsLog() async {
        let pipeline = makePipeline(log: nil)
        await pipeline.recordConnectFailure(
            kind: .importSession,
            context: Self.context,
            startedAt: Self.fixedDate,
            endedAt: Self.fixedDate,
            error: ImportFailure.connectionTimeout
        )
        await pipeline.recordCancelledConnect(
            kind: .importSession,
            context: Self.context,
            startedAt: Self.fixedDate,
            endedAt: Self.fixedDate
        )
    }
}
