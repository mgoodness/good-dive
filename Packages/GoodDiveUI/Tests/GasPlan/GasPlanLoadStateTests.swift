import Foundation
import Testing
import GoodDiveDomain
@testable import GoodDiveUI

@Suite("Gas plan load state")
@MainActor
struct GasPlanLoadStateTests {
    @Test("Initial state is loading with no presentation exposed")
    func initialState() {
        let model = GasPlanViewModel()

        #expect(model.state.isInitialLoading)
        #expect(model.state.content == nil)
    }

    @Test("Recent dives load completes the loaded state and updates with planning SCR changes")
    func loadedStateAfterRecentDivesLoad() async throws {
        let store = InMemoryGoodDiveStore()
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let imported = try diveUITestBundle(
            fingerprint: 0x9301,
            start: start,
            samples: [
                diveUITestSample(0, depthMetres: 10, pressure: 200),
                diveUITestSample(600, depthMetres: 10, pressure: 150),
            ]
        )
        _ = try await store.upsertImportedBundle(imported.bundle)
        let service = DiveEditingService(store: store)
        let model = GasPlanViewModel()
        model.pin(unitSystem: .metric, planningSCR: nil)

        await model.loadRecentDives(store: store, editingService: service)

        let content = try #require(model.state.content)
        #expect(content == model.presentation)
        #expect(content.title.contains("D12"))
        #expect(model.recentDiveRows.map(\.diveID) == [imported.diveID])
        #expect(!model.state.isInitialLoading)

        model.setUseLogDerivedSCR(true)
        #expect(model.state.content == model.presentation)
        #expect(model.state.content?.meta.contains("SCR 30 L/min") == true)
    }

    @Test("A failed recent-dive load exposes an explicit error state")
    func failedRecentDivesLoad() async {
        let inner = InMemoryGoodDiveStore()
        let store = FailingGasSupplyStore(inner: inner, failing: .readAll)
        let model = GasPlanViewModel()
        model.pin(unitSystem: .metric, planningSCR: nil)

        await model.loadRecentDives(
            store: store,
            editingService: DiveEditingService(store: store)
        )

        #expect(model.state.content == nil)
        #expect(model.state.errorMessage == "Could not load recent dives: Storage unavailable")
    }

    @Test("Reload after loaded keeps the previous plan visible and never re-enters initial loading")
    func reloadKeepsLoadedContent() async throws {
        let inner = InMemoryGoodDiveStore()
        let failureSwitch = StoreReadFailureSwitch()
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let imported = try diveUITestBundle(
            fingerprint: 0x9302,
            start: start,
            samples: [
                diveUITestSample(0, depthMetres: 10, pressure: 200),
                diveUITestSample(600, depthMetres: 10, pressure: 150),
            ]
        )
        _ = try await inner.upsertImportedBundle(imported.bundle)
        let store = FailingGasSupplyStore(
            inner: inner,
            failing: .save,
            readFailureSwitch: failureSwitch
        )
        let service = DiveEditingService(store: store)
        let model = GasPlanViewModel()
        model.pin(unitSystem: .metric, planningSCR: nil)
        await model.loadRecentDives(store: store, editingService: service)
        let loaded = try #require(model.state.content)

        await failureSwitch.setFailing(true)
        await model.loadRecentDives(store: store, editingService: service)

        #expect(!model.state.isInitialLoading)
        #expect(model.state.content == loaded)
        #expect(model.reloadErrorMessage == "Could not load recent dives: Storage unavailable")
    }
}

#if os(macOS)
    @Suite("Gas plan pre-load render")
    @MainActor
    struct GasPlanPreLoadRenderTests {
        @Test("Recent-dive SCR section shows loading, not the empty recent-dives message, while loading")
        func preLoadDoesNotShowNoDivesMessage() async {
            let store = InMemoryGoodDiveStore()
            let shell = AppShellViewModel(store: store)
            await shell.load()
            let view = GasPlanScreen()
                .environment(shell)
                .environment(\.goodDiveStore, store)
            let text = renderedPDFText(view, size: CGSize(width: 1000, height: 1200))

            #expect(text.contains(LoadingView.accessibilityLabel))
            #expect(!text.contains("No dives with a valid SCR in this unit system yet."))
            #expect(!text.contains("Derive from recent dives"))
            #expect(!text.contains("Print notecards"))
            #expect(!text.contains("Gas plan ·"))
        }

        @Test("Loading shell settings shows loading instead of fabricated default settings")
        func shellLoadingShowsLoading() {
            let store = InMemoryGoodDiveStore()
            let shell = AppShellViewModel(store: store)
            let view = GasPlanScreen()
                .environment(shell)
                .environment(\.goodDiveStore, store)
            let text = renderedPDFText(view, size: CGSize(width: 1000, height: 1200))

            #expect(text.contains(LoadingView.accessibilityLabel))
            #expect(!text.contains("Gas plan"))
            #expect(!text.contains("D12"))
            #expect(!text.contains("Print notecards"))
        }

        @Test("Failed shell settings load shows explicit error instead of the gas plan")
        func shellFailureShowsError() async {
            let inner = InMemoryGoodDiveStore()
            let store = FailingGasSupplyStore(inner: inner, failing: .readAll)
            let shell = AppShellViewModel(store: store)
            await shell.load()
            let view = GasPlanScreen()
                .environment(shell)
                .environment(\.goodDiveStore, store)
            let text = renderedPDFText(view, size: CGSize(width: 1000, height: 1200))

            #expect(text.contains("Could not load settings: Storage unavailable"))
            #expect(!text.contains("Gas plan"))
            #expect(!text.contains("Print notecards"))
        }
    }
#endif
