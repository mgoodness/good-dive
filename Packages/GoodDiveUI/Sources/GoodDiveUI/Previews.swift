import SwiftUI
import GoodDiveDomain

/// Offline-safe fixtures for SwiftUI previews and snapshot experiments.
///
/// Previews always use the in-memory reference store (never SwiftData/CloudKit
/// or network) so every screen renders with no cell service or iCloud account
/// (SPEC §6.4).
public enum PreviewFixtures {
    public static func store() -> InMemoryGoodDiveStore {
        InMemoryGoodDiveStore()
    }
}

#Preview("Shell · macOS") {
    GoodDiveRootView(store: PreviewFixtures.store(), platform: .macOS)
}

#Preview("Shell · iPad") {
    GoodDiveRootView(store: PreviewFixtures.store(), platform: .iPad)
}

#Preview("Shell · iPhone") {
    GoodDiveRootView(store: PreviewFixtures.store(), platform: .iPhone)
}

#Preview("Settings") {
    let store = PreviewFixtures.store()
    let model = AppShellViewModel(store: store, syncStatus: .synced(lastSynced: Date()))
    SettingsScreen()
        .environment(model)
        .environment(\.goodDiveStore, store)
}
