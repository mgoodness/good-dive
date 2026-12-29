import Foundation
import Testing
import GoodDiveDomain
@testable import GoodDiveUI

@Suite("App shell settings load state")
@MainActor
struct AppShellLoadStateTests {
    @Test("Initial state is loading before settings have loaded")
    func initialState() {
        let shell = AppShellViewModel(store: InMemoryGoodDiveStore())

        #expect(shell.state.isInitialLoading)
        #expect(shell.state.content == nil)
    }

    @Test("Loaded state carries the persisted settings")
    func loadedState() async throws {
        let store = InMemoryGoodDiveStore()
        let persisted = AppSettings(
            displayUnitSystem: .imperial,
            teamSize: 4
        )
        try await store.saveSettings(persisted)
        let shell = AppShellViewModel(store: store)
        await shell.load()

        let content = try #require(shell.state.content)
        #expect(content == persisted)
        #expect(shell.settings == persisted)
    }

    @Test("A failed initial settings load exposes an error instead of default values")
    func failedInitialLoad() async {
        let inner = InMemoryGoodDiveStore()
        let store = FailingGasSupplyStore(inner: inner, failing: .readAll)
        let shell = AppShellViewModel(store: store)
        await shell.load()

        #expect(shell.state.content == nil)
        #expect(shell.state.errorMessage == "Could not load settings: Storage unavailable")
    }

    @Test("Reload after loaded keeps the previous settings visible and never re-enters initial loading")
    func reloadKeepsLoadedSettings() async throws {
        let inner = InMemoryGoodDiveStore()
        let failureSwitch = StoreReadFailureSwitch()
        let persisted = AppSettings(displayUnitSystem: .imperial, teamSize: 3)
        try await inner.saveSettings(persisted)
        let store = FailingGasSupplyStore(
            inner: inner,
            failing: .save,
            readFailureSwitch: failureSwitch
        )
        let shell = AppShellViewModel(store: store)
        await shell.load()
        #expect(shell.state.content == persisted)

        await failureSwitch.setFailing(true)
        await shell.load()

        #expect(!shell.state.isInitialLoading)
        #expect(shell.state.content == persisted)
        #expect(shell.reloadErrorMessage == "Could not load settings: Storage unavailable")
    }
}

#if os(macOS)
@Suite("Settings pre-load render")
@MainActor
struct SettingsPreLoadRenderTests {
    @Test("Pre-load settings renders the shared loading view without default settings fields")
    func preLoadHidesShellDefaults() {
        let store = InMemoryGoodDiveStore()
        let shell = AppShellViewModel(store: store)
        let view = SettingsScreen()
            .environment(shell)
            .environment(\.goodDiveStore, store)
        let text = renderedPDFText(
            view,
            size: CGSize(width: 900, height: 1400),
            showing: LoadingView.accessibilityLabel
        )

        #expect(text.contains(LoadingView.accessibilityLabel))
        #expect(!text.contains("Display units"))
        #expect(!text.contains("Body mass"))
        #expect(!text.contains("Team size"))
        #expect(!text.contains("Default cylinder"))
        #expect(!text.contains("Sync clock on import"))
        #expect(!text.contains("iCloud sync"))
        #expect(!text.contains("Dive sites"))
    }
}
#endif
