import SwiftUI
import GoodDiveDomain

/// Dive detail screen pushed from the dive log (SPEC §6.2; feature ticket #40).
///
/// The shell owns the route (`AppRoute.diveDetail(id:)`); the "‹ Dive log"
/// back control is present on every platform and clears the pushed route.
public struct DiveDetailScreen: View {
    @Environment(AppShellViewModel.self) private var shell
    @Environment(\.goodDiveStore) private var store
    @Environment(\.diveEditingService) private var editingService
    public let diveID: UUID

    public init(diveID: UUID) {
        self.diveID = diveID
    }

    public var body: some View {
        LoadStateView(state: shell.state) { settings in
            DiveDetailContentView(
                store: store,
                editingService: editingService,
                diveID: diveID,
                displayUnitSystem: settings.displayUnitSystem,
                defaultCylinder: settings.defaultCylinder,
                hasExplicitDefaultCylinder: settings.hasExplicitDefaultCylinder,
                onBack: { shell.returnToDiveLog() },
                onOpenDive: { id in shell.openDive(id: id) },
                onDeleted: { ids in
                    shell.diveLogModel.removeRows(for: ids)
                    shell.returnToDiveLog()
                }
            )
        }
    }

    /// Back control title shown on every platform (SPEC §6.2).
    public static let backTitle = "Dive log"
}
