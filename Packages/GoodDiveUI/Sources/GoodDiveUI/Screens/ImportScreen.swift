import SwiftUI
import GoodDiveDomain
import GoodDiveImport

/// Import screen (SPEC §4.3, §6.2; feature ticket #43).
///
/// BLE-only foreground import flow over the environment `importSessionDriver`
/// seam: bounded scan/connect with guidance, per-dive progress and failure
/// reporting, ephemeral last summary, Retry/cancel semantics, permission/
/// environment preconditions with recovery, and local diagnostics export.
public struct ImportScreen: View {
    @Environment(\.importSessionDriver) private var session
    @Environment(\.importDiagnosticsLog) private var diagnosticsLog

    public init() {}

    public var body: some View {
        ImportScreenContent(session: session, diagnosticsLog: diagnosticsLog)
    }
}

private struct ImportScreenContent: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var model: ImportViewModel

    init(session: any ImportSessionDriver, diagnosticsLog: ImportDiagnosticsLog) {
        _model = State(
            initialValue: ImportViewModel(session: session, diagnosticsLog: diagnosticsLog)
        )
    }

    var body: some View {
        LoadStateView(state: model.state) { presentation in
            ImportView(model: model, presentation: presentation)
        }
        .task {
            await model.load()
        }
        .onChange(of: scenePhase) { _, newPhase in
            guard newPhase == .active else { return }
            Task { await model.refreshEnvironment() }
        }
    }
}
