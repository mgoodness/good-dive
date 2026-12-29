import Foundation
import Testing
import GoodDiveDomain
@testable import GoodDiveUI

@Suite("Dive detail review fixes")
@MainActor
struct DiveDetailReviewFixTests {
    @Test("Imported supply with zero cylinder capacity becomes SCR-eligible after editing its cylinder")
    func importedSupplyCapacityEditEnablesSCR() async throws {
        let store = InMemoryGoodDiveStore()
        let start = diveUITestDate(2026, 1, 15, 10, 0)
        let imported = try diveUITestBundle(
            fingerprint: 0x7101,
            start: start,
            samples: [
                diveUITestSample(0, depthMetres: 10, pressure: 200),
                diveUITestSample(600, depthMetres: 10, pressure: 150),
            ]
        )
        var bundle = imported.bundle
        var supply = bundle.gasSupplies[0]
        supply.cylinderSet.cylinder = Cylinder(
            id: supply.cylinderSet.cylinder.id,
            name: supply.cylinderSet.cylinder.name,
            waterCapacity: Volume(millilitres: 0),
            ratedPressure: Pressure(millibars: 0),
            preset: .custom
        )
        bundle.gasSupplies = [supply]
        _ = try await store.upsertImportedBundle(bundle)

        let model = DiveDetailViewModel(
            store: store,
            editingService: DiveEditingService(store: store),
            diveID: imported.diveID,
            displayUnitSystem: .metric,
            calendar: diveUITestCalendar(),
            locale: diveUITestLocale(),
            now: { diveUITestReference }
        )
        await model.reload()
        #expect(try diveDetailContent(model).derived.scr.isAvailable == false)
        #expect(try diveDetailContent(model).derived.scr.unavailableReasons.contains("Missing cylinder capacity"))
        let loadedSupply = try #require(model.primaryGasSupply)
        var draft = model.gasSupplyDraft(for: loadedSupply)
        draft.preset = .custom
        draft.waterCapacityText = "12"
        draft.ratedPressureText = "200"
        let saved = await model.saveGasSupply(draft)
        #expect(saved)
        #expect(model.errorMessage == nil)

        let storedSupply = try #require(try await store.gasSupply(id: loadedSupply.id))
        #expect(storedSupply.cylinderSet.cylinder.waterCapacity.millilitres == 12_000)
        #expect(storedSupply.cylinderSet.cylinder.ratedPressure.millibars == 200_000)
        #expect(try diveDetailContent(model).derived.scr.isAvailable)
        #expect(try diveDetailContent(model).derived.scr.valueText == "30.0 L/min")
    }

    @Test(
        "Imperial gas-supply draft keeps water capacity in litres and an unchanged save preserves the canonical HP100 cylinder"
    )
    func imperialGasSupplyRoundTripUnchanged() async throws {
        let store = InMemoryGoodDiveStore()
        let dive = diveUITestDive(
            name: "HP100 dive", startDateTime: LocalDateTime(storedWallClock: diveUITestReference))
        try await store.saveDive(dive)
        let cylinderSet = CylinderPresetCatalog.cylinderSet(preset: .hp100, count: .single)
        let descriptor = cylinderSet.cylinder
        let supply = GasSupply(
            id: UUID(),
            diveID: dive.id,
            role: .primary,
            gasMix: GasMix(oxygenPercent: 21, heliumPercent: 0, preset: .air),
            cylinderSet: cylinderSet,
            createdAt: diveUITestReference
        )
        try await store.saveGasSupply(supply)

        let model = DiveDetailViewModel(
            store: store,
            editingService: DiveEditingService(store: store),
            diveID: dive.id,
            displayUnitSystem: .imperial,
            calendar: diveUITestCalendar(),
            locale: diveUITestLocale(),
            now: { diveUITestReference }
        )
        await model.reload()
        let loaded = try #require(model.primaryGasSupply)
        let draft = model.gasSupplyDraft(for: loaded)
        #expect(draft.waterCapacityText == "12.9")
        #expect(draft.ratedPressureText == "3442")
        #expect(draft.preset == .hp100)

        #expect(await model.saveGasSupply(draft))
        let unchanged = try #require(try await store.gasSupply(id: supply.id))
        let unchangedCylinder = unchanged.cylinderSet.cylinder
        #expect(unchangedCylinder.waterCapacity == descriptor.waterCapacity)
        #expect(unchangedCylinder.waterCapacity.millilitres == 12_900)
        #expect(unchangedCylinder.ratedPressure == descriptor.ratedPressure)
        #expect(unchangedCylinder.preset == .hp100)
        #expect(unchangedCylinder.nominalGasVolume == descriptor.nominalGasVolume)
        #expect(unchangedCylinder.gueTankFactor == descriptor.gueTankFactor)

        var edited = model.gasSupplyDraft(for: unchanged)
        edited.waterCapacityText = "14"
        edited.ratedPressureText = "3000"
        #expect(await model.saveGasSupply(edited))
        let updated = try #require(try await store.gasSupply(id: supply.id))
        let updatedCylinder = updated.cylinderSet.cylinder
        #expect(updatedCylinder.waterCapacity == Volume(millilitres: 14_000))
        #expect(
            updatedCylinder.ratedPressure
                == UnitConversion.pressure(Decimal(3000), in: .psi)
        )
        #expect(updatedCylinder.preset == .custom)
        #expect(updatedCylinder.nominalGasVolume == nil)
        #expect(updatedCylinder.gueTankFactor == nil)
    }

    @Test("Pre-dive lookup prefill follows the linked check then the dive configuration and water type")
    func preDiveLookupPrefill() async throws {
        let store = InMemoryGoodDiveStore()
        let diveConfig = EquipmentConfiguration(
            id: UUID(),
            createdAt: diveUITestReference,
            name: "Dive config"
        )
        let checkConfig = EquipmentConfiguration(
            id: UUID(),
            createdAt: diveUITestReference,
            name: "Check config"
        )
        try await store.saveEquipmentConfiguration(diveConfig)
        try await store.saveEquipmentConfiguration(checkConfig)
        var dive = diveUITestDive(
            name: "Prefill dive",
            startDateTime: LocalDateTime(storedWallClock: diveUITestReference),
            equipmentConfigurationID: diveConfig.id,
            waterType: .fresh
        )
        try await store.saveDive(dive)
        let model = DiveDetailViewModel(
            store: store,
            editingService: DiveEditingService(store: store),
            diveID: dive.id,
            calendar: diveUITestCalendar(),
            locale: diveUITestLocale()
        )
        await model.reload()
        #expect(model.preDiveLookupPrefill.configurationID == diveConfig.id)
        #expect(model.preDiveLookupPrefill.waterType == .fresh)

        let check = WeightCheck(
            createdAt: diveUITestReference,
            dateTime: diveUITestReference,
            linkedDiveID: dive.id,
            equipmentConfigurationID: checkConfig.id,
            waterType: .salt,
            totalWeight: Mass(grams: 14_000),
            distribution: WeightDistribution(
                ditchable: Mass(grams: 14_000),
                backplate: Mass(grams: 0),
                trimPockets: Mass(grams: 0)
            ),
            tankGasState: .reserve,
            outcome: .neutral(stopDepth: nil, reserveGas: nil)
        )
        try await store.saveWeightCheck(check)
        dive.weightCheckID = check.id
        try await store.saveDive(dive)
        await model.reload()
        #expect(model.preDiveLookupPrefill.configurationID == checkConfig.id)
        #expect(model.preDiveLookupPrefill.waterType == .salt)
    }

    @Test("Weight-check entry on dive detail is prefilled, linked and saves date/time plus reserve gas")
    func weightCheckEntryOnDiveDetail() async throws {
        let store = InMemoryGoodDiveStore()
        let configuration = EquipmentConfiguration(
            id: UUID(),
            createdAt: diveUITestReference,
            name: "D12"
        )
        try await store.saveEquipmentConfiguration(configuration)
        let dive = diveUITestDive(
            name: "Needs check",
            startDateTime: LocalDateTime(storedWallClock: diveUITestReference),
            equipmentConfigurationID: configuration.id,
            waterType: .salt
        )
        try await store.saveDive(dive)
        let model = DiveDetailViewModel(
            store: store,
            editingService: DiveEditingService(store: store),
            diveID: dive.id,
            displayUnitSystem: .metric,
            calendar: diveUITestCalendar(),
            locale: diveUITestLocale(),
            now: { diveUITestReference }
        )
        await model.reload()
        let form = model.makeWeightCheckForm()
        #expect(form.configurationID == configuration.id)
        #expect(form.waterType == .salt)
        #expect(form.linkedDiveID == dive.id)

        let checkDate = Date(timeIntervalSince1970: 1_800_000_500)
        form.dateTime = checkDate
        form.totalWeightText = "14"
        form.bucketTexts[.ditchable] = "14"
        form.gasStateChoice = .reserve
        form.outcomeChoice = .neutral
        form.stopDepthText = "3"
        form.reserveGasText = "50"
        let saved = await model.saveWeightCheck(form)
        #expect(saved)
        #expect(model.errorMessage == nil)
        let stored = try #require(try await store.weightCheck(forDiveID: dive.id))
        #expect(stored.dateTime == checkDate)
        #expect(
            stored.outcome
                == .neutral(
                    stopDepth: UnitConversion.depth(3, in: .metres),
                    reserveGas: UnitConversion.pressure(50, in: .bar)
                ))
        #expect(model.linkedWeightCheck?.id == stored.id)
        #expect(try await store.dive(id: dive.id)?.weightCheckID == stored.id)
    }

    @Test("Manual dive plus added gas supply and entered pressures/SCR overrides becomes SCR-eligible with provenance")
    func manualDiveOverridesEnableSCR() async throws {
        let store = InMemoryGoodDiveStore()
        let diveID = UUID()
        let manual = Dive(
            id: diveID,
            identityKind: .manual,
            sourceRecordIDs: [],
            createdAt: diveUITestReference,
            startDateTime: LocalDateTime(storedWallClock: diveUITestReference),
            unitSystem: .metric,
            waterType: .fresh,
            name: "Manual dive"
        )
        try await store.saveDive(manual)
        let now = Date(timeIntervalSince1970: 1_800_001_000)
        let model = DiveDetailViewModel(
            store: store,
            editingService: DiveEditingService(store: store),
            diveID: diveID,
            displayUnitSystem: .metric,
            calendar: diveUITestCalendar(),
            locale: diveUITestLocale(),
            now: { now }
        )
        await model.reload()
        #expect(model.gasSupplies.isEmpty)
        #expect(try diveDetailContent(model).derived.scr.isAvailable == false)

        let supplyID = try #require(await model.addGasSupply(preset: .twelveLitre))
        #expect(try await store.gasSupply(id: supplyID)?.diveID == diveID)
        var draft = model.logbookDraft
        draft.startPressureText = "200"
        draft.endPressureText = "150"
        draft.durationText = "10:00"
        draft.averageDepthText = "10"
        let saved = await model.saveLogbook(draft)
        #expect(saved)
        #expect(model.errorMessage == nil)
        #expect(try diveDetailContent(model).derived.scr.isAvailable)
        #expect(try diveDetailContent(model).derived.scr.valueText == "30.0 L/min")

        let overrides = try await store.overrides(targetID: diveID)
        #expect(
            Set(overrides.map(\.fieldKey)) == [
                OverrideFieldKey.startPressure.rawValue,
                OverrideFieldKey.endPressure.rawValue,
                OverrideFieldKey.duration.rawValue,
                OverrideFieldKey.averageDepth.rawValue,
            ])
        #expect(overrides.allSatisfy { $0.source == .userEntered && $0.recordedAt == now })
        #expect(try diveDetailContent(model).derived.overrideProvenance.contains { $0.fieldLabel == "Start pressure" })
        #expect(model.logbookDraft.startPressureText == "200")
        #expect(model.logbookDraft.durationText == "10:00")

        // Direct SCR Override replaces the derived value and keeps provenance.
        var scrDraft = model.logbookDraft
        scrDraft.scrOverrideText = "22.5"
        #expect(await model.saveLogbook(scrDraft))
        #expect(try diveDetailContent(model).derived.scr.valueText == "22.5 L/min")
        #expect(try diveDetailContent(model).derived.scr.isOverridden)
        let storedOverrides = try await store.overrides(targetID: diveID)
        #expect(storedOverrides.contains { $0.fieldKey == OverrideFieldKey.scr.rawValue })
        #expect(
            try diveDetailContent(model).derived.overrideProvenance.contains {
                $0.fieldLabel == "SCR" && $0.valueText == "22.5"
            })
    }
}
