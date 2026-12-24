import SwiftUI
import GoodDiveDomain

/// Dive log screen (SPEC §2.4, §6.2; feature ticket #40).
///
/// Reads the environment store and shell view model; opening a row pushes
/// `.diveDetail(id:)` through `shell.openDive(id:)`.
public struct DiveLogScreen: View {
    @Environment(AppShellViewModel.self) private var shell
    @Environment(\.goodDiveStore) private var store
    @Environment(\.diveEditingService) private var editingService

    public init() {}

    public var body: some View {
        DiveLogContentView(
            store: store,
            editingService: editingService,
            displayUnitSystem: shell.settings.displayUnitSystem,
            refreshToken: shell.path.count,
            onOpenDive: { id in
                shell.openDive(id: id)
            }
        )
    }
}
