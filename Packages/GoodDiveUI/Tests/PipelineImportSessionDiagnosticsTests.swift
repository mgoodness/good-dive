import Foundation
import Testing
import GoodDiveDomain
import GoodDiveImport
@testable import GoodDiveUI

private let fixedDate = Date(timeIntervalSince1970: 1_800_000_000)

private struct ConnectFailureProvider: BleTransportProvider {
    enum Failure: Error, Equatable, Sendable {
        case connectionTimeout
        case cancelled
    }

    let failure: Failure

    func environmentState() async -> ImportEnvironmentState { .ready }

    func connect() async throws -> any BleTransport {
        switch failure {
        case .connectionTimeout:
            throw ImportFailure.connectionTimeout
        case .cancelled:
            throw CancellationError()
        }
    }

    func openBluetoothSettings() async {}
}

@Suite("Pipeline import session diagnostics")
struct PipelineImportSessionDiagnosticsTests {
    private func makeSession(
        log: ImportDiagnosticsLog,
        provider: any BleTransportProvider,
        context: ImportRunContext = ImportRunContext(
            appVersion: "1.2.3",
            osVersion: "macOS 15.0",
            deviceName: "Peregrine TX"
        )
    ) -> PipelineImportSession {
        let pipeline = ImportPipeline(
            store: InMemoryGoodDiveStore(),
            diagnosticsLog: log,
            now: { fixedDate }
        )
        return PipelineImportSession(
            pipeline: pipeline,
            transportProvider: provider,
            context: context,
            now: { fixedDate }
        )
    }

    @Test("Clock sync connect timeout is recorded as a failed clock sync entry")
    func clockSyncConnectFailureRecorded() async throws {
        let log = ImportDiagnosticsLog()
        let session = makeSession(
            log: log,
            provider: ConnectFailureProvider(failure: .connectionTimeout)
        )

        do {
            _ = try await session.syncClock()
            Issue.record("expected ClockSyncFailure.connectionTimeout")
        } catch let failure as ClockSyncFailure {
            #expect(failure == .connectionTimeout)
        }

        let sessions = await log.sessions()
        #expect(sessions.count == 1)
        let entry = try #require(sessions.first)
        #expect(entry.kind == .clockSync)
        #expect(entry.outcome == .failed)
        #expect(entry.errorCodes == ["timeout"])
        #expect(entry.steps.isEmpty)
        #expect(entry.deviceName == "Peregrine TX")
        #expect(entry.deviceSerial == nil)
        #expect(entry.deviceModel == nil)
        #expect(entry.firmware == nil)
        #expect(entry.logversion == nil)
        #expect(entry.appVersion == "1.2.3")
        #expect(entry.osVersion == "macOS 15.0")
        #expect(entry.startedAt == fixedDate)
        #expect(entry.endedAt == fixedDate)
    }

    @Test("Import connect timeout is recorded as a failed import entry and rethrown unchanged")
    func importConnectFailureRecorded() async throws {
        let log = ImportDiagnosticsLog()
        let session = makeSession(
            log: log,
            provider: ConnectFailureProvider(failure: .connectionTimeout)
        )

        do {
            _ = try await session.runImport { _ in }
            Issue.record("expected ImportFailure.connectionTimeout")
        } catch let failure as ImportFailure {
            #expect(failure == .connectionTimeout)
        }

        let sessions = await log.sessions()
        #expect(sessions.count == 1)
        let entry = try #require(sessions.first)
        #expect(entry.kind == .importSession)
        #expect(entry.outcome == .failed)
        #expect(entry.errorCodes == ["timeout"])
        #expect(entry.steps.isEmpty)
        #expect(entry.deviceName == "Peregrine TX")
        #expect(entry.deviceSerial == nil)
        #expect(entry.appVersion == "1.2.3")
        #expect(entry.osVersion == "macOS 15.0")
    }

    @Test("Cancelled clock sync connect is recorded as cancelled and still throws CancellationError")
    func clockSyncCancelledConnectRecorded() async throws {
        let log = ImportDiagnosticsLog()
        let session = makeSession(
            log: log,
            provider: ConnectFailureProvider(failure: .cancelled)
        )

        do {
            _ = try await session.syncClock()
            Issue.record("expected CancellationError")
        } catch is CancellationError {
        }

        let sessions = await log.sessions()
        #expect(sessions.count == 1)
        let entry = try #require(sessions.first)
        #expect(entry.kind == .clockSync)
        #expect(entry.outcome == .cancelled)
        #expect(entry.errorCodes.isEmpty)
        #expect(entry.steps.isEmpty)
        #expect(entry.deviceName == "Peregrine TX")
    }

    @Test("Task-cancelled import connect is recorded as cancelled and returns wasCancelled")
    func importCancelledConnectRecorded() async throws {
        let log = ImportDiagnosticsLog()
        let provider = ConnectingGateProvider()
        let session = makeSession(log: log, provider: provider)

        let task = Task {
            try await session.runImport { _ in }
        }
        await provider.waitUntilConnectStarted()
        task.cancel()
        let result = try await task.value

        #expect(result.wasCancelled)
        let sessions = await log.sessions()
        #expect(sessions.count == 1)
        let entry = try #require(sessions.first)
        #expect(entry.kind == .importSession)
        #expect(entry.outcome == .cancelled)
        #expect(entry.errorCodes.isEmpty)
        #expect(entry.steps.isEmpty)
        #expect(entry.deviceName == "Peregrine TX")
    }

    @Test("Failed connect entry appears in the diagnostics export alongside other entries")
    func failedConnectAppearsInExport() async throws {
        let log = ImportDiagnosticsLog()
        await log.append(
            ImportDiagnosticsSession(
                startedAt: fixedDate.addingTimeInterval(-60),
                endedAt: fixedDate.addingTimeInterval(-60),
                appVersion: "1.2.3",
                osVersion: "macOS 15.0",
                outcome: .completed
            )
        )
        let session = makeSession(
            log: log,
            provider: ConnectFailureProvider(failure: .connectionTimeout)
        )
        _ = try? await session.syncClock()

        let sessions = await log.sessions()
        #expect(sessions.count == 2)
        let text = await log.exportText()
        #expect(text.contains("Session 1"))
        #expect(text.contains("Session 2"))
        #expect(text.contains("Kind: clock sync"))
        #expect(text.contains("App: 1.2.3; OS: macOS 15.0"))
        #expect(text.contains("Device: name=Peregrine TX"))
        #expect(text.contains("Outcome: failed"))
        #expect(text.contains("Steps: none"))
        #expect(text.contains("Error codes: timeout"))
        #expect(!text.contains("serial="))
    }
}
