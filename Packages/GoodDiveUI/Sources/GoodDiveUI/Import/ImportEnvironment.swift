import SwiftUI
import GoodDiveDomain
import GoodDiveImport

private struct ImportSessionDriverEnvironmentKey: EnvironmentKey {
    static let defaultValue: any ImportSessionDriver = ImportSessionDefaults.makeSessionDriver(
        store: InMemoryGoodDiveStore(),
        transportProvider: UnavailableBleTransportProvider(),
        diagnosticsLog: ImportDiagnosticsLog()
    )
}

private struct ImportDiagnosticsLogEnvironmentKey: EnvironmentKey {
    static let defaultValue: ImportDiagnosticsLog = ImportDiagnosticsLog()
}

public extension EnvironmentValues {
    /// Injectable foreground import session seam (#43).
    var importSessionDriver: any ImportSessionDriver {
        get { self[ImportSessionDriverEnvironmentKey.self] }
        set { self[ImportSessionDriverEnvironmentKey.self] = newValue }
    }

    /// Local-only import diagnostics log shared across Import screen visits
    /// for the lifetime of the app shell.
    var importDiagnosticsLog: ImportDiagnosticsLog {
        get { self[ImportDiagnosticsLogEnvironmentKey.self] }
        set { self[ImportDiagnosticsLogEnvironmentKey.self] = newValue }
    }
}

public enum ImportSessionDefaults {
    /// Builds the production session driver over `ImportPipeline` and an
    /// app-layer BLE transport provider.
    public static func makeSessionDriver(
        store: any GoodDiveStore,
        transportProvider: any BleTransportProvider,
        diagnosticsLog: ImportDiagnosticsLog,
        now: @escaping ImportPipeline.Clock = { Date() }
    ) -> any ImportSessionDriver {
        let pipeline = ImportPipeline(
            store: store,
            diagnosticsLog: diagnosticsLog,
            now: now
        )
        return PipelineImportSession(
            pipeline: pipeline,
            transportProvider: transportProvider,
            configuration: BleSessionConfiguration(
                endSessionStrategy: EndSessionStrategy.debugOverride() ?? .immediate
            ),
            now: now
        )
    }
}
