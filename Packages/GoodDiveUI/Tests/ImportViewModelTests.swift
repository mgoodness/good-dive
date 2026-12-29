import Foundation
import Testing
import GoodDiveDomain
import GoodDiveImport
@testable import GoodDiveUI

actor ScriptedImportSession: ImportSessionDriver {
    private var state: ImportEnvironmentState
    private var environmentFailing = false
    private var steps: [Step]
    private(set) var runCount = 0
    private(set) var openSettingsCount = 0
    private(set) var progressEvents: [ImportProgressEvent] = []
    private var startedContinuation: CheckedContinuation<Void, Never>?
    private var didStart = false
    private var pausedContinuation: CheckedContinuation<Void, Never>?
    private var didPause = false
    private var gate: Gate?
    private var didRequestName = false
    private var nameRequestContinuation: CheckedContinuation<Void, Never>?
    private(set) var receivedComputerName: String?
    private(set) var nameRequestCount = 0
    private var didRequestPeripheralChoice = false
    private var peripheralRequestContinuation: CheckedContinuation<Void, Never>?
    private(set) var offeredPeripherals: [[PeripheralOffer]] = []
    private(set) var receivedPeripheralChoice: String?
    private(set) var peripheralRequestCount = 0
    private(set) var preferredPeripheral: String?
    private(set) var clearPreferredCount = 0
    private var preferredLabel: String?

    struct Gate {
        var continuation: CheckedContinuation<Void, Never>?
        var cancelled: Bool = false
    }

    enum Step {
        case success(ImportResult)
        case failure(ImportFailure)
        case progress(events: [ImportProgressEvent], result: ImportResult)
        case progressThenWait(events: [ImportProgressEvent], cancelledResult: ImportResult)
        case requestName(serial: DiveComputerSerial, result: ImportResult)
        case requestPeripheralChoice(offers: [PeripheralOffer], result: ImportResult)
    }

    init(
        environment: ImportEnvironmentState = .ready,
        steps: [Step] = [.success(ImportResult())],
        preferredLabel: String? = nil
    ) {
        self.state = environment
        self.steps = steps
        self.preferredLabel = preferredLabel
    }

    func setEnvironment(_ state: ImportEnvironmentState) {
        self.state = state
    }

    func setEnvironmentFailing(_ value: Bool) {
        environmentFailing = value
    }

    func environmentState() async throws -> ImportEnvironmentState {
        if environmentFailing {
            throw SimulatedStoreFailure()
        }
        return state
    }

    func openBluetoothSettings() async {
        openSettingsCount += 1
    }

    func waitUntilStarted() async {
        if didStart { return }
        await withCheckedContinuation { continuation in
            startedContinuation = continuation
        }
    }

    func waitUntilPaused() async {
        if didPause { return }
        await withCheckedContinuation { continuation in
            pausedContinuation = continuation
        }
    }

    func waitUntilNameRequested() async {
        if didRequestName { return }
        await withCheckedContinuation { continuation in
            nameRequestContinuation = continuation
        }
    }

    func waitUntilPeripheralChoiceRequested() async {
        if didRequestPeripheralChoice { return }
        await withCheckedContinuation { continuation in
            peripheralRequestContinuation = continuation
        }
    }

    func preferredComputerLabel() async -> String? {
        preferredLabel
    }

    func preferPeripheral(_ identifier: String) async {
        preferredPeripheral = identifier
        preferredLabel = "Preferred computer"
    }

    func clearPreferredComputer() async {
        clearPreferredCount += 1
        preferredPeripheral = nil
        preferredLabel = nil
    }

    func releaseGate() async {
        if let gate {
            self.gate = nil
            gate.continuation?.resume()
        }
    }

    func runImport(
        onProgress: @escaping @Sendable (ImportProgressEvent) async -> Void,
        requestPeripheralChoice: @escaping @Sendable ([PeripheralOffer]) async -> String?,
        requestComputerName: @escaping @Sendable (DiveComputerSerial) async -> String?
    ) async throws -> ImportResult {
        runCount += 1
        didStart = true
        startedContinuation?.resume()
        startedContinuation = nil
        let step: Step = steps.isEmpty ? .success(ImportResult()) : steps.removeFirst()
        switch step {
        case .success(let result):
            return result
        case .failure(let failure):
            throw failure
        case .progress(let events, let result):
            for event in events {
                progressEvents.append(event)
                await onProgress(event)
            }
            return result
        case .progressThenWait(let events, let cancelledResult):
            for event in events {
                progressEvents.append(event)
                await onProgress(event)
            }
            didPause = true
            pausedContinuation?.resume()
            pausedContinuation = nil
            await withTaskCancellationHandler {
                await withCheckedContinuation { continuation in
                    if Task.isCancelled {
                        continuation.resume()
                    } else {
                        gate = Gate(continuation: continuation)
                    }
                }
            } onCancel: {
                Task { await self.releaseGate() }
            }
            return cancelledResult
        case .requestPeripheralChoice(let offers, let result):
            peripheralRequestCount += 1
            offeredPeripherals.append(offers)
            didRequestPeripheralChoice = true
            peripheralRequestContinuation?.resume()
            peripheralRequestContinuation = nil
            let choice = await requestPeripheralChoice(offers)
            receivedPeripheralChoice = choice
            guard choice != nil else {
                return ImportResult(
                    summary: result.summary,
                    warnings: result.warnings,
                    wasCancelled: true,
                    clockSync: result.clockSync
                )
            }
            return result
        case .requestName(let serial, let result):
            nameRequestCount += 1
            didRequestName = true
            nameRequestContinuation?.resume()
            nameRequestContinuation = nil
            let name = await requestComputerName(serial)
            receivedComputerName = name
            guard let name, let normalized = DiveComputer.normalizedName(name) else {
                return ImportResult(
                    summary: result.summary,
                    warnings: result.warnings,
                    wasCancelled: true,
                    clockSync: result.clockSync
                )
            }
            let event = ImportProgressEvent.computerIdentified(
                ImportComputer(serial: serial, name: normalized)
            )
            progressEvents.append(event)
            await onProgress(event)
            return result
        }
    }
}

actor ScriptedBleCentral: BleCentral {
    private var state: ImportEnvironmentState
    private let transport: any BleTransport
    private(set) var openSettingsCount = 0

    init(environment: ImportEnvironmentState = .ready, transport: any BleTransport) {
        self.state = environment
        self.transport = transport
    }

    func setEnvironment(_ state: ImportEnvironmentState) {
        self.state = state
    }

    func environmentState() async -> ImportEnvironmentState {
        state
    }

    func scan(timeout: Duration) async throws -> [PeripheralDiscovery] {
        [PeripheralDiscovery(identifier: "peripheral-a", rssi: -50)]
    }

    func connect(identifier: String, timeout: Duration) async throws -> any BleTransport {
        transport
    }

    func openBluetoothSettings() async {
        openSettingsCount += 1
    }
}

@Suite("Import view model")
@MainActor
struct ImportViewModelTests {
    @Test("Environment precondition is surfaced and blocks import until ready")
    func environmentPreconditionAndRecovery() async {
        let session = ScriptedImportSession(environment: .bluetoothOff)
        let model = ImportViewModel(session: session, diagnosticsLog: ImportDiagnosticsLog())

        await model.load()
        #expect(model.environmentState == .bluetoothOff)
        #expect(model.phase == .idle)
        #expect(model.canStartImport == false)
        #expect(model.scanGuidance == nil)

        model.startImport()
        await model.waitForImportCompletion()
        #expect(await session.runCount == 0)

        await model.performRecovery()
        #expect(await session.openSettingsCount == 1)

        await session.setEnvironment(.ready)
        await model.refreshEnvironment()
        #expect(model.environmentState == .ready)
        #expect(model.canStartImport)
    }

    @Test("Idle ready state shows scan guidance with the connect timeout, not failure wording")
    func idleScanGuidance() async {
        let session = ScriptedImportSession(environment: .ready)
        let model = ImportViewModel(session: session, diagnosticsLog: ImportDiagnosticsLog())
        await model.load()

        let guidance = model.scanGuidance
        #expect(guidance != nil)
        #expect(guidance?.contains("Wake") == true)
        #expect(guidance?.contains("Bluetooth") == true)
        #expect(guidance?.contains("20 s") == true)
        #expect(guidance?.contains("Computer not found") == false)
    }

    @Test("Connect timeout reports bounded guidance and Retry starts a fresh pass")
    func timeoutFailureAndRetry() async {
        let summary = ImportSummary(imported: 1)
        let session = ScriptedImportSession(steps: [
            .failure(.connectionTimeout),
            .success(ImportResult(summary: summary)),
        ])
        let model = ImportViewModel(session: session, diagnosticsLog: ImportDiagnosticsLog())
        await model.load()

        model.startImport()
        await model.waitForImportCompletion()

        #expect(model.phase == .failed(.connectionTimeout))
        #expect(model.failureMessage == ImportFailure.connectionTimeout.message)
        #expect(model.failureMessage?.contains("Computer not found or out of range") == true)
        #expect(model.failureMessage?.contains("wake it and start Bluetooth") == true)
        #expect(model.scanGuidance == nil)
        #expect(await session.runCount == 1)
        #expect(model.lastSummary == nil)

        model.retry()
        await model.waitForImportCompletion()
        #expect(await session.runCount == 2)
        #expect(model.phase == .completed(summary: summary, wasCancelled: false))
        #expect(model.lastSummary == summary)
        #expect(model.scanGuidance == nil)
    }

    @Test("Scan guidance is hidden while running and after cancelled completion")
    func scanGuidanceHiddenWhileRunningAndAfterCancel() async {
        let identity = SourceRecordIdentity(
            computerSerial: DiveComputerSerial("00000000"),
            fingerprint: PNFFingerprint(rawValue: 0x0102_0304)
        )
        let events: [ImportProgressEvent] = [
            .manifestLoaded(diveCount: 2),
            .diveStarted(index: 1, total: 2, identity: identity),
        ]
        let summary = ImportSummary(imported: 1)
        let session = ScriptedImportSession(steps: [
            .progressThenWait(
                events: events,
                cancelledResult: ImportResult(summary: summary, wasCancelled: true)
            )
        ])
        let model = ImportViewModel(session: session, diagnosticsLog: ImportDiagnosticsLog())
        await model.load()
        #expect(model.scanGuidance != nil)

        model.startImport()
        await session.waitUntilPaused()
        #expect(model.isRunning)
        #expect(model.scanGuidance == nil)

        model.cancelImport()
        await model.waitForImportCompletion()
        #expect(model.phase == .completed(summary: summary, wasCancelled: true))
        #expect(model.scanGuidance == nil)
    }

    @Test("Progress drives per-dive state and skipped failures while session continues")
    func progressReportsPerDiveAndSkippedFailures() async {
        let serial = DiveComputerSerial("00000000")
        let identity1 = SourceRecordIdentity(
            computerSerial: serial,
            fingerprint: PNFFingerprint(rawValue: 0x0102_0304)
        )
        let identity2 = SourceRecordIdentity(
            computerSerial: serial,
            fingerprint: PNFFingerprint(rawValue: 0x0506_0708)
        )
        let identity3 = SourceRecordIdentity(
            computerSerial: serial,
            fingerprint: PNFFingerprint(rawValue: 0x090A_0B0C)
        )
        let name1 = ImportDiveName(number: 1, fingerprint: identity1.fingerprint)
        let name2 = ImportDiveName(number: nil, fingerprint: identity2.fingerprint)
        let name3 = ImportDiveName(number: 3, fingerprint: identity3.fingerprint)
        let skipped = [
            ImportSkippedDive(
                identity: identity2, fingerprint: identity2.fingerprint.rawValue, reason: "Corrupt log", name: name2),
            ImportSkippedDive(
                identity: identity3, fingerprint: identity3.fingerprint.rawValue, reason: "Already imported",
                name: name3),
        ]
        let summary = ImportSummary(imported: 1, refreshed: 0, skipped: skipped)
        let warning = ImportWarning(
            kind: .newerFirmware,
            identity: identity1,
            logversion: 18,
            firmwareVersion: 110,
            message: "Newer firmware — some fields may be missing"
        )
        let events: [ImportProgressEvent] = [
            .manifestLoaded(diveCount: 3),
            .diveStarted(index: 1, total: 3, identity: identity1),
            .diveFinished(index: 1, total: 3, identity: identity1, name: name1, outcome: .imported),
            .diveStarted(index: 2, total: 3, identity: identity2),
            .diveFinished(
                index: 2, total: 3, identity: identity2, name: name2, outcome: .skipped(reason: "Corrupt log")),
            .diveStarted(index: 3, total: 3, identity: identity3),
            .diveFinished(
                index: 3, total: 3, identity: identity3, name: name3, outcome: .skipped(reason: "Already imported")),
        ]
        let session = ScriptedImportSession(steps: [
            .progress(events: events, result: ImportResult(summary: summary, warnings: [warning]))
        ])
        let model = ImportViewModel(session: session, diagnosticsLog: ImportDiagnosticsLog())
        await model.load()

        model.startImport()
        await model.waitForImportCompletion()

        #expect(model.phase == .completed(summary: summary, wasCancelled: false))
        #expect(model.lastSummary == summary)
        #expect(model.lastWarnings == [warning])
        #expect(model.liveSkipped == skipped)
        #expect(await session.progressEvents == events)
    }

    @Test("Automatic clock sync outcome is surfaced with a short note, and a failure as a warning")
    func automaticClockSyncOutcomeIsSurfaced() async {
        let failure = ClockSyncFailure.rejected(code: "nak")
        let warning = ImportWarning(
            kind: .clockSyncFailed,
            identity: nil,
            logversion: nil,
            firmwareVersion: nil,
            message: failure.message
        )
        let session = ScriptedImportSession(steps: [
            .success(ImportResult(clockSync: .synced(localSeconds: 0x6B31_84FB))),
            .success(ImportResult(warnings: [warning], clockSync: .failed(failure))),
            .success(ImportResult()),
        ])
        let model = ImportViewModel(session: session, diagnosticsLog: ImportDiagnosticsLog())
        await model.load()

        model.startImport()
        await model.waitForImportCompletion()
        #expect(model.lastClockSync == .synced(localSeconds: 0x6B31_84FB))
        #expect(
            ImportPresentation.autoClockSyncNote(model.lastClockSync)
                == "Computer clock synced to 21:36, this device's local time")

        model.startImport()
        await model.waitForImportCompletion()
        #expect(model.lastClockSync == .failed(failure))
        #expect(model.lastWarnings == [warning])
        #expect(ImportPresentation.autoClockSyncNote(model.lastClockSync) == nil)

        model.startImport()
        await model.waitForImportCompletion()
        #expect(model.lastClockSync == nil)
    }

    @Test("Disconnect reports imported count and Retry runs another fresh pass")
    func disconnectReportsImportedCountAndRetry() async {
        let session = ScriptedImportSession(steps: [
            .failure(.disconnected(importedCount: 2)),
            .success(ImportResult(summary: ImportSummary(imported: 1))),
        ])
        let model = ImportViewModel(session: session, diagnosticsLog: ImportDiagnosticsLog())
        await model.load()

        model.startImport()
        await model.waitForImportCompletion()

        #expect(model.phase == .failed(.disconnected(importedCount: 2)))
        #expect(model.failureMessage == ImportFailure.disconnected(importedCount: 2).message)
        #expect(model.failureMessage?.contains("2 dives") == true)
        #expect(model.failureMessage?.contains("Retry") == true)

        model.retry()
        await model.waitForImportCompletion()
        #expect(await session.runCount == 2)
        #expect(model.phase == .completed(summary: ImportSummary(imported: 1), wasCancelled: false))
    }

    @Test("Cancel stops cleanly, keeps completed dives and shows no error dialog")
    func cancelStopsCleanlyWithNoError() async {
        let identity = SourceRecordIdentity(
            computerSerial: DiveComputerSerial("00000000"),
            fingerprint: PNFFingerprint(rawValue: 0x0102_0304)
        )
        let events: [ImportProgressEvent] = [
            .manifestLoaded(diveCount: 2),
            .diveStarted(index: 1, total: 2, identity: identity),
            .diveFinished(
                index: 1, total: 2, identity: identity,
                name: ImportDiveName(number: 1, fingerprint: identity.fingerprint), outcome: .imported),
            .diveStarted(index: 2, total: 2, identity: identity),
        ]
        let summary = ImportSummary(imported: 1)
        let session = ScriptedImportSession(steps: [
            .progressThenWait(
                events: events,
                cancelledResult: ImportResult(summary: summary, wasCancelled: true)
            )
        ])
        let model = ImportViewModel(session: session, diagnosticsLog: ImportDiagnosticsLog())
        await model.load()

        model.startImport()
        await session.waitUntilPaused()
        #expect(model.phase == .importingDive(index: 2, total: 2, identity: identity))
        model.cancelImport()
        await model.waitForImportCompletion()

        #expect(model.phase == .completed(summary: summary, wasCancelled: true))
        #expect(model.lastSummary == summary)
        #expect(model.failureMessage == nil)
        #expect(model.isRunning == false)
    }

    @Test("Pipeline session bridges provider precondition, timeout failures and diagnostics")
    func pipelineSessionBridgesTimeoutAndDiagnostics() async throws {
        let store = InMemoryGoodDiveStore()
        let log = ImportDiagnosticsLog()
        let pipeline = ImportPipeline(
            store: store,
            diagnosticsLog: log,
            now: { Date(timeIntervalSince1970: 1_800_000_000) }
        )
        let provider = ScriptedBleCentral(
            environment: .bluetoothAccessDenied,
            transport: FakeBleTransport(events: [.timeout, .timeout, .timeout])
        )
        let session = PipelineImportSession(pipeline: pipeline, central: provider)
        let model = ImportViewModel(session: session, diagnosticsLog: log)

        await model.load()
        #expect(model.environmentState == .bluetoothAccessDenied)
        #expect(model.recoveryActionTitle == "Open Settings")
        await model.performRecovery()
        #expect(await provider.openSettingsCount == 1)

        await provider.setEnvironment(.ready)
        await model.refreshEnvironment()
        model.startImport()
        await model.waitForImportCompletion()

        #expect(model.phase == .failed(.sessionTimeout(importedCount: 0)))
        #expect(model.failureMessage == ImportFailure.sessionTimeout(importedCount: 0).message)
        let sessions = await log.sessions()
        #expect(sessions.count == 1)
        #expect(sessions[0].outcome == .failed)
        #expect(sessions[0].errorCodes.contains("timeout"))
        #expect(model.diagnosticsSessions == sessions)
        let exported = await log.exportText()
        #expect(model.diagnosticsText == exported)
        #expect(model.diagnosticsText.contains("Good Dive Import Diagnostics"))
        #expect(model.diagnosticsText.contains("Outcome: failed"))
        #expect(model.diagnosticsText.contains("error=timeout"))
    }

    @Test("Mid-session timeout reports the imported count and Retry instead of connect guidance")
    func sessionTimeoutReportsImportedCount() async {
        let session = ScriptedImportSession(steps: [
            .failure(.sessionTimeout(importedCount: 2))
        ])
        let model = ImportViewModel(session: session, diagnosticsLog: ImportDiagnosticsLog())
        await model.load()
        model.startImport()
        await model.waitForImportCompletion()
        #expect(model.phase == .failed(.sessionTimeout(importedCount: 2)))
        #expect(model.failureMessage == "Import timed out after 2 dives — Retry")
        #expect(ImportFailure.sessionTimeout(importedCount: 1).message.contains("1 dive"))
    }

    @Test("Cancelling while connecting stops cleanly with no error card")
    func cancelDuringConnect() async throws {
        let store = InMemoryGoodDiveStore()
        let pipeline = ImportPipeline(
            store: store,
            now: { Date(timeIntervalSince1970: 1_800_000_000) }
        )
        let provider = ConnectingGateCentral()
        let session = PipelineImportSession(pipeline: pipeline, central: provider)
        let model = ImportViewModel(session: session, diagnosticsLog: ImportDiagnosticsLog())
        await model.load()

        model.startImport()
        await provider.waitUntilConnectStarted()
        #expect(model.phase == .connecting)
        model.cancelImport()
        await model.waitForImportCompletion()

        #expect(model.phase == .completed(summary: ImportSummary(), wasCancelled: true))
        #expect(model.failureMessage == nil)
        #expect(model.isRunning == false)
        #expect(try await store.dives().isEmpty)
    }

    @Test("Unknown computer prompts for a name, shows its serial, then completes with that name")
    func unknownComputerPromptsForNameAndContinues() async {
        let serial = DiveComputerSerial("00000000")
        let summary = ImportSummary(imported: 1)
        let session = ScriptedImportSession(steps: [
            .requestName(serial: serial, result: ImportResult(summary: summary))
        ])
        let model = ImportViewModel(session: session, diagnosticsLog: ImportDiagnosticsLog())
        await model.load()

        model.startImport()
        await session.waitUntilNameRequested()
        await waitForNamePrompt(model)
        #expect(model.phase == .namingComputer(serial: serial))
        #expect(model.isRunning)
        #expect(model.computerDisplayName == "Serial 00000000")
        #expect(model.canStartImport == false)

        model.confirmComputerName("  My Peregrine TX  ")
        await model.waitForImportCompletion()

        #expect(await session.nameRequestCount == 1)
        #expect(await session.receivedComputerName == "My Peregrine TX")
        #expect(model.phase == .completed(summary: summary, wasCancelled: false))
        #expect(model.computerDisplayName == "My Peregrine TX")
        #expect(model.namingComputerSerial == nil)
    }

    @Test("Cancelling the computer name prompt disconnects cleanly with nothing imported")
    func cancelComputerNamePromptCancelsImport() async {
        let serial = DiveComputerSerial("00000000")
        let session = ScriptedImportSession(steps: [
            .requestName(serial: serial, result: ImportResult())
        ])
        let model = ImportViewModel(session: session, diagnosticsLog: ImportDiagnosticsLog())
        await model.load()

        model.startImport()
        await session.waitUntilNameRequested()
        await waitForNamePrompt(model)
        model.cancelComputerNamePrompt()
        await model.waitForImportCompletion()

        #expect(await session.nameRequestCount == 1)
        #expect(await session.receivedComputerName == nil)
        #expect(model.phase == .completed(summary: ImportSummary(), wasCancelled: true))
        #expect(model.failureMessage == nil)
        #expect(model.namingComputerSerial == nil)
        #expect(model.isRunning == false)
    }

    @Test("Cancelling the import while the name prompt is open stops cleanly")
    func cancelImportDuringNamePromptStopsCleanly() async {
        let serial = DiveComputerSerial("00000000")
        let session = ScriptedImportSession(steps: [
            .requestName(serial: serial, result: ImportResult())
        ])
        let model = ImportViewModel(session: session, diagnosticsLog: ImportDiagnosticsLog())
        await model.load()

        model.startImport()
        await session.waitUntilNameRequested()
        await waitForNamePrompt(model)
        model.cancelImport()
        await model.waitForImportCompletion()

        #expect(await session.receivedComputerName == nil)
        #expect(model.phase == .completed(summary: ImportSummary(), wasCancelled: true))
        #expect(model.namingComputerSerial == nil)
        #expect(model.failureMessage == nil)
    }

    @Test("A known named computer completes without prompting and is shown by name")
    func knownComputerSkipsPromptAndShowsName() async {
        let serial = DiveComputerSerial("12345678")
        let computer = ImportComputer(serial: serial, name: "Backup Peregrine")
        let summary = ImportSummary(imported: 1)
        let session = ScriptedImportSession(steps: [
            .progress(events: [.computerIdentified(computer)], result: ImportResult(summary: summary))
        ])
        let model = ImportViewModel(session: session, diagnosticsLog: ImportDiagnosticsLog())
        await model.load()

        model.startImport()
        await model.waitForImportCompletion()

        #expect(await session.nameRequestCount == 0)
        #expect(model.currentComputer == computer)
        #expect(model.computerDisplayName == "Backup Peregrine")
        #expect(model.phase == .completed(summary: summary, wasCancelled: false))
    }

    private func waitForNamePrompt(_ model: ImportViewModel) async {
        for _ in 0..<10_000 {
            if model.namingComputerSerial != nil { return }
            await Task.yield()
        }
        Issue.record("Computer name prompt did not open")
    }

    @Test("Pre-cancelled import task returns cancelled without connecting")
    func preCancelledTask() async throws {
        let provider = ConnectingGateCentral()
        let pipeline = ImportPipeline(
            store: InMemoryGoodDiveStore(),
            now: { Date(timeIntervalSince1970: 1_800_000_000) }
        )
        let session = PipelineImportSession(pipeline: pipeline, central: provider)
        let task = Task { () -> ImportResult in
            withUnsafeCurrentTask { $0?.cancel() }
            return try await session.runImport { _ in }
        }
        let result = try await task.value
        #expect(result.wasCancelled)
        #expect(await provider.connectCallCount == 0)
    }
}

/// Central whose connect suspends until the task is cancelled.
actor ConnectingGateCentral: BleCentral {
    private var started = false
    private var connectCallCountStorage = 0
    private var waiters: [CheckedContinuation<Void, Never>] = []
    private var continuation: CheckedContinuation<any BleTransport, Error>?

    var connectCallCount: Int { connectCallCountStorage }

    func environmentState() async -> ImportEnvironmentState { .ready }

    func openBluetoothSettings() async {}

    func waitUntilConnectStarted() async {
        if started { return }
        await withCheckedContinuation { continuation in
            waiters.append(continuation)
        }
    }

    func scan(timeout: Duration) async throws -> [PeripheralDiscovery] {
        [PeripheralDiscovery(identifier: "peripheral-a", rssi: -50)]
    }

    func connect(identifier: String, timeout: Duration) async throws -> any BleTransport {
        connectCallCountStorage += 1
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation {
                (continuation: CheckedContinuation<any BleTransport, Error>) in
                if Task.isCancelled {
                    continuation.resume(throwing: CancellationError())
                    return
                }
                self.continuation = continuation
                self.started = true
                let pending = self.waiters
                self.waiters = []
                for waiter in pending {
                    waiter.resume()
                }
            }
        } onCancel: {
            Task { await self.cancelConnect() }
        }
    }

    private func cancelConnect() {
        continuation?.resume(throwing: CancellationError())
        continuation = nil
    }
}
