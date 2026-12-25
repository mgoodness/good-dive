import Foundation
import Testing
import GoodDiveDomain
@testable import GoodDiveUI

@Suite("Pre-dive lookup load state")
@MainActor
struct PreDiveLookupLoadStateTests {
    private func makeFixture() async throws -> (
        store: InMemoryGoodDiveStore,
        configuration: EquipmentConfiguration
    ) {
        let store = InMemoryGoodDiveStore()
        try await store.saveSettings(AppSettings(displayUnitSystem: .metric))
        let configuration = EquipmentConfiguration(
            createdAt: Date(timeIntervalSince1970: 0),
            name: "D12 · Drysuit",
            cylinderSet: CylinderSet(
                cylinder: CylinderPresetCatalog.cylinder(for: .twelveLitre),
                count: .doubles,
                valveConfiguration: ValveConfiguration(connection: .din)
            ),
            exposureSuit: ExposureSuit(kind: .drysuit),
            rig: Rig(backplateMaterial: .stainlessSteel)
        )
        try await store.saveEquipmentConfiguration(configuration)
        let date = Date(timeIntervalSince1970: 100)
        try await store.saveWeightCheck(
            WeightCheck(
                createdAt: date,
                dateTime: date,
                equipmentConfigurationID: configuration.id,
                waterType: .salt,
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
        )
        return (store, configuration)
    }

    @Test("Initial state is loading with no configurations or recommendation exposed")
    func initialState() {
        let model = PreDiveLookupViewModel(store: InMemoryGoodDiveStore())

        #expect(model.state.isInitialLoading)
        #expect(model.state.content == nil)
        #expect(model.configurations.isEmpty)
        #expect(model.presentation == nil)
    }

    @Test("Loaded state carries configurations and the recommendation")
    func loadedState() async throws {
        let fixture = try await makeFixture()
        let model = PreDiveLookupViewModel(
            store: fixture.store,
            configurationID: fixture.configuration.id,
            waterType: .salt
        )
        await model.load()

        let content = try #require(model.state.content)
        #expect(content.configurations.map(\.id) == [fixture.configuration.id])
        #expect(content.selectedConfigurationID == fixture.configuration.id)
        #expect(content.selectedWaterType == .salt)
        #expect(content.recommendation?.headline == "14.0 kg")
        #expect(content.recommendation?.lookupState == .numeric)
    }

    @Test("A failed initial load exposes an error instead of placeholders")
    func failedInitialLoad() async {
        let inner = InMemoryGoodDiveStore()
        let store = FailingGasSupplyStore(inner: inner, failing: .readAll)
        let model = PreDiveLookupViewModel(store: store)
        await model.load()

        #expect(model.state.content == nil)
        #expect(model.state.errorMessage == "Could not load pre-dive lookup: Storage unavailable")
        #expect(model.presentation == nil)
    }

    @Test("Reload after loaded keeps the previous content visible and never re-enters initial loading")
    func reloadKeepsLoadedContent() async throws {
        let base = try await makeFixture()
        let failureSwitch = StoreReadFailureSwitch()
        let store = FailingGasSupplyStore(
            inner: base.store,
            failing: .save,
            readFailureSwitch: failureSwitch
        )
        let model = PreDiveLookupViewModel(
            store: store,
            configurationID: base.configuration.id,
            waterType: .salt
        )
        await model.load()
        #expect(model.state.content?.recommendation?.headline == "14.0 kg")

        await failureSwitch.setFailing(true)
        await model.load()

        #expect(!model.state.isInitialLoading)
        #expect(model.state.content?.recommendation?.headline == "14.0 kg")
        #expect(model.errorMessage == "Could not load pre-dive lookup: Storage unavailable")
    }
}

#if os(macOS)
@Suite("Pre-dive lookup pre-load render")
@MainActor
struct PreDiveLookupPreLoadRenderTests {
    @Test("Pre-load lookup renders loading without pickers or empty-state copy")
    func preLoadHidesFields() {
        let store = InMemoryGoodDiveStore()
        let view = PreDiveWeightLookupPanel()
            .environment(\.goodDiveStore, store)
        let text = renderedPDFText(view, size: CGSize(width: 600, height: 500))

        #expect(text.contains(LoadingView.accessibilityLabel))
        #expect(!text.contains("Select configuration"))
        #expect(!text.contains("Add an equipment configuration to use pre-dive lookup."))
        #expect(!text.contains("Choose a configuration to see a recommendation."))
    }
}
#endif
