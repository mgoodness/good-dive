import Foundation
import Testing
import GoodDiveDomain
@testable import GoodDiveUI

@Suite("Equipment and weights view model")
@MainActor
struct EquipmentWeightsViewModelTests {
    @Test("Loads configurations and computes the recommendation for the selected configuration and water")
    func loadsAndComputesRecommendation() async throws {
        let fixture = try await makeStoreWithAnchors([
            (13_500, Date(timeIntervalSince1970: 100)),
            (14_000, Date(timeIntervalSince1970: 200)),
            (14_500, Date(timeIntervalSince1970: 300)),
        ])
        let model = EquipmentWeightsViewModel(store: fixture.store)
        await model.load()
        model.selectConfiguration(fixture.configuration.id)
        model.selectWaterType(.salt)
        model.setTargetGasState(.reserve)

        #expect(model.configurations.map(\.id) == [fixture.configuration.id])
        #expect(model.selectedConfigurationID == fixture.configuration.id)
        #expect(try #require(model.state.content).configurationChecks.count == 3)
        #expect(model.recommendation?.lookupState == .numeric)
        #expect(model.recommendation?.headline == "14.0 kg")
        #expect(model.recommendation?.basisText == "based on 3 checks")
        #expect(model.recommendation?.contributingChecks.count == 3)
        #expect(model.recommendationResult?.recommendation.recommendedWeight == Mass(grams: 14_000))
    }

    @Test("Saving a weight check adds it to the anchor set and updates the recommendation")
    func savingCheckUpdatesRecommendation() async throws {
        let fixture = try await makeStoreWithAnchors([
            (13_500, Date(timeIntervalSince1970: 100)),
            (14_500, Date(timeIntervalSince1970: 200)),
        ])
        let model = EquipmentWeightsViewModel(store: fixture.store)
        await model.load()
        model.selectConfiguration(fixture.configuration.id)
        model.selectWaterType(.salt)
        model.setTargetGasState(.reserve)
        #expect(model.recommendation?.basisText == "based on 2 checks")

        let form = model.makeWeightCheckForm()
        form.totalWeightText = "14.0"
        form.bucketTexts[.ditchable] = "4"
        form.bucketTexts[.backplate] = "4"
        form.bucketTexts[.trimPockets] = "6"
        form.bucketTexts[.ankleOther] = "0"
        form.outcomeChoice = .neutral
        form.gasStateChoice = .reserve
        form.dateTime = Date(timeIntervalSince1970: 300)

        let saved = await model.saveWeightCheck(form)

        #expect(saved != nil)
        #expect(try #require(model.state.content).configurationChecks.count == 3)
        #expect(model.recommendation?.basisText == "based on 3 checks")
        #expect(model.recommendation?.headline == "14.0 kg")
    }

    @Test("Pinning a check promotes it into the contributing anchors")
    func pinCheck() async throws {
        let fixture = try await makeStoreWithAnchors([
            (12_000, Date(timeIntervalSince1970: 100)),
            (13_500, Date(timeIntervalSince1970: 200)),
            (14_000, Date(timeIntervalSince1970: 300)),
            (14_500, Date(timeIntervalSince1970: 400)),
        ])
        let model = EquipmentWeightsViewModel(store: fixture.store)
        await model.load()
        model.selectConfiguration(fixture.configuration.id)
        model.selectWaterType(.salt)
        model.setTargetGasState(.reserve)
        let checks = try #require(model.state.content).configurationChecks
        let oldest = try #require(checks.first { $0.totalWeight == Mass(grams: 12_000) })
        #expect(model.recommendation?.contributingChecks.contains { $0.id == oldest.id } == false)

        await model.togglePin(checkID: oldest.id)

        let stored = try #require(try await fixture.store.weightCheck(id: oldest.id))
        #expect(stored.isPinned)
        #expect(model.recommendation?.contributingChecks.contains { $0.id == oldest.id } == true)
        let row = try #require(model.recommendation?.contributingChecks.first { $0.id == oldest.id })
        #expect(row.isPinned)
        #expect(row.statusText == "Pinned")
    }

    @Test("Excluding a check removes it from anchor selection")
    func excludeCheck() async throws {
        let fixture = try await makeStoreWithAnchors([
            (13_000, Date(timeIntervalSince1970: 100)),
            (14_000, Date(timeIntervalSince1970: 200)),
        ])
        let model = EquipmentWeightsViewModel(store: fixture.store)
        await model.load()
        model.selectConfiguration(fixture.configuration.id)
        model.selectWaterType(.salt)
        model.setTargetGasState(.reserve)
        #expect(model.recommendation?.headline == "13.5 kg")

        let checks = try #require(model.state.content).configurationChecks
        let latest = try #require(checks.first { $0.totalWeight == Mass(grams: 14_000) })
        await model.toggleExclude(checkID: latest.id)

        let stored = try #require(try await fixture.store.weightCheck(id: latest.id))
        #expect(stored.isExcluded)
        #expect(model.recommendation?.basisText == "based on 1 check")
        #expect(model.recommendation?.headline == "13.0 kg")
    }

    @Test("Disagreement choice applies an Override while preserving the median")
    func disagreementChoiceAndClearOverride() async throws {
        let fixture = try await makeStoreWithAnchors([
            (13_000, Date(timeIntervalSince1970: 100)),
            (14_000, Date(timeIntervalSince1970: 200)),
            (15_000, Date(timeIntervalSince1970: 300)),
        ])
        let model = EquipmentWeightsViewModel(store: fixture.store)
        await model.load()
        model.selectConfiguration(fixture.configuration.id)
        model.selectWaterType(.salt)
        model.setTargetGasState(.reserve)

        let disagreement = try #require(model.recommendation?.disagreement)
        #expect(disagreement.choices.map(\.weightText) == ["13.0 kg", "14.0 kg", "15.0 kg"])

        await model.chooseDisagreementChoice(Mass(grams: 15_000))

        #expect(model.recommendation?.headline == "15.0 kg")
        #expect(model.recommendation?.overrideText == "Override 15.0 kg (median 14.0 kg)")
        #expect(model.recommendationResult?.appliedRecommendationOverride == Mass(grams: 15_000))
        #expect(model.recommendationResult?.unoverriddenWeight == Mass(grams: 14_000))
        let overrides = try await fixture.store.overrides(targetID: fixture.configuration.id)
        #expect(overrides.count == 1)
        #expect(overrides.first?.fieldKey == WeightRecommendationEngine.recommendationOverrideFieldKey)
        #expect(overrides.first?.value == .mass(Mass(grams: 15_000)))
        #expect(overrides.first?.source == .userEntered)

        await model.clearOverride()

        #expect(model.recommendation?.headline == "14.0 kg")
        #expect(model.recommendation?.overrideText == nil)
        #expect(try await fixture.store.overrides(targetID: fixture.configuration.id).isEmpty)
    }

    @Test("Saving and deleting a configuration refreshes the list")
    func saveAndDeleteConfiguration() async throws {
        let store = InMemoryGoodDiveStore()
        let model = EquipmentWeightsViewModel(store: store)
        await model.load()
        #expect(model.configurations.isEmpty)

        let form = EquipmentConfigurationFormModel()
        form.name = "AL80 · Wetsuit"
        let saved = try await model.saveConfiguration(form)
        #expect(saved?.name == "AL80 · Wetsuit")
        #expect(model.configurations.count == 1)
        #expect(model.selectedConfigurationID == saved?.id)

        await model.deleteConfiguration(id: saved!.id)
        #expect(model.configurations.isEmpty)
        #expect(model.selectedConfigurationID == nil)
    }

    private func makeStoreWithAnchors(
        _ anchors: [(Int64, Date)]
    ) async throws -> (store: InMemoryGoodDiveStore, configuration: EquipmentConfiguration) {
        let store = InMemoryGoodDiveStore()
        try await store.saveSettings(AppSettings(displayUnitSystem: .metric))
        let configuration = EquipmentConfiguration(
            createdAt: Date(timeIntervalSince1970: 0),
            name: "D12 · Drysuit · Steel plate",
            cylinderSet: CylinderSet(
                cylinder: Cylinder(
                    name: "12 L",
                    waterCapacity: Volume(millilitres: 12_000),
                    ratedPressure: Pressure(millibars: 200_000),
                    preset: .twelveLitre
                ),
                count: .doubles,
                valveConfiguration: ValveConfiguration(connection: .din, hasIsolationManifold: true)
            )
        )
        try await store.saveEquipmentConfiguration(configuration)
        for (index, (grams, date)) in anchors.enumerated() {
            let check = WeightCheck(
                createdAt: date,
                dateTime: date,
                equipmentConfigurationID: configuration.id,
                waterType: .salt,
                totalWeight: Mass(grams: grams),
                distribution: WeightDistribution(
                    ditchable: Mass(grams: grams),
                    backplate: Mass(grams: 0),
                    trimPockets: Mass(grams: 0),
                    ankleOther: Mass(grams: 0)
                ),
                tankGasState: .reserve,
                outcome: .neutral(stopDepth: nil, reserveGas: nil)
            )
            // Keep deterministic identities distinct even when dates are reused.
            _ = index
            try await store.saveWeightCheck(check)
        }
        return (store, configuration)
    }

    @Test("gas mix, dry-gear mass and per-component offsets feed the recommendation engine")
    func weightingInputsFeedRecommendation() async throws {
        let store = InMemoryGoodDiveStore()
        try await store.saveSettings(
            AppSettings(
                displayUnitSystem: .metric,
                bodyMass: Mass(grams: 80_000)
            )
        )
        let cylinderSet = CylinderSet(
            cylinder: Cylinder(
                name: "12 L",
                waterCapacity: Volume(millilitres: 12_000),
                ratedPressure: Pressure(millibars: 200_000),
                preset: .twelveLitre
            ),
            count: .doubles,
            valveConfiguration: ValveConfiguration(connection: .din, hasIsolationManifold: true)
        )
        let anchored = EquipmentConfiguration(
            id: UUID(),
            createdAt: Date(timeIntervalSince1970: 0),
            name: "Wetsuit D12",
            cylinderSet: cylinderSet,
            exposureSuit: ExposureSuit(kind: .wetsuit, thicknessMillimetres: 5),
            rig: Rig(backplateMaterial: .stainlessSteel)
        )
        let target = EquipmentConfiguration(
            id: UUID(),
            createdAt: Date(timeIntervalSince1970: 1),
            name: "Drysuit D12",
            cylinderSet: cylinderSet,
            exposureSuit: ExposureSuit(kind: .drysuit),
            rig: Rig(backplateMaterial: .stainlessSteel)
        )
        try await store.saveEquipmentConfiguration(anchored)
        try await store.saveEquipmentConfiguration(target)
        let check = WeightCheck(
            createdAt: Date(timeIntervalSince1970: 10),
            dateTime: Date(timeIntervalSince1970: 10),
            equipmentConfigurationID: anchored.id,
            waterType: .fresh,
            totalWeight: Mass(grams: 14_000),
            distribution: WeightDistribution(
                ditchable: Mass(grams: 14_000),
                backplate: Mass(grams: 0),
                trimPockets: Mass(grams: 0),
                ankleOther: Mass(grams: 0)
            ),
            tankGasState: .full,
            outcome: .neutral(stopDepth: nil, reserveGas: nil)
        )
        try await store.saveWeightCheck(check)

        let model = EquipmentWeightsViewModel(store: store)
        await model.load()
        model.selectConfiguration(target.id)
        model.selectWaterType(.salt)
        model.setTargetGasState(.reserve)

        // Unknown suit change withholds until a per-component offset is given.
        #expect(model.recommendation?.lookupState == .withheld)
        #expect(model.recommendation?.unknownComponentsText == "Exposure suit")

        model.setComponentOffset(Mass(grams: 1_000), for: .exposureSuit)
        #expect(model.recommendation?.lookupState == .lowConfidence)
        #expect(model.recommendation?.isNumeric == true)
        let withAir = model.recommendationResult?.recommendation.recommendedWeight
        #expect(withAir != nil)

        // Changing gas mix adjusts the gas-state delta.
        model.setGasMixPreset(.mix18_45)
        let withTrimix = model.recommendationResult?.recommendation.recommendedWeight
        #expect(withTrimix != withAir)
        #expect(model.gasMix.preset == .mix18_45)

        // Dry-gear mass adjusts the water-type delta.
        let beforeDryGear = model.recommendationResult
        model.setDryGearMass(Mass(grams: 5_000))
        let afterDryGear = model.recommendationResult
        #expect(afterDryGear != beforeDryGear)
        #expect(afterDryGear?.recommendation.deltas.contains { $0.kind == .waterType } == true)

        model.setComponentOffset(nil, for: .exposureSuit)
        model.setGasMixPreset(.air)
        model.setDryGearMass(nil)
        #expect(model.recommendation?.lookupState == .withheld)
    }
}
