import SwiftUI
import GoodDiveDomain
import GoodDiveImport

private struct ImportSessionDriverEnvironmentKey: EnvironmentKey {
    static let defaultValue: any ImportSessionDriver = ImportSessionDefaults.makeSessionDriver(
        store: InMemoryGoodDiveStore(),
        central: UnavailableBleCentral(),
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
    /// app-layer BLE central. Imports run a **Clock sync** first
    /// when `AppSettings.syncComputerClockOnImport` is on.
    public static func makeSessionDriver(
        store: any GoodDiveStore,
        central: any BleCentral,
        diagnosticsLog: ImportDiagnosticsLog,
        context: ImportRunContext = ImportRunContext(),
        preferences: PeripheralPreferences = PeripheralPreferences(),
        localSeconds: @escaping @Sendable () -> UInt32 = { LocalWallClock.seconds() },
        now: @escaping ImportPipeline.Clock = { Date() }
    ) -> any ImportSessionDriver {
        let pipeline = ImportPipeline(
            store: store,
            diagnosticsLog: diagnosticsLog,
            now: now
        )
        return PipelineImportSession(
            pipeline: pipeline,
            central: central,
            preferences: preferences,
            configuration: BleSessionConfiguration(
                endSessionStrategy: EndSessionStrategy.debugOverride() ?? .immediate
            ),
            context: context,
            // Picker rows and the preferred-computer label show the registry name.
            resolveComputerName: { serial in
                do {
                    return try await store.diveComputer(serial: serial)?.name
                } catch {
                    return nil
                }
            },
            localSeconds: localSeconds,
            // Read when each import starts, so a Settings change applies to the next one.
            syncClockOnImport: { try await store.settings()?.syncComputerClockOnImport ?? false },
            now: now
        )
    }
}
