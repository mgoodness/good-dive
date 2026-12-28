import Foundation
import GoodDiveDomain
import GoodDiveImport

/// Default production `ImportSessionDriver`: emits the connect phase, asks the
/// app-layer `BleTransportProvider` for a connected transport (bounded ~20 s
/// scan/connect), then runs a fresh manifest-driven `ImportPipeline` pass.
public struct PipelineImportSession: ImportSessionDriver {
    public let pipeline: ImportPipeline
    public let transportProvider: any BleTransportProvider
    public let configuration: BleSessionConfiguration
    public let context: ImportRunContext
    private let localSeconds: @Sendable () -> UInt32
    private let syncClockOnImport: @Sendable () async -> Bool
    private let now: @Sendable () -> Date

    public init(
        pipeline: ImportPipeline,
        transportProvider: any BleTransportProvider,
        configuration: BleSessionConfiguration = BleSessionConfiguration(),
        context: ImportRunContext = ImportRunContext(),
        localSeconds: @escaping @Sendable () -> UInt32 = { LocalWallClock.seconds() },
        syncClockOnImport: @escaping @Sendable () async -> Bool = { false },
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.localSeconds = localSeconds
        self.syncClockOnImport = syncClockOnImport
        self.now = now
        self.pipeline = pipeline
        self.transportProvider = transportProvider
        self.configuration = configuration
        self.context = context
    }

    public func environmentState() async throws -> ImportEnvironmentState {
        await transportProvider.environmentState()
    }

    public func openBluetoothSettings() async {
        await transportProvider.openBluetoothSettings()
    }

    public func syncClock() async throws -> ClockSyncResult {
        try Task.checkCancellation()
        let startedAt = now()
        let transport: any BleTransport
        do {
            transport = try await transportProvider.connect()
        } catch {
            if Task.isCancelled || error is CancellationError {
                await pipeline.recordCancelledConnect(
                    kind: .clockSync,
                    context: context,
                    startedAt: startedAt,
                    endedAt: now()
                )
                throw CancellationError()
            }
            let failure = ClockSyncFailure.map(error)
            await pipeline.recordConnectFailure(
                kind: .clockSync,
                context: context,
                startedAt: startedAt,
                endedAt: now(),
                error: failure
            )
            throw failure
        }
        return try await pipeline.syncClock(
            transport: transport,
            configuration: configuration,
            context: context,
            localSeconds: localSeconds
        )
    }

    public func runImport(
        onProgress: @escaping @Sendable (ImportProgressEvent) async -> Void
    ) async throws -> ImportResult {
        if Task.isCancelled {
            return ImportResult(wasCancelled: true)
        }
        await onProgress(.connecting)
        let startedAt = now()
        let transport: any BleTransport
        do {
            transport = try await transportProvider.connect()
        } catch {
            if Task.isCancelled || error is CancellationError {
                await pipeline.recordCancelledConnect(
                    kind: .importSession,
                    context: context,
                    startedAt: startedAt,
                    endedAt: now()
                )
                return ImportResult(wasCancelled: true)
            }
            await pipeline.recordConnectFailure(
                kind: .importSession,
                context: context,
                startedAt: startedAt,
                endedAt: now(),
                error: error
            )
            throw error
        }
        if Task.isCancelled {
            await transport.close()
            return ImportResult(wasCancelled: true)
        }
        let autoClockSync: (@Sendable () -> UInt32)? = await syncClockOnImport() ? localSeconds : nil
        return try await pipeline.run(
            transport: transport,
            configuration: configuration,
            context: context,
            onProgress: onProgress,
            autoClockSync: autoClockSync
        )
    }
}

/// Offline-safe fallback provider used by previews and tests when no
/// CoreBluetooth app-layer adapter is injected.
public struct UnavailableBleTransportProvider: BleTransportProvider {
    public init() {}

    public func environmentState() async -> ImportEnvironmentState {
        .ready
    }

    public func connect() async throws -> any BleTransport {
        throw ImportFailure.connectionTimeout
    }

    public func openBluetoothSettings() async {}
}
