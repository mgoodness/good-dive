import Foundation
import Testing
import GoodDiveDomain
@testable import GoodDiveUI

@Suite("Dive log load state")
@MainActor
struct DiveLogLoadStateTests {
    @Test("Initial state is loading with no rows or metadata exposed")
    func initialState() {
        let store = InMemoryGoodDiveStore()
        let model = DiveLogViewModel(
            store: store,
            editingService: DiveEditingService(store: store),
            calendar: diveUITestCalendar(),
            timeZone: diveUITestUTC(),
            locale: diveUITestLocale()
        )

        #expect(model.state.isInitialLoading)
        #expect(model.state.content == nil)
    }

    @Test("Loaded state carries rows and filter metadata")
    func loadedState() async throws {
        let store = InMemoryGoodDiveStore()
        let site = DiveSite(createdAt: diveUITestReference, name: "Blue Hole")
        let teammate = Teammate(createdAt: diveUITestReference, name: "Alex")
        let label = Label(createdAt: diveUITestReference, name: "Training")
        try await store.saveDiveSite(site)
        try await store.saveTeammate(teammate)
        try await store.saveLabel(label)
        let dive = diveUITestDive(
            name: "Loaded row",
            startTime: diveUITestDate(2026, 1, 15, 9, 0)
        )
        try await store.saveDive(dive)

        let model = DiveLogViewModel(
            store: store,
            editingService: DiveEditingService(store: store),
            calendar: diveUITestCalendar(),
            timeZone: diveUITestUTC(),
            locale: diveUITestLocale()
        )
        await model.reload()

        let content = try #require(model.state.content)
        #expect(content.rows.map(\.diveID) == [dive.id])
        #expect(content.rows.first?.displayName == "Loaded row")
        #expect(content.labels.map(\.name) == ["Training"])
        #expect(content.sites.map(\.name) == ["Blue Hole"])
        #expect(content.teammates.map(\.name) == ["Alex"])
    }

    @Test("A failed initial load exposes an error instead of an empty log")
    func failedInitialLoad() async {
        let inner = InMemoryGoodDiveStore()
        let store = FailingGasSupplyStore(inner: inner, failing: .readAll)
        let model = DiveLogViewModel(
            store: store,
            editingService: DiveEditingService(store: store),
            calendar: diveUITestCalendar(),
            timeZone: diveUITestUTC(),
            locale: diveUITestLocale()
        )
        await model.reload()

        #expect(model.state.content == nil)
        #expect(model.state.errorMessage == "Could not load dive log: Storage unavailable")
    }

    @Test("Reload after loaded keeps the previous rows visible and never re-enters initial loading")
    func reloadKeepsLoadedContent() async throws {
        let inner = InMemoryGoodDiveStore()
        let failureSwitch = StoreReadFailureSwitch()
        let dive = diveUITestDive(
            name: "Kept log row",
            startTime: diveUITestDate(2026, 1, 15, 9, 0)
        )
        try await inner.saveDive(dive)
        let store = FailingGasSupplyStore(
            inner: inner,
            failing: .save,
            readFailureSwitch: failureSwitch
        )
        let model = DiveLogViewModel(
            store: store,
            editingService: DiveEditingService(store: store),
            calendar: diveUITestCalendar(),
            timeZone: diveUITestUTC(),
            locale: diveUITestLocale()
        )
        await model.reload()
        #expect(model.state.content?.rows.map(\.diveID) == [dive.id])

        await failureSwitch.setFailing(true)
        await model.reload()

        #expect(!model.state.isInitialLoading)
        #expect(model.state.content?.rows.map(\.diveID) == [dive.id])
        #expect(model.reloadErrorMessage == "Could not load dive log: Storage unavailable")
    }
}

#if os(macOS)
@Suite("Dive log pre-load render")
@MainActor
struct DiveLogPreLoadRenderTests {
    @Test("Pre-load dive log renders the shared loading view without header, filters or New dive")
    func preLoadHidesHeaderFiltersAndActions() {
        let store = InMemoryGoodDiveStore()
        let model = DiveLogViewModel(
            store: store,
            editingService: DiveEditingService(store: store),
            calendar: diveUITestCalendar(),
            timeZone: diveUITestUTC(),
            locale: diveUITestLocale()
        )
        let view = DiveLogContentView(
            model: model,
            displayUnitSystem: .metric,
            onOpenDive: { _ in }
        )
        let text = renderedPDFText(view, size: CGSize(width: 900, height: 700))

        #expect(text.contains(LoadingView.accessibilityLabel))
        #expect(!text.contains("0 dives"))
        #expect(!text.contains("New dive"))
        #expect(!text.contains("All sites"))
        #expect(!text.contains("Date filter"))
    }

    @Test("Failed shell settings load shows the explicit error instead of dive log data")
    func failedShellSettingsLoadShowsError() async {
        let inner = InMemoryGoodDiveStore()
        let store = FailingGasSupplyStore(inner: inner, failing: .readAll)
        let shell = AppShellViewModel(store: store)
        await shell.load()
        let view = DiveLogScreen()
            .environment(shell)
            .environment(\.goodDiveStore, store)
        let text = renderedPDFText(view, size: CGSize(width: 900, height: 700))

        #expect(text.contains("Could not load settings: Storage unavailable"))
        #expect(!text.contains("Dive log"))
        #expect(!text.contains("New dive"))
        #expect(!text.contains("0 dives"))
    }
}
#endif
