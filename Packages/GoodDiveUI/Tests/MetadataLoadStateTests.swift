import Foundation
import Testing
import GoodDiveDomain
@testable import GoodDiveUI

@Suite("Metadata management load state")
@MainActor
struct MetadataLoadStateTests {
    @Test("Initial state is loading with no metadata exposed")
    func initialState() {
        let model = MetadataManagementViewModel(store: InMemoryGoodDiveStore())

        #expect(model.state.isInitialLoading)
        #expect(model.state.content == nil)
        #expect(model.sites.isEmpty)
        #expect(model.teammates.isEmpty)
        #expect(model.labels.isEmpty)
    }

    @Test("Loaded state carries sites, teammates and labels")
    func loadedState() async throws {
        let store = InMemoryGoodDiveStore()
        try await store.saveDiveSite(DiveSite(createdAt: diveUITestReference, name: "Blue Hole"))
        try await store.saveTeammate(Teammate(createdAt: diveUITestReference, name: "Alex"))
        try await store.saveLabel(Label(createdAt: diveUITestReference, name: "Training"))
        let model = MetadataManagementViewModel(store: store)
        await model.load()

        let content = try #require(model.state.content)
        #expect(content.sites.map(\.name) == ["Blue Hole"])
        #expect(content.teammates.map(\.name) == ["Alex"])
        #expect(content.labels.map(\.name) == ["Training"])
    }

    @Test("A failed initial load exposes an error instead of empty metadata lists")
    func failedInitialLoad() async {
        let inner = InMemoryGoodDiveStore()
        let store = FailingGasSupplyStore(inner: inner, failing: .readAll)
        let model = MetadataManagementViewModel(store: store)
        await model.load()

        #expect(model.state.content == nil)
        #expect(model.state.errorMessage == "Could not load metadata: Storage unavailable")
    }

    @Test("Reload after loaded keeps the previous metadata visible and never re-enters initial loading")
    func reloadKeepsLoadedContent() async throws {
        let inner = InMemoryGoodDiveStore()
        let failureSwitch = StoreReadFailureSwitch()
        try await inner.saveDiveSite(DiveSite(createdAt: diveUITestReference, name: "Kept site"))
        let store = FailingGasSupplyStore(
            inner: inner,
            failing: .save,
            readFailureSwitch: failureSwitch
        )
        let model = MetadataManagementViewModel(store: store)
        await model.load()
        #expect(model.state.content?.sites.map(\.name) == ["Kept site"])

        await failureSwitch.setFailing(true)
        await model.load()

        #expect(!model.state.isInitialLoading)
        #expect(model.state.content?.sites.map(\.name) == ["Kept site"])
        #expect(model.errorMessage == "Could not load metadata: Storage unavailable")
    }
}

#if os(macOS)
@Suite("Metadata management pre-load render")
@MainActor
struct MetadataPreLoadRenderTests {
    @Test("Pre-load metadata management renders loading without lists or add actions")
    func preLoadHidesListsAndActions() {
        let store = InMemoryGoodDiveStore()
        let view = MetadataManagementSection(store: store)
        let text = renderedPDFText(view, size: CGSize(width: 600, height: 500))

        #expect(text.contains(LoadingView.accessibilityLabel))
        #expect(!text.contains("Dive sites"))
        #expect(!text.contains("Add site"))
        #expect(!text.contains("Teammates"))
        #expect(!text.contains("Labels"))
    }
}
#endif
