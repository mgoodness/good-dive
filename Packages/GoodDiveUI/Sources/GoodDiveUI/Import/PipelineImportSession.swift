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

    public init(
        pipeline: ImportPipeline,
        transportProvider: any BleTransportProvider,
        configuration: BleSessionConfiguration = BleSessionConfiguration(),
        context: ImportRunContext = ImportRunContext()
    ) {
        self.pipeline = pipeline
        self.transportProvider = transportProvider
        self.configuration = configuration
        self.context = context
    }

    public func environmentState() async -> ImportEnvironmentState {
        await transportProvider.environmentState()
    }

    public func openBluetoothSettings() async {
        await transportProvider.openBluetoothSettings()
    }

    public func runImport(
        onProgress: @escaping @Sendable (ImportProgressEvent) async -> Void
    ) async throws -> ImportResult {
        await onProgress(.connecting)
        let transport = try await transportProvider.connect()
        return try await pipeline.run(
            transport: transport,
            configuration: configuration,
            context: context,
            onProgress: onProgress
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
