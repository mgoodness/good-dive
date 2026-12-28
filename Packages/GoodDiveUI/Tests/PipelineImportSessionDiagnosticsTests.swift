import Foundation
import Testing
import GoodDiveDomain
import GoodDiveImport
@testable import GoodDiveUI

private let fixedDate = Date(timeIntervalSince1970: 1_800_000_000)

private struct ConnectFailureProvider: BleCentral {
    enum Failure: Error, Equatable, Sendable {
        case connectionTimeout
        case cancelled
    }

    let failure: Failure

    func environmentState() async -> ImportEnvironmentState { .ready }

    func scan(timeout: Duration) async throws -> [PeripheralDiscovery] {
        [PeripheralDiscovery(identifier: "peripheral-a", rssi: -50)]
    }

    func connect(identifier: String, timeout: Duration) async throws -> any BleTransport {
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
        central: any BleCentral,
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
            central: central,
            context: context,
            now: { fixedDate }
        )
    }

    @Test("Import connect timeout is recorded as a failed import entry and rethrown unchanged")
    func importConnectFailureRecorded() async throws {
        let log = ImportDiagnosticsLog()
        let session = makeSession(
            log: log,
            central: ConnectFailureProvider(failure: .connectionTimeout)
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
        #expect(entry.outcome == .failed)
        #expect(entry.errorCodes == ["timeout"])
        #expect(entry.steps.isEmpty)
        #expect(entry.deviceName == "Peregrine TX")
        #expect(entry.deviceSerial == nil)
        #expect(entry.appVersion == "1.2.3")
        #expect(entry.osVersion == "macOS 15.0")
    }

    @Test("Task-cancelled import connect is recorded as cancelled and returns wasCancelled")
    func importCancelledConnectRecorded() async throws {
        let log = ImportDiagnosticsLog()
        let provider = ConnectingGateProvider()
        let session = makeSession(log: log, central: provider)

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
            central: ConnectFailureProvider(failure: .connectionTimeout)
        )
        _ = try? await session.runImport { _ in }

        let sessions = await log.sessions()
        #expect(sessions.count == 2)
        let text = await log.exportText()
        #expect(text.contains("Session 1"))
        #expect(text.contains("Session 2"))
        #expect(text.contains("App: 1.2.3; OS: macOS 15.0"))
        #expect(text.contains("Device: name=Peregrine TX"))
        #expect(text.contains("Outcome: failed"))
        #expect(text.contains("Steps: none"))
        #expect(text.contains("Error codes: timeout"))
        #expect(!text.contains("serial="))
    }
}
