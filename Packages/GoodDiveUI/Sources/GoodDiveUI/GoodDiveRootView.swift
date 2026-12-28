import SwiftUI
import GoodDiveDomain
import GoodDiveImport

/// Root view for the macOS, iOS and iPadOS app targets: the Variant A app
/// shell (SPEC §6.1–6.4; ADR-0010).
///
/// Owns the `@MainActor` `AppShellViewModel`, injects the `GoodDiveStore` and
/// export seams into the SwiftUI environment, and selects the platform chrome:
/// - macOS: full sidebar + window toolbar.
/// - iPad: full sidebar at wide widths, 72 pt icon rail below 800 pt
///   (iPad mini 744 pt portrait) with both orientations supported.
/// - iPhone: bottom tab bar for the four primary sections + Settings, with
///   pushed dive detail.
public struct GoodDiveRootView: View {
    @State private var model: AppShellViewModel
    @State private var editingService: DiveEditingService
    @State private var isBootstrapped = false
    private let platform: AppPlatform
    private let importSession: any ImportSessionDriver
    private let importDiagnosticsLog: ImportDiagnosticsLog
    private let syncStatusUpdates: AsyncStream<SyncStatus>?

    @MainActor
    public init(
        store: any GoodDiveStore = InMemoryGoodDiveStore(),
        platform: AppPlatform? = nil,
        syncStatus: SyncStatus = .localOnly,
        exportService: (any ExportArchiveService)? = nil,
        restoreService: (any ArchiveRestoreService)? = nil,
        initialSection: AppSection = .diveLog,
        syncStatusUpdates: AsyncStream<SyncStatus>? = nil,
        importCentral: any BleCentral = UnavailableBleCentral(),
        importContext: ImportRunContext = ImportRunContext()
    ) {
        self.platform = platform ?? AppPlatform.current
        let diagnosticsLog = ImportDiagnosticsLog()
        self.importDiagnosticsLog = diagnosticsLog
        self.syncStatusUpdates = syncStatusUpdates
        self.importSession = ImportSessionDefaults.makeSessionDriver(
            store: store,
            central: importCentral,
            diagnosticsLog: diagnosticsLog,
            context: importContext
        )
        let resolvedExportService = exportService ?? StoreExportArchiveService(store: store)
        let resolvedRestoreService = restoreService ?? StoreArchiveRestoreService(store: store)
        let resolvedEditingService = DiveEditingService(store: store)
        _model = State(
            initialValue: AppShellViewModel(
                store: store,
                initialSection: initialSection,
                syncStatus: syncStatus,
                exportService: resolvedExportService,
                restoreService: resolvedRestoreService,
                editingService: resolvedEditingService
            )
        )
        _editingService = State(initialValue: resolvedEditingService)
    }

    public var body: some View {
        Group {
            if isBootstrapped {
                if case .failed(let message) = model.state {
                    LoadErrorView(message: message)
                } else {
                    AppShellView(model: model, platform: platform)
                }
            } else {
                LoadingView()
            }
        }
        .environment(model)
        .environment(\.goodDiveStore, model.store)
        .environment(\.exportArchiveService, model.exportService)
        .environment(\.diveEditingService, editingService)
        .environment(\.importSessionDriver, importSession)
        .environment(\.importDiagnosticsLog, importDiagnosticsLog)
        .task {
            await model.bootstrap()
            isBootstrapped = true
            if let syncStatusUpdates {
                for await status in syncStatusUpdates {
                    model.updateSyncStatus(status)
                }
            }
        }
    }
}
