import Foundation
import GoodDiveDomain

/// What happened to one imported dive.
public enum ImportDiveDisposition: Equatable, Sendable {
    /// A new source record and derived dive were committed.
    case imported
    /// An existing source record was refreshed; logbook edits and Overrides
    /// were preserved by the store.
    case refreshed
    /// The source identity is an absorbed or split alias and resolved to the
    /// derived dive(s) instead of recreating an original.
    case resolvedToAlias([UUID])
    /// The dive was skipped without committing anything.
    case skipped(reason: String)
}

/// Outcome of importing one decompressed PNF dive.
public struct ImportDiveOutcome: Equatable, Sendable {
    public let identity: SourceRecordIdentity
    public let recordID: UUID
    public let disposition: ImportDiveDisposition
    public let warnings: [ImportWarning]

    public init(
        identity: SourceRecordIdentity,
        recordID: UUID,
        disposition: ImportDiveDisposition,
        warnings: [ImportWarning]
    ) {
        self.identity = identity
        self.recordID = recordID
        self.disposition = disposition
        self.warnings = warnings
    }
}

/// A decompressed PNF dive ready for in-memory import.
public struct PNFImportItem: Equatable, Sendable {
    public let pnfData: Data
    public let serial: String
    public let firmwareString: String?
    /// Canonical identity hint (e.g. from a manifest entry) used for skipped
    /// reporting when the stream is corrupt and cannot be parsed.
    public let identityHint: SourceRecordIdentity?

    public init(
        pnfData: Data,
        serial: String,
        firmwareString: String? = nil,
        identityHint: SourceRecordIdentity? = nil
    ) {
        self.pnfData = pnfData
        self.serial = serial
        self.firmwareString = firmwareString
        self.identityHint = identityHint
    }
}

/// One skipped dive in an ephemeral import summary.
public struct ImportSkippedDive: Equatable, Sendable {
    public let identity: SourceRecordIdentity?
    public let fingerprint: UInt32?
    public let reason: String

    public init(
        identity: SourceRecordIdentity?,
        fingerprint: UInt32? = nil,
        reason: String
    ) {
        self.identity = identity
        self.fingerprint = fingerprint
        self.reason = reason
    }

    /// Canonical deterministic UUID when the identity is known.
    public var id: UUID? {
        identity?.deterministicUUID
    }
}

/// Ephemeral end-of-import summary (SPEC §4.3).
public struct ImportSummary: Equatable, Sendable {
    public var imported: Int = 0
    public var refreshed: Int = 0
    public var skipped: [ImportSkippedDive] = []

    public var skippedCount: Int { skipped.count }

    public init(
        imported: Int = 0,
        refreshed: Int = 0,
        skipped: [ImportSkippedDive] = []
    ) {
        self.imported = imported
        self.refreshed = refreshed
        self.skipped = skipped
    }
}


/// Outcome of the automatic **Clock sync** an import ran at its start.
public enum ImportClockSyncOutcome: Equatable, Sendable {
    case synced(localSeconds: UInt32)
    case failed(ClockSyncFailure)
}

/// Result of an import pass.
public struct ImportResult: Equatable, Sendable {
    public var summary: ImportSummary
    public var warnings: [ImportWarning]
    public var wasCancelled: Bool
    /// `nil` when the import did not request a **Clock sync**.
    public var clockSync: ImportClockSyncOutcome?

    public init(
        summary: ImportSummary = ImportSummary(),
        warnings: [ImportWarning] = [],
        wasCancelled: Bool = false,
        clockSync: ImportClockSyncOutcome? = nil
    ) {
        self.summary = summary
        self.warnings = warnings
        self.wasCancelled = wasCancelled
        self.clockSync = clockSync
    }
}


/// Non-sensitive context recorded in local import diagnostics.
public struct ImportRunContext: Equatable, Sendable {
    public let appVersion: String
    public let osVersion: String
    public let deviceName: String?

    public init(
        appVersion: String = "unknown",
        osVersion: String = "unknown",
        deviceName: String? = nil
    ) {
        self.appVersion = appVersion
        self.osVersion = osVersion
        self.deviceName = deviceName
    }
}

/// Imports BLE-downloaded PNF dives into a `GoodDiveStore` as immutable
/// Source records with canonical identities, derived dives, sample series and
/// reasoned Pressure gaps.
public struct ImportPipeline: Sendable {
    public typealias Clock = @Sendable () -> Date

    public let store: any GoodDiveStore
    private let now: Clock
    private let diagnosticsLog: ImportDiagnosticsLog?

    public init(
        store: any GoodDiveStore,
        diagnosticsLog: ImportDiagnosticsLog? = nil,
        now: @escaping Clock = { Date() }
    ) {
        self.store = store
        self.diagnosticsLog = diagnosticsLog
        self.now = now
    }

    /// Imports one already-decompressed PNF stream, committing it atomically
    /// as one `SourceRecordBundle`.
    public func importDive(
        pnfData: Data,
        serial: String,
        firmwareString: String? = nil
    ) async throws -> ImportDiveOutcome {
        let parsed = try PNFDecoder.decode(pnfData)
        try ImportBundleMapper.validateIdentity(parsed)
        let (bundle, warnings) = try ImportBundleMapper.makeBundle(
            parsed: parsed,
            rawPNF: pnfData,
            serialString: serial,
            firmwareString: firmwareString,
            createdAt: now()
        )
        let outcome = try await store.upsertImportedBundle(bundle)
        return ImportDiveOutcome(
            identity: bundle.sourceRecord.identity,
            recordID: bundle.sourceRecord.id,
            disposition: disposition(for: outcome),
            warnings: warnings
        )
    }

    /// Imports a batch of decompressed PNF dives as one in-memory pass.
    ///
    /// Already-imported identities are skipped without re-committing; a
    /// corrupt dive fails alone and is recorded in the summary while the
    /// remaining dives continue. Strict identity/protocol refusals are
    /// validated before anything is committed.
    public func importDives(_ items: [PNFImportItem]) async throws -> ImportResult {
        enum Prepared {
            case corrupt(PNFImportItem)
            case parsed(PNFImportItem, PNFParsedDive)
        }

        var prepared: [Prepared] = []
        prepared.reserveCapacity(items.count)
        for item in items {
            do {
                let parsed = try PNFDecoder.decode(item.pnfData)
                try ImportBundleMapper.validateIdentity(parsed)
                prepared.append(.parsed(item, parsed))
            } catch is PNFError {
                prepared.append(.corrupt(item))
            }
        }

        var result = ImportResult()
        for entry in prepared {
            switch entry {
            case .corrupt(let item):
                result.summary.skipped.append(
                    ImportSkippedDive(
                        identity: item.identityHint,
                        fingerprint: item.identityHint?.fingerprint.rawValue,
                        reason: "Corrupt log"
                    )
                )
            case .parsed(let item, let parsed):
                let identity = SourceRecordIdentity(
                    computerSerial: DiveComputerSerial(item.serial),
                    fingerprint: PNFFingerprint(bytes: parsed.fingerprint)
                )
                if try await store.sourceRecord(id: identity.deterministicUUID) != nil {
                    result.summary.skipped.append(
                        ImportSkippedDive(
                            identity: identity,
                            fingerprint: identity.fingerprint.rawValue,
                            reason: "Already imported"
                        )
                    )
                    continue
                }
                let (bundle, warnings) = try ImportBundleMapper.makeBundle(
                    parsed: parsed,
                    rawPNF: item.pnfData,
                    serialString: item.serial,
                    firmwareString: item.firmwareString,
                    createdAt: now()
                )
                result.warnings.append(contentsOf: warnings)
                let upsertOutcome = try await store.upsertImportedBundle(bundle)
                switch upsertOutcome {
                case .inserted:
                    result.summary.imported += 1
                case .refreshed:
                    result.summary.refreshed += 1
                case .resolvedToAlias:
                    result.summary.skipped.append(
                        ImportSkippedDive(
                            identity: identity,
                            fingerprint: identity.fingerprint.rawValue,
                            reason: "Resolved to derived dive"
                        )
                    )
                }
            }
        }
        return result
    }

    /// Runs a full manifest-driven BLE import session, committing each dive
    /// atomically after its complete PNF stream decompresses and parses.
    ///
    /// Already-imported manifest entries are skipped before transfer. A
    /// corrupt dive is skipped and the session continues. Strict identity or
    /// protocol errors throw `ImportFailure.refused`; transport timeouts and
    /// disconnects throw the matching `ImportFailure`. Cancelling the task
    /// stops cleanly, keeps completed dives, discards any partial dive and
    /// returns a result with `wasCancelled == true`.
    ///
    /// Passing `autoClockSync` runs a **Clock sync** over this session right
    /// after the handshake and before the manifest: the closure supplies the
    /// local wall-clock seconds, read immediately before the write. A failed
    /// sync is a non-blocking warning; the import continues.
    public func run(
        transport: any BleTransport,
        configuration: BleSessionConfiguration = BleSessionConfiguration(),
        context: ImportRunContext = ImportRunContext(),
        onProgress: (@Sendable (ImportProgressEvent) async -> Void)? = nil,
        autoClockSync: (@Sendable () -> UInt32)? = nil
    ) async throws -> ImportResult {
        let collector = ImportStepCollector()
        let session = BleSession(
            transport: transport,
            configuration: configuration,
            observer: collector
        )
        var diagnostics = ImportDiagnosticsSession(
            startedAt: now(),
            appVersion: context.appVersion,
            osVersion: context.osVersion,
            deviceName: context.deviceName
        )
        var result = ImportResult()
        do {
            await onProgress?(.readingManifest)
            let device = try await session.fetchDeviceInfo()
            diagnostics.deviceSerial = device.serialString
            diagnostics.deviceModel = Int(device.model)
            diagnostics.firmware = device.firmwareString
            if let autoClockSync {
                try Task.checkCancellation()
                let seconds = autoClockSync()
                do {
                    try await session.writeClock(localSeconds: seconds)
                    result.clockSync = .synced(localSeconds: seconds)
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    let failure = ClockSyncFailure.map(error)
                    result.clockSync = .failed(failure)
                    result.warnings.append(
                        ImportWarning(
                            kind: .clockSyncFailed,
                            identity: nil,
                            logversion: nil,
                            firmwareVersion: nil,
                            message: failure.message
                        )
                    )
                }
            }
            let manifest = try await session.fetchManifest(
                stopFingerprint: configuration.stopFingerprint
            )
            let total = manifest.dives.count
            await onProgress?(.manifestLoaded(diveCount: total))
            for (offset, entry) in manifest.dives.enumerated() {
                let index = offset + 1
                if Task.isCancelled {
                    result.wasCancelled = true
                    break
                }
                let identity = SourceRecordIdentity(
                    computerSerial: DiveComputerSerial(device.serialString),
                    fingerprint: PNFFingerprint(rawValue: entry.fingerprint)
                )
                await onProgress?(
                    .diveStarted(index: index, total: total, identity: identity)
                )
                if try await store.sourceRecord(id: identity.deterministicUUID) != nil {
                    result.summary.skipped.append(
                        ImportSkippedDive(
                            identity: identity,
                            fingerprint: entry.fingerprint,
                            reason: "Already imported"
                        )
                    )
                    await onProgress?(
                        .diveFinished(
                            index: index,
                            total: total,
                            identity: identity,
                            outcome: .skipped(reason: "Already imported")
                        )
                    )
                    continue
                }

                let downloaded: BleDownloadedDive
                do {
                    downloaded = try await session.downloadDive(
                        entry,
                        baseAddress: device.logBaseAddress
                    )
                } catch let error as PNFCompressionError {
                    diagnostics.steps.append(
                        ImportDiagnosticsStep(
                            command: "dive-decode",
                            outcome: BleStepOutcome.error.rawValue,
                            requestBytes: 0,
                            responseBytes: 0,
                            errorCode: error.diagnosticsCode
                        )
                    )
                    result.summary.skipped.append(
                        ImportSkippedDive(
                            identity: identity,
                            fingerprint: entry.fingerprint,
                            reason: "Corrupt log"
                        )
                    )
                    await onProgress?(
                        .diveFinished(
                            index: index,
                            total: total,
                            identity: identity,
                            outcome: .skipped(reason: "Corrupt log")
                        )
                    )
                    continue
                } catch let error as PNFError {
                    diagnostics.steps.append(
                        ImportDiagnosticsStep(
                            command: "dive-decode",
                            outcome: BleStepOutcome.error.rawValue,
                            requestBytes: 0,
                            responseBytes: 0,
                            errorCode: error.diagnosticsCode
                        )
                    )
                    result.summary.skipped.append(
                        ImportSkippedDive(
                            identity: identity,
                            fingerprint: entry.fingerprint,
                            reason: "Corrupt log"
                        )
                    )
                    await onProgress?(
                        .diveFinished(
                            index: index,
                            total: total,
                            identity: identity,
                            outcome: .skipped(reason: "Corrupt log")
                        )
                    )
                    continue
                }

                if Task.isCancelled {
                    result.wasCancelled = true
                    break
                }

                let updated = try await importDownloaded(
                    downloaded,
                    device: device,
                    result: result,
                    diagnostics: diagnostics
                )
                result = updated.result
                diagnostics = updated.diagnostics
                await onProgress?(
                    .diveFinished(
                        index: index,
                        total: total,
                        identity: identity,
                        outcome: updated.outcome
                    )
                )
            }
            if !result.wasCancelled {
                try await session.endSession()
            }
            await transport.close()
            diagnostics = await ImportDiagnosticsRecorder.finalized(
                diagnostics,
                collector: collector,
                endedAt: now(),
                outcome: result.wasCancelled ? .cancelled : .completed,
                failureCode: nil
            )
            await diagnosticsLog?.append(diagnostics)
            return result
        } catch is CancellationError {
            await transport.close()
            result.wasCancelled = true
            diagnostics = await ImportDiagnosticsRecorder.finalized(
                diagnostics,
                collector: collector,
                endedAt: now(),
                outcome: .cancelled,
                failureCode: nil
            )
            await diagnosticsLog?.append(diagnostics)
            return result
        } catch {
            await transport.close()
            let failure = ImportFailureMapper.map(
                error,
                importedCount: result.summary.imported + result.summary.refreshed
            )
            diagnostics = await ImportDiagnosticsRecorder.finalized(
                diagnostics,
                collector: collector,
                endedAt: now(),
                outcome: .failed,
                failureCode: failure.errorCode
            )
            await diagnosticsLog?.append(diagnostics)
            throw failure
        }
    }

    /// Records a connect attempt that failed before the pipeline created its
    /// own diagnostics session, mapped to the matching failure error code.
    public func recordConnectFailure(
        kind: ImportDiagnosticsKind,
        context: ImportRunContext = ImportRunContext(),
        startedAt: Date,
        endedAt: Date,
        error: Error
    ) async {
        let failureCode: String
        switch kind {
        case .clockSync:
            failureCode = ClockSyncFailure.map(error).errorCode
        case .importSession:
            failureCode = ImportFailureMapper.map(error, importedCount: 0).errorCode
        }
        await appendPreStepSession(
            kind: kind,
            context: context,
            startedAt: startedAt,
            endedAt: endedAt,
            outcome: .failed,
            failureCode: failureCode
        )
    }

    /// Records a connect attempt cancelled before the pipeline created its own
    /// diagnostics session.
    public func recordCancelledConnect(
        kind: ImportDiagnosticsKind,
        context: ImportRunContext = ImportRunContext(),
        startedAt: Date,
        endedAt: Date
    ) async {
        await appendPreStepSession(
            kind: kind,
            context: context,
            startedAt: startedAt,
            endedAt: endedAt,
            outcome: .cancelled,
            failureCode: nil
        )
    }

    private func appendPreStepSession(
        kind: ImportDiagnosticsKind,
        context: ImportRunContext,
        startedAt: Date,
        endedAt: Date,
        outcome: ImportDiagnosticsOutcome,
        failureCode: String?
    ) async {
        guard let diagnosticsLog else { return }
        await diagnosticsLog.append(
            ImportDiagnosticsRecorder.preStepSession(
                kind: kind,
                startedAt: startedAt,
                endedAt: endedAt,
                context: context,
                outcome: outcome,
                failureCode: failureCode
            )
        )
    }

    /// Runs one manual **Clock sync** over a freshly connected transport:
    /// handshake (refusing any model but a supported Peregrine TX), clock
    /// write, end-session, close. The transport is closed on every exit path
    /// and the session is recorded in diagnostics as its own `clock sync`
    /// entry. Cancellation is rethrown as `CancellationError`; every other
    /// failure is a `ClockSyncFailure`.
    public func syncClock(
        transport: any BleTransport,
        configuration: BleSessionConfiguration = BleSessionConfiguration(),
        context: ImportRunContext = ImportRunContext(),
        localSeconds: @Sendable () -> UInt32 = { LocalWallClock.seconds() }
    ) async throws -> ClockSyncResult {
        let collector = ImportStepCollector()
        let session = BleSession(
            transport: transport,
            configuration: configuration,
            observer: collector
        )
        var diagnostics = ImportDiagnosticsSession(
            kind: .clockSync,
            startedAt: now(),
            appVersion: context.appVersion,
            osVersion: context.osVersion,
            deviceName: context.deviceName
        )
        do {
            let device = try await session.fetchDeviceInfo()
            diagnostics.deviceSerial = device.serialString
            diagnostics.deviceModel = Int(device.model)
            diagnostics.firmware = device.firmwareString
            let seconds = localSeconds()
            try await session.writeClock(localSeconds: seconds)
            try await session.endSession()
            await transport.close()
            diagnostics = await ImportDiagnosticsRecorder.finalized(
                diagnostics,
                collector: collector,
                endedAt: now(),
                outcome: .completed,
                failureCode: nil
            )
            await diagnosticsLog?.append(diagnostics)
            return ClockSyncResult(localSeconds: seconds)
        } catch {
            await transport.close()
            let cancelled = error is CancellationError
            let failure = cancelled ? nil : ClockSyncFailure.map(error)
            diagnostics = await ImportDiagnosticsRecorder.finalized(
                diagnostics,
                collector: collector,
                endedAt: now(),
                outcome: cancelled ? .cancelled : .failed,
                failureCode: failure?.errorCode
            )
            await diagnosticsLog?.append(diagnostics)
            if let failure {
                throw failure
            }
            throw error
        }
    }

    private func importDownloaded(
        _ downloaded: BleDownloadedDive,
        device: BleDeviceInfo,
        result initialResult: ImportResult,
        diagnostics initialDiagnostics: ImportDiagnosticsSession
    ) async throws -> (
        result: ImportResult,
        diagnostics: ImportDiagnosticsSession,
        outcome: ImportProgressDiveOutcome
    ) {
        var result = initialResult
        var diagnostics = initialDiagnostics
        let (bundle, warnings) = try ImportBundleMapper.makeBundle(
            parsed: downloaded.parsedDive,
            rawPNF: downloaded.pnfData,
            serialString: device.serialString,
            firmwareString: device.firmwareString,
            createdAt: now()
        )
        diagnostics.logversion = Int(downloaded.parsedDive.logVersion)
        result.warnings.append(contentsOf: warnings)
        let outcome = try await store.upsertImportedBundle(bundle)
        let progressOutcome: ImportProgressDiveOutcome
        switch outcome {
        case .inserted:
            result.summary.imported += 1
            progressOutcome = .imported
        case .refreshed:
            result.summary.refreshed += 1
            progressOutcome = .refreshed
        case .resolvedToAlias:
            result.summary.skipped.append(
                ImportSkippedDive(
                    identity: bundle.sourceRecord.identity,
                    fingerprint: bundle.sourceRecord.fingerprint.rawValue,
                    reason: "Resolved to derived dive"
                )
            )
            progressOutcome = .skipped(reason: "Resolved to derived dive")
        }
        diagnostics.steps.append(
            ImportDiagnosticsStep(
                command: "store-commit",
                outcome: BleStepOutcome.ok.rawValue,
                requestBytes: 0,
                responseBytes: 0,
                errorCode: nil
            )
        )
        return (result, diagnostics, progressOutcome)
    }

    private func disposition(for outcome: SourceRecordUpsertOutcome) -> ImportDiveDisposition {
        switch outcome {
        case .inserted:
            .imported
        case .refreshed:
            .refreshed
        case .resolvedToAlias(let diveIDs):
            .resolvedToAlias(diveIDs)
        }
    }
}
