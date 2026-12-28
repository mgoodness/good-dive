import Foundation
import Testing
import GoodDiveDomain
import GoodDiveImport
@testable import GoodDiveUI

private let writtenSeconds: UInt32 = 0x6B31_84FB  // 2026-12-27 21:36:59 local

private func responseEvents(_ payloads: [[UInt8]]) throws -> [FakeBleTransport.Event] {
    try payloads.flatMap { payload -> [FakeBleTransport.Event] in
        let packet = Data([0x01, 0xFF, UInt8(payload.count + 1), 0x00]) + Data(payload)
        return try BleSegmentation.encodeSegments(frame: SLIP.encode(packet), payloadSize: 75)
            .map { .notification($0) }
    }
}

private func handshakeResponses(model: UInt8 = 0x0D) -> [[UInt8]] {
    [
        [0x62, 0x80, 0x10] + Array("00000000".utf8),
        [0x62, 0x80, 0x11] + Array("V105 Classic".utf8),
        [0x62, 0x80, 0x60, model],
        [0x62, 0x80, 0x21, 0x01, 0x80, 0x00, 0x00, 0x00, 0x00, 0x02, 0x00, 0x80],
    ]
}

@Suite("Clock sync view model")
@MainActor
struct ClockSyncViewModelTests {
    private func makeModel(
        _ session: ScriptedImportSession = ScriptedImportSession(),
        log: ImportDiagnosticsLog = ImportDiagnosticsLog()
    ) -> ImportViewModel {
        ImportViewModel(session: session, diagnosticsLog: log)
    }

    @Test("Success shows a distinct inline status and leaves the import summary untouched")
    func successLeavesSummaryUntouched() async {
        var summary = ImportSummary()
        summary.imported = 3
        let session = ScriptedImportSession(steps: [.success(ImportResult(summary: summary))])
        await session.setSyncOutcomes([.success(ClockSyncResult(localSeconds: writtenSeconds))])
        let model = makeModel(session)
        await model.load()
        model.startImport()
        await model.waitForImportCompletion()
        let phaseBefore = model.phase

        model.syncClock()
        await model.waitForClockSyncCompletion()

        #expect(model.clockSyncStatus == .succeeded(localSeconds: writtenSeconds))
        #expect(model.phase == phaseBefore)
        #expect(model.lastSummary == summary)
        #expect(model.failureMessage == nil)
        #expect(ImportPresentation.clockSyncMessage(model.clockSyncStatus) == "Clock sync complete — dive computer set to 21:36, this device's local time")
    }

    @Test("Failure shows its plain message inline and never touches the import summary or phase")
    func failureLeavesImportAlone() async {
        var summary = ImportSummary()
        summary.imported = 2
        let session = ScriptedImportSession(steps: [.success(ImportResult(summary: summary))])
        await session.setSyncOutcomes([.failure(.connectionTimeout)])
        let model = makeModel(session)
        await model.load()
        model.startImport()
        await model.waitForImportCompletion()
        let phaseBefore = model.phase

        model.syncClock()
        await model.waitForClockSyncCompletion()

        #expect(model.clockSyncStatus == .failed(.connectionTimeout))
        #expect(ImportPresentation.clockSyncMessage(model.clockSyncStatus) == ImportFailure.connectTimeoutGuidance)
        #expect(model.phase == phaseBefore)
        #expect(model.lastSummary == summary)
        #expect(model.failureMessage == nil)
    }

    @Test("Success and failure messages differ")
    func successAndFailureRenderDistinctly() {
        let ok = ImportPresentation.clockSyncMessage(.succeeded(localSeconds: writtenSeconds))
        let bad = ImportPresentation.clockSyncMessage(.failed(.disconnected))
        #expect(ok != bad)
        #expect(ImportPresentation.clockSyncMessage(.idle) == nil)
        #expect(ImportPresentation.clockSyncMessage(.syncing) == "Clock sync in progress…")
    }

    @Test("Sync is refused while an import is running and the import is undisturbed")
    func refusedWhileImportRuns() async {
        let session = ScriptedImportSession(steps: [
            .progressThenWait(events: [.readingManifest], cancelledResult: ImportResult(wasCancelled: true)),
        ])
        let model = makeModel(session)
        await model.load()
        model.startImport()
        await session.waitUntilPaused()
        #expect(model.isRunning)
        #expect(model.canSyncClock == false)

        model.syncClock()
        await model.waitForClockSyncCompletion()

        #expect(await session.syncCount == 0)
        #expect(model.clockSyncStatus == .failed(.busy))
        #expect(model.phase == .readingManifest)

        model.cancelImport()
        await model.waitForImportCompletion()
    }

    @Test("Import is refused while a sync is running; starting an import clears a stale sync status")
    func importRefusedWhileSyncing() async {
        let session = ScriptedImportSession()
        await session.setSyncOutcomes([.success(ClockSyncResult(localSeconds: writtenSeconds))], hold: true)
        let model = makeModel(session)
        await model.load()

        model.syncClock()
        await session.waitUntilSyncStarted()
        #expect(model.clockSyncStatus == .syncing)
        #expect(model.canStartImport == false)
        #expect(model.canSyncClock == false)
        model.startImport()
        await model.waitForImportCompletion()
        #expect(await session.runCount == 0)

        await session.releaseSync()
        await model.waitForClockSyncCompletion()
        #expect(model.clockSyncStatus == .succeeded(localSeconds: writtenSeconds))

        model.startImport()
        await model.waitForImportCompletion()
        #expect(await session.runCount == 1)
        #expect(model.clockSyncStatus == .idle)
    }

    @Test("Sync is unavailable until Bluetooth is ready")
    func unavailableWhenBluetoothOff() async {
        let session = ScriptedImportSession(environment: .bluetoothOff)
        let model = makeModel(session)
        await model.load()

        #expect(model.canSyncClock == false)
        model.syncClock()
        await model.waitForClockSyncCompletion()
        #expect(await session.syncCount == 0)
    }

    @Test("Cancelling a running sync returns to idle without an error")
    func cancelReturnsToIdle() async {
        let session = ScriptedImportSession()
        await session.setSyncOutcomes([], hold: true)
        let model = makeModel(session)
        await model.load()
        model.syncClock()
        await session.waitUntilSyncStarted()

        model.cancelClockSync()
        await session.releaseSync()
        await model.waitForClockSyncCompletion()

        #expect(model.clockSyncStatus == .idle)
    }

    // MARK: PipelineImportSession seam

    @Test("Pipeline session: fresh connect, handshake, write, end session, close; recorded as a clock sync")
    func pipelineSessionSyncsOverFreshConnection() async throws {
        let log = ImportDiagnosticsLog()
        let pipeline = ImportPipeline(
            store: InMemoryGoodDiveStore(),
            diagnosticsLog: log,
            now: { Date(timeIntervalSince1970: 1_800_000_000) }
        )
        let transport = FakeBleTransport(
            events: try responseEvents(handshakeResponses() + [[0x6E, 0x90, 0x30]])
        )
        let provider = ScriptedTransportProvider(transport: transport)
        let session = PipelineImportSession(
            pipeline: pipeline,
            transportProvider: provider,
            localSeconds: { writtenSeconds }
        )
        let model = ImportViewModel(session: session, diagnosticsLog: log)
        await model.load()

        model.syncClock()
        await model.waitForClockSyncCompletion()

        #expect(model.clockSyncStatus == .succeeded(localSeconds: writtenSeconds))
        #expect(await transport.isClosed)
        #expect(await transport.writes.count == 6)
        #expect(model.diagnosticsSessions.count == 1)
        #expect(model.diagnosticsSessions[0].kind == .clockSync)
        #expect(model.diagnosticsText.contains("Kind: clock sync"))
        #expect(ImportPresentation.diagnosticsSessionLine(model.diagnosticsSessions[0]).contains("clock sync"))
    }

    @Test("Pipeline session: unsupported model is refused with a plain message")
    func pipelineSessionRefusesUnsupportedModel() async throws {
        let pipeline = ImportPipeline(
            store: InMemoryGoodDiveStore(),
            now: { Date(timeIntervalSince1970: 1_800_000_000) }
        )
        let transport = FakeBleTransport(events: try responseEvents(Array(handshakeResponses(model: 0x0A).prefix(3))))
        let session = PipelineImportSession(
            pipeline: pipeline,
            transportProvider: ScriptedTransportProvider(transport: transport),
            localSeconds: { writtenSeconds }
        )
        let model = ImportViewModel(session: session, diagnosticsLog: ImportDiagnosticsLog())
        await model.load()

        model.syncClock()
        await model.waitForClockSyncCompletion()

        #expect(model.clockSyncStatus == .failed(.unsupportedModel(0x0A)))
        #expect(await transport.isClosed)
    }

    @Test("Pipeline session: a connect that fails is reported as a connection timeout")
    func pipelineSessionConnectFailure() async {
        let pipeline = ImportPipeline(
            store: InMemoryGoodDiveStore(),
            now: { Date(timeIntervalSince1970: 1_800_000_000) }
        )
        let session = PipelineImportSession(
            pipeline: pipeline,
            transportProvider: UnavailableBleTransportProvider()
        )
        let model = ImportViewModel(session: session, diagnosticsLog: ImportDiagnosticsLog())
        await model.load()

        model.syncClock()
        await model.waitForClockSyncCompletion()

        #expect(model.clockSyncStatus == .failed(.connectionTimeout))
    }
}
