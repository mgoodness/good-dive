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
        case choosingPeripheral([PeripheralOffer])
        case readingManifest
        case namingComputer(serial: DiveComputerSerial)
        case importingDive(index: Int, total: Int, identity: SourceRecordIdentity)
        case completed(summary: ImportSummary, wasCancelled: Bool)
        case failed(ImportFailure)
    }

    public private(set) var phase: Phase = .idle
    public private(set) var environmentState: ImportEnvironmentState = .ready
    public private(set) var lastSummary: ImportSummary?
    public private(set) var lastWarnings: [ImportWarning] = []
    /// Outcome of the last import's automatic **Clock sync**; `nil` when it did not run.
    public private(set) var lastClockSync: ImportClockSyncOutcome?
    public private(set) var liveSkipped: [ImportSkippedDive] = []
    public private(set) var manifestDiveCount: Int = 0
    /// The computer the current or last import uses, once identified.
    public private(set) var currentComputer: ImportComputer?
    /// Serial currently prompting for a name; `nil` when no prompt is open.
    public private(set) var namingComputerSerial: DiveComputerSerial?
    /// Offer shown while the diver chooses among several matching peripherals.
    public var peripheralOffers: [PeripheralOffer] {
        if case .choosingPeripheral(let offers) = phase { return offers }
        return []
    }
    /// Whether the picker's chosen computer becomes the preferred computer.
    public var preferChosenPeripheral = false
    /// Label of the preferred computer for this device, when one is set.
    public private(set) var preferredComputerLabel: String?
    /// Label shown for the import's computer: its name or "Serial …".
    public var computerDisplayName: String? {
        if let currentComputer { return currentComputer.displayName }
        if let serial = namingComputerSerial { return ImportComputer(serial: serial).displayName }
        return nil
    }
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
    @ObservationIgnored private var liveSummary = ImportSummary()
    @ObservationIgnored private var nameContinuation: CheckedContinuation<String?, Never>?
    @ObservationIgnored private var peripheralContinuation: CheckedContinuation<String?, Never>?

    public init(
        session: any ImportSessionDriver,
        diagnosticsLog: ImportDiagnosticsLog = ImportDiagnosticsLog()
    ) {
        self.session = session
        self.diagnosticsLog = diagnosticsLog
    }

    public var canStartImport: Bool {
        environmentState == .ready && !isRunning
    }

    public var isRunning: Bool {
        switch phase {
        case .connecting, .choosingPeripheral, .readingManifest, .namingComputer, .importingDive:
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
        return
            "Wake the computer and start Bluetooth before scanning — the connect attempt times out after ~\(ImportFailure.connectTimeoutSeconds) s"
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
            await refreshPreferredComputer()
            loadState.succeed(makePresentation())
        } catch {
            loadState.fail("Could not load import: \(error.localizedDescription)")
        }
    }

    /// Refreshes the preferred-computer label from the session (device-local).
    public func refreshPreferredComputer() async {
        preferredComputerLabel = await session.preferredComputerLabel()
    }

    /// Forgets the preferred computer so the next scan asks again.
    public func clearPreferredComputer() async {
        await session.clearPreferredComputer()
        await refreshPreferredComputer()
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
        cancelPeripheralChoice()
        cancelComputerNamePrompt()
        importTask?.cancel()
    }

    /// Connects to the chosen peripheral, optionally remembering it as the
    /// preferred computer.
    public func choosePeripheral(_ identifier: String) async {
        guard case .choosingPeripheral = phase else { return }
        let prefersChosen = preferChosenPeripheral
        preferChosenPeripheral = false
        if prefersChosen {
            await session.preferPeripheral(identifier)
        }
        resumePeripheralChoice(with: identifier)
        if prefersChosen {
            await refreshPreferredComputer()
        }
    }

    /// Cancels the picker; the import disconnects with nothing downloaded.
    public func cancelPeripheralChoice() {
        guard case .choosingPeripheral = phase else { return }
        preferChosenPeripheral = false
        resumePeripheralChoice(with: nil)
    }

    /// Confirms the name for the prompted computer and continues the import.
    public func confirmComputerName(_ raw: String) {
        guard let serial = namingComputerSerial,
            let normalized = DiveComputer.normalizedName(raw)
        else { return }
        resumeNamePrompt(with: normalized, serial: serial)
    }

    /// Cancels the naming prompt; the import disconnects cleanly with nothing
    /// downloaded or written.
    public func cancelComputerNamePrompt() {
        guard let serial = namingComputerSerial else { return }
        resumeNamePrompt(with: nil, serial: serial)
    }

    public func waitForImportCompletion() async {
        let task = importTask
        await task?.value
    }

    private func performImport() async {
        liveSummary = ImportSummary()
        liveSkipped = []
        lastWarnings = []
        lastClockSync = nil
        manifestDiveCount = 0
        currentComputer = nil
        namingComputerSerial = nil
        phase = .connecting
        do {
            let result = try await session.runImport(
                onProgress: { [weak self] event in
                    await self?.handleProgress(event)
                },
                requestPeripheralChoice: { [weak self] offers in
                    guard let self else { return nil }
                    return await self.requestPeripheralChoice(offers)
                },
                requestComputerName: { [weak self] serial in
                    guard let self else { return nil }
                    return await self.requestComputerName(serial: serial)
                }
            )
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
        await refreshPreferredComputer()
    }

    private func handleProgress(_ event: ImportProgressEvent) {
        switch event {
        case .connecting:
            phase = .connecting
        case .readingManifest:
            phase = .readingManifest
        case .computerIdentified(let computer):
            currentComputer = computer
        case .manifestLoaded(let diveCount):
            manifestDiveCount = diveCount
        case .diveStarted(let index, let total, let identity):
            manifestDiveCount = total
            phase = .importingDive(index: index, total: total, identity: identity)
        case .diveFinished(_, _, let identity, let name, let outcome):
            switch outcome {
            case .imported:
                liveSummary.imported += 1
            case .refreshed:
                liveSummary.refreshed += 1
            case .skipped(let reason):
                let skipped = ImportSkippedDive(
                    identity: identity,
                    fingerprint: identity.fingerprint.rawValue,
                    reason: reason,
                    name: name
                )
                liveSummary.skipped.append(skipped)
                liveSkipped = liveSummary.skipped
            }
        }
    }

    private func requestPeripheralChoice(_ offers: [PeripheralOffer]) async -> String? {
        if Task.isCancelled { return nil }
        preferChosenPeripheral = false
        phase = .choosingPeripheral(offers)
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                if Task.isCancelled {
                    continuation.resume(returning: nil)
                } else {
                    peripheralContinuation = continuation
                }
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                self?.resumePeripheralChoice(with: nil)
            }
        }
    }

    private func resumePeripheralChoice(with identifier: String?) {
        let continuation = peripheralContinuation
        peripheralContinuation = nil
        if case .choosingPeripheral = phase {
            phase = .connecting
        }
        continuation?.resume(returning: identifier)
    }

    private func requestComputerName(serial: DiveComputerSerial) async -> String? {
        if Task.isCancelled { return nil }
        namingComputerSerial = serial
        phase = .namingComputer(serial: serial)
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                if Task.isCancelled {
                    continuation.resume(returning: nil)
                } else {
                    nameContinuation = continuation
                }
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                self?.resumeNamePrompt(with: nil, serial: serial)
            }
        }
    }

    private func resumeNamePrompt(with name: String?, serial: DiveComputerSerial) {
        guard namingComputerSerial == serial else { return }
        namingComputerSerial = nil
        if case .namingComputer = phase {
            phase = .readingManifest
        }
        let continuation = nameContinuation
        nameContinuation = nil
        continuation?.resume(returning: name)
    }
}
