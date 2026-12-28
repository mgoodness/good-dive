import Foundation
import Observation
import GoodDiveDomain
import GoodDiveImport

/// Fully loaded import screen presentation consumed non-optionally by the
/// screen wrapper; the import view renders only after its initial load.
struct ImportScreenPresentation: Equatable {
    let environmentState: ImportEnvironmentState
    let diagnosticsSessions: [ImportDiagnosticsSession]
    let diagnosticsText: String
}

/// `@MainActor` state machine and presentation model for the BLE-only Import
/// screen (SPEC §4.3, §6.2; ADR-0012).
@MainActor
@Observable
public final class ImportViewModel {
    public enum Phase: Equatable, Sendable {
        case idle
        case connecting
        case readingManifest
        case importingDive(index: Int, total: Int, identity: SourceRecordIdentity)
        case completed(summary: ImportSummary, wasCancelled: Bool)
        case failed(ImportFailure)
    }

    /// Inline status of the manual **Clock sync**, kept apart from `phase` so
    /// a sync never touches an import or its summary.
    public enum ClockSyncStatus: Equatable, Sendable {
        case idle
        case syncing
        case succeeded(localSeconds: UInt32)
        case failed(ClockSyncFailure)
    }

    public private(set) var phase: Phase = .idle
    public private(set) var clockSyncStatus: ClockSyncStatus = .idle
    public private(set) var environmentState: ImportEnvironmentState = .ready
    public private(set) var lastSummary: ImportSummary?
    public private(set) var lastWarnings: [ImportWarning] = []
    /// Outcome of the last import's automatic **Clock sync**; `nil` when it did not run.
    public private(set) var lastClockSync: ImportClockSyncOutcome?
    public private(set) var liveSkipped: [ImportSkippedDive] = []
    public private(set) var manifestDiveCount: Int = 0
    public private(set) var diagnosticsSessions: [ImportDiagnosticsSession] = []
    public private(set) var diagnosticsText: String = ""
    private var loadState = LoadStateStore<ImportScreenPresentation>()
    /// Loaded import screen presentation; `.initialLoading` until `load()` finishes.
    var state: LoadState<ImportScreenPresentation> { loadState.state }
    /// Error from a load or refresh after `.loaded`; loaded content stays visible.
    var reloadErrorMessage: String? { loadState.reloadErrorMessage }
    @ObservationIgnored public let session: any ImportSessionDriver
    @ObservationIgnored public let diagnosticsLog: ImportDiagnosticsLog
    @ObservationIgnored private var importTask: Task<Void, Never>?
    @ObservationIgnored private var clockSyncTask: Task<Void, Never>?
    @ObservationIgnored private var liveSummary = ImportSummary()

    public init(
        session: any ImportSessionDriver,
        diagnosticsLog: ImportDiagnosticsLog = ImportDiagnosticsLog()
    ) {
        self.session = session
        self.diagnosticsLog = diagnosticsLog
    }

    public var canStartImport: Bool {
        environmentState == .ready && !isRunning && !isSyncingClock
    }

    public var isSyncingClock: Bool {
        clockSyncStatus == .syncing
    }

    public var canSyncClock: Bool {
        canStartImport
    }

    public var isRunning: Bool {
        switch phase {
        case .connecting, .readingManifest, .importingDive:
            true
        case .idle, .completed, .failed:
            false
        }
    }

    /// Plain failure message for alert-free inline failure reporting.
    public var failureMessage: String? {
        guard case .failed(let failure) = phase else { return nil }
        return failure.message
    }

    /// State-aware guidance shown beside the scan action only when idle and
    /// ready; hidden while running, after completion and after failures (#47).
    public var scanGuidance: String? {
        guard phase == .idle, environmentState == .ready else { return nil }
        return "Wake the computer and start Bluetooth before scanning — the connect attempt times out after ~\(ImportFailure.connectTimeoutSeconds) s"
    }

    /// Recovery action label for the current precondition state.
    public var recoveryActionTitle: String? {
        switch environmentState.recoveryAction {
        case .none: nil
        case .turnOnBluetooth: "Open Bluetooth Settings"
        case .openSettings: "Open Settings"
        }
    }

    public func load() async {
        loadState.beginLoad()
        do {
            environmentState = try await session.environmentState()
            diagnosticsSessions = await diagnosticsLog.sessions()
            diagnosticsText = await diagnosticsLog.exportText()
            loadState.succeed(makePresentation())
        } catch {
            loadState.fail("Could not load import: \(error.localizedDescription)")
        }
    }

    /// Refreshes the local diagnostics view and share-sheet export text.
    public func refreshDiagnostics() async {
        diagnosticsSessions = await diagnosticsLog.sessions()
        diagnosticsText = await diagnosticsLog.exportText()
        loadState.publishIfLoaded(makePresentation())
    }

    public func refreshEnvironment() async {
        do {
            environmentState = try await session.environmentState()
            loadState.publishIfLoaded(makePresentation())
        } catch {
            loadState.fail("Could not refresh import: \(error.localizedDescription)")
        }
    }

    private func makePresentation() -> ImportScreenPresentation {
        ImportScreenPresentation(
            environmentState: environmentState,
            diagnosticsSessions: diagnosticsSessions,
            diagnosticsText: diagnosticsText
        )
    }

    public func performRecovery() async {
        guard environmentState != .ready else { return }
        await session.openBluetoothSettings()
    }

    public func startImport() {
        guard canStartImport else { return }
        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.performImport()
        }
        importTask = task
    }

    /// Retry runs a fresh manifest-driven pass (ADR-0012).
    public func retry() {
        startImport()
    }

    /// Requests a clean stop: completed dives stay saved, any partial dive is
    /// discarded by the pipeline and no error is shown (ADR-0012).
    public func cancelImport() {
        importTask?.cancel()
    }

    public func waitForImportCompletion() async {
        let task = importTask
        await task?.value
    }

    /// Starts a manual **Clock sync**. Refused (inline, `.busy`) while an
    /// import runs; a no-op while Bluetooth is not ready or a sync is running.
    public func syncClock() {
        if isRunning {
            clockSyncStatus = .failed(.busy)
            return
        }
        guard canSyncClock else { return }
        clockSyncStatus = .syncing
        clockSyncTask = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.performClockSync()
        }
    }

    public func cancelClockSync() {
        clockSyncTask?.cancel()
    }

    public func waitForClockSyncCompletion() async {
        let task = clockSyncTask
        await task?.value
    }

    private func performClockSync() async {
        do {
            let result = try await session.syncClock()
            clockSyncStatus = .succeeded(localSeconds: result.localSeconds)
        } catch is CancellationError {
            clockSyncStatus = .idle
        } catch {
            clockSyncStatus = .failed(ClockSyncFailure.map(error))
        }
        await refreshDiagnostics()
    }

    private func performImport() async {
        clockSyncStatus = .idle
        liveSummary = ImportSummary()
        liveSkipped = []
        lastWarnings = []
        lastClockSync = nil
        manifestDiveCount = 0
        phase = .connecting
        do {
            let result = try await session.runImport { [weak self] event in
                await self?.handleProgress(event)
            }
            lastSummary = result.summary
            lastWarnings = result.warnings
            lastClockSync = result.clockSync
            liveSkipped = result.summary.skipped
            phase = .completed(summary: result.summary, wasCancelled: result.wasCancelled)
        } catch let failure as ImportFailure {
            phase = .failed(failure)
        } catch is CancellationError {
            let summary = liveSummary
            lastSummary = summary
            phase = .completed(summary: summary, wasCancelled: true)
        } catch {
            phase = .failed(.refused(.protocolViolation("Unexpected import error")))
        }
        await refreshDiagnostics()
    }

    private func handleProgress(_ event: ImportProgressEvent) {
        switch event {
        case .connecting:
            phase = .connecting
        case .readingManifest:
            phase = .readingManifest
        case .manifestLoaded(let diveCount):
            manifestDiveCount = diveCount
        case .diveStarted(let index, let total, let identity):
            manifestDiveCount = total
            phase = .importingDive(index: index, total: total, identity: identity)
        case .diveFinished(_, _, let identity, let outcome):
            switch outcome {
            case .imported:
                liveSummary.imported += 1
            case .refreshed:
                liveSummary.refreshed += 1
            case .skipped(let reason):
                let skipped = ImportSkippedDive(
                    identity: identity,
                    fingerprint: identity.fingerprint.rawValue,
                    reason: reason
                )
                liveSummary.skipped.append(skipped)
                liveSkipped = liveSummary.skipped
            }
        }
    }
}
