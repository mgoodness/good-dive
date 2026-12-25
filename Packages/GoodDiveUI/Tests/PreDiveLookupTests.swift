import Foundation
import Testing
import GoodDiveDomain
@testable import GoodDiveUI

@Suite("Pre-dive weight lookup")
@MainActor
struct PreDiveLookupTests {
    @Test("Prefill from a dive's weight-check card uses the check's configuration and water type")
    func prefillFromDiveAndCheck() {
        let diveConfigID = UUID()
        let checkConfigID = UUID()
        let dive = Dive(
            id: UUID(),
            createdAt: Date(timeIntervalSince1970: 0),
            waterType: .fresh,
            equipmentConfigurationID: diveConfigID
        )
        let check = WeightCheck(
            createdAt: Date(timeIntervalSince1970: 100),
            dateTime: Date(timeIntervalSince1970: 100),
            equipmentConfigurationID: checkConfigID,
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

        let withCheck = PreDiveLookupPrefill.from(dive: dive, check: check)
        #expect(withCheck.configurationID == checkConfigID)
        #expect(withCheck.waterType == .salt)

        let withoutCheck = PreDiveLookupPrefill.from(dive: dive, check: nil)
        #expect(withoutCheck.configurationID == diveConfigID)
        #expect(withoutCheck.waterType == .fresh)
    }

    @Test("Prefilled lookup resolves the numeric recommendation for the dive's configuration and water")
    func prefilledNumericLookup() async throws {
        let fixture = try await makeStoreWithAnchors(
            waterType: .salt,
            weights: [13_500, 14_000, 14_500],
            suit: .drysuit
        )
        let model = PreDiveLookupViewModel(
            store: fixture.store,
            configurationID: fixture.configuration.id,
            waterType: .salt
        )
        await model.load()

        #expect(model.selectedConfigurationID == fixture.configuration.id)
        #expect(model.selectedWaterType == .salt)
        #expect(model.recommendation?.lookupState == .numeric)
        #expect(model.recommendation?.headline == "14.0 kg")
        #expect(model.recommendation?.basisText == "based on 3 checks")
    }

    @Test("Lookup shows the no-anchor state when the configuration has no neutral check")
    func noAnchorLookup() async throws {
        let fixture = try await makeStoreWithAnchors(waterType: .salt, weights: [], suit: .drysuit)
        let model = PreDiveLookupViewModel(
            store: fixture.store,
            configurationID: fixture.configuration.id,
            waterType: .salt
        )
        await model.load()

        #expect(model.recommendation?.lookupState == .noAnchor)
        #expect(model.recommendation?.headline == "No anchor")
        #expect(model.recommendation?.prompts == ["Log a new weight check"])
    }

    @Test("Lookup withholds when the nearest configuration has an unknown component change")
    func withheldUnknownComponentLookup() async throws {
        let fixture = try await makeStoreWithAnchors(waterType: .salt, weights: [14_000], suit: .wetsuit)
        let target = EquipmentConfiguration(
            createdAt: Date(timeIntervalSince1970: 10),
            name: "D12 · Drysuit",
            cylinderSet: fixture.configuration.cylinderSet,
            exposureSuit: ExposureSuit(kind: .drysuit),
            rig: fixture.configuration.rig
        )
        try await fixture.store.saveEquipmentConfiguration(target)

        let model = PreDiveLookupViewModel(
            store: fixture.store,
            configurationID: target.id,
            waterType: .salt
        )
        await model.load()

        #expect(model.recommendation?.lookupState == .withheld)
        #expect(model.recommendation?.headline == "Withheld")
        #expect(model.recommendation?.unknownComponentsText == "Exposure suit")
        #expect(model.recommendation?.prompts == [
            "Log a new weight check",
            "Provide a component offset",
        ])
    }

    @Test("Lookup withholds cross-water adjustment when diver body mass is missing")
    func withheldMissingBodyMassLookup() async throws {
        let fixture = try await makeStoreWithAnchors(waterType: .fresh, weights: [14_000], suit: .drysuit)
        let model = PreDiveLookupViewModel(
            store: fixture.store,
            configurationID: fixture.configuration.id,
            waterType: .salt
        )
        await model.load()

        #expect(model.recommendation?.lookupState == .withheld)
        #expect(model.recommendation?.detail
            == "Missing diver body mass — add body mass or log a check in this water type.")
        #expect(model.recommendation?.prompts == [
            "Add diver body mass in Settings",
            "Log a check in this water type",
        ])
    }

    @Test("Nearest configuration with a known component delta is labelled low confidence")
    func lowConfidenceLookup() async throws {
        let fixture = try await makeStoreWithAnchors(waterType: .salt, weights: [13_500, 14_000, 14_500], suit: .drysuit)
        var anchored = fixture.configuration
        anchored.rig = Rig(backplateMaterial: .stainlessSteel)
        try await fixture.store.saveEquipmentConfiguration(anchored)

        let target = EquipmentConfiguration(
            createdAt: Date(timeIntervalSince1970: 10),
            name: "D12 · Drysuit · Aluminium plate",
            cylinderSet: anchored.cylinderSet,
            exposureSuit: anchored.exposureSuit,
            rig: Rig(backplateMaterial: .aluminium)
        )
        try await fixture.store.saveEquipmentConfiguration(target)

        let model = PreDiveLookupViewModel(
            store: fixture.store,
            configurationID: target.id,
            waterType: .salt
        )
        await model.load()

        #expect(model.recommendation?.lookupState == .lowConfidence)
        #expect(model.recommendation?.statusTitle == "Low confidence")
        #expect(model.recommendation?.headline == "15.5 kg")
        #expect(model.recommendation?.detail == "Low confidence — nearest configuration estimate")
    }

    private func makeStoreWithAnchors(
        waterType: WaterType,
        weights: [Int64],
        suit: ExposureSuitKind
    ) async throws -> (store: InMemoryGoodDiveStore, configuration: EquipmentConfiguration) {
        let store = InMemoryGoodDiveStore()
        try await store.saveSettings(AppSettings(displayUnitSystem: .metric))
        let configuration = EquipmentConfiguration(
            createdAt: Date(timeIntervalSince1970: 0),
            name: "D12 · \(suit.rawValue)",
            cylinderSet: CylinderSet(
                cylinder: Cylinder(
                    name: "12 L",
                    waterCapacity: Volume(millilitres: 12_000),
                    ratedPressure: Pressure(millibars: 200_000),
                    preset: .twelveLitre
                ),
                count: .doubles,
                valveConfiguration: ValveConfiguration(connection: .din, hasIsolationManifold: true)
            ),
            exposureSuit: ExposureSuit(kind: suit),
            rig: Rig(backplateMaterial: .stainlessSteel)
        )
        try await store.saveEquipmentConfiguration(configuration)
        for (index, grams) in weights.enumerated() {
            let date = Date(timeIntervalSince1970: TimeInterval(100 + index))
            let check = WeightCheck(
                createdAt: date,
                dateTime: date,
                equipmentConfigurationID: configuration.id,
                waterType: waterType,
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
            try await store.saveWeightCheck(check)
        }
        return (store, configuration)
    }
}
