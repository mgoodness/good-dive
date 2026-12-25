import Foundation
import Testing
import GoodDiveDomain
@testable import GoodDiveUI

@Suite("Equipment and weights load state")
@MainActor
struct EquipmentWeightsLoadStateTests {
    private func makeConfiguration() -> EquipmentConfiguration {
        EquipmentConfiguration(
            createdAt: Date(timeIntervalSince1970: 0),
            name: "D12 · Drysuit",
            cylinderSet: CylinderSet(
                cylinder: CylinderPresetCatalog.cylinder(for: .twelveLitre),
                count: .doubles,
                valveConfiguration: ValveConfiguration(connection: .din)
            )
        )
    }

    @Test("Initial state is loading with no configurations or recommendation exposed")
    func initialState() {
        let model = EquipmentWeightsViewModel(store: InMemoryGoodDiveStore())

        #expect(model.state.isInitialLoading)
        #expect(model.state.content == nil)
        #expect(model.configurations.isEmpty)
        #expect(model.recommendation == nil)
    }

    @Test("Loaded state carries the loaded configurations and recommendation")
    func loadedState() async throws {
        let store = InMemoryGoodDiveStore()
        try await store.saveSettings(AppSettings(displayUnitSystem: .metric))
        let configuration = makeConfiguration()
        try await store.saveEquipmentConfiguration(configuration)
        let checkDate = Date(timeIntervalSince1970: 100)
        let check = WeightCheck(
            createdAt: checkDate,
            dateTime: checkDate,
            equipmentConfigurationID: configuration.id,
            waterType: .fresh,
            totalWeight: Mass(grams: 14_000),
            distribution: WeightDistribution(
                ditchable: Mass(grams: 14_000),
                backplate: Mass(grams: 0),
                trimPockets: Mass(grams: 0),
                ankleOther: Mass(grams: 0)
            ),
            tankGasState: .reserve,
            outcome: .neutral(stopDepth: nil, reserveGas: nil)
        )
        try await store.saveWeightCheck(check)

        let model = EquipmentWeightsViewModel(store: store)
        await model.load()

        let content = try #require(model.state.content)
        #expect(content.configurations.map(\.id) == [configuration.id])
        #expect(content.selectedConfigurationID == configuration.id)
        #expect(content.recommendation?.headline == "14.0 kg")
        #expect(content.recommendation?.basisText == "based on 1 check")
    }

    @Test("A failed initial load exposes an error instead of empty placeholders")
    func failedInitialLoad() async {
        let inner = InMemoryGoodDiveStore()
        let store = FailingGasSupplyStore(inner: inner, failing: .readAll)
        let model = EquipmentWeightsViewModel(store: store)
        await model.load()

        #expect(model.state.content == nil)
        #expect(
            model.state.errorMessage
                == "Could not load equipment and weights: Storage unavailable"
        )
        #expect(model.recommendation == nil)
    }

    @Test("Reload after loaded keeps the previous content visible and never re-enters initial loading")
    func reloadKeepsLoadedContent() async throws {
        let inner = InMemoryGoodDiveStore()
        let failureSwitch = StoreReadFailureSwitch()
        let configuration = makeConfiguration()
        try await inner.saveEquipmentConfiguration(configuration)
        let store = FailingGasSupplyStore(
            inner: inner,
            failing: .save,
            readFailureSwitch: failureSwitch
        )
        let model = EquipmentWeightsViewModel(store: store)
        await model.load()
        let loaded = try #require(model.state.content)
        #expect(loaded.configurations.map(\.id) == [configuration.id])

        await failureSwitch.setFailing(true)
        await model.load()

        #expect(!model.state.isInitialLoading)
        #expect(model.state.content?.configurations.map(\.id) == [configuration.id])
        #expect(model.errorMessage == "Could not load equipment and weights: Storage unavailable")
    }
}

#if os(macOS)
@Suite("Equipment and weights pre-load render")
@MainActor
struct EquipmentWeightsPreLoadRenderTests {
    @Test("Pre-load equipment screen renders the shared loading view without field content")
    func preLoadHidesFieldsAndActions() async {
        let store = InMemoryGoodDiveStore()
        let shell = AppShellViewModel(store: store)
        await shell.load()
        let view = EquipmentAndWeightsContent(store: store)
            .environment(shell)
            .environment(\.goodDiveStore, store)
        let text = renderedPDFText(view, size: CGSize(width: 900, height: 1200))

        #expect(text.contains(LoadingView.accessibilityLabel))
        #expect(!text.contains("Equipment configurations"))
        #expect(!text.contains("Weight recommendation"))
        #expect(!text.contains("Log a weight check"))
        #expect(!text.contains("Pre-dive lookup"))
    }
}
#endif
