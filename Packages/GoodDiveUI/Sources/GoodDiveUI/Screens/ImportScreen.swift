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
    @Environment(\.scenePhase) private var scenePhase
    @State private var model: ImportViewModel?

    public init() {}

    public var body: some View {
        Group {
            if let model {
                ImportView(model: model)
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task {
            await setUp()
        }
        .onChange(of: scenePhase) { _, newPhase in
            guard newPhase == .active, let model else { return }
            Task { await model.refreshEnvironment() }
        }
    }

    @MainActor
    private func setUp() async {
        if model == nil {
            model = ImportViewModel(session: session, diagnosticsLog: diagnosticsLog)
        }
        await model?.load()
    }
}
