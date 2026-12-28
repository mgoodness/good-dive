import Foundation
import Testing
import GoodDiveDomain
@testable import GoodDiveUI

@Suite("Dive detail view model")
@MainActor
struct DiveDetailViewModelTests {
    @Test("Detail presents logbook, linked weight check, derived values with overrides, imported data and profile")
    func detailPresentation() async throws {
        let store = InMemoryGoodDiveStore()
        let site = DiveSite(createdAt: diveUITestReference, name: "Blue Hole")
        let teammate = Teammate(createdAt: diveUITestReference, name: "Alex")
        let label = Label(createdAt: diveUITestReference, name: "Training")
        let config = EquipmentConfiguration(
            id: UUID(),
            createdAt: diveUITestReference,
            name: "D12 drysuit",
            cylinderSet: CylinderSet(
                cylinder: CylinderPresetCatalog.cylinder(for: .twelveLitre),
                count: .single,
                valveConfiguration: ValveConfiguration(connection: .din)
            ),
            exposureSuit: ExposureSuit(kind: .drysuit, undergarment: Undergarment(name: "Warm"))
        )
        try await store.saveDiveSite(site)
        try await store.saveTeammate(teammate)
        try await store.saveLabel(label)
        try await store.saveEquipmentConfiguration(config)

        // A preceding same-day dive ending at 09:10 gives the current dive a 50 min surface interval.
        let previousStart = diveUITestDate(2026, 1, 15, 9, 0)
        let previous = try diveUITestBundle(
            fingerprint: 0x2000,
            start: previousStart,
            samples: [
                diveUITestSample(0, depthMetres: 10, pressure: 200),
                diveUITestSample(600, depthMetres: 10, pressure: 150),
            ]
        )
        _ = try await store.upsertImportedBundle(previous.bundle)

        let start = diveUITestDate(2026, 1, 15, 10, 0)
        let current = try diveUITestBundle(
            fingerprint: 0x2001,
            start: start,
            samples: [
                diveUITestSample(0, depthMetres: 10, pressure: 200, temperatureCelsius: 17),
                diveUITestSample(600, depthMetres: 10, pressure: 150, temperatureCelsius: 19),
            ],
            deviceDuration: 700,
            deviceMaxDepthMetres: 20,
            sourceDiveNumber: 42
        )
        var dive = current.dive
        dive.name = "Deep wall"
        dive.diveNumber = 99
        dive.diveSiteID = site.id
        dive.teammateIDs = [teammate.id]
        dive.labelIDs = [label.id]
        dive.notes = "Great dive"
        dive.conditions = DiveConditions(
            weather: "Sunny",
            visibility: UnitConversion.depth(20, in: .metres),
            airTemperature: Temperature(centidegreesCelsius: 2_400)
        )
        dive.entry = .boat
        dive.equipmentConfigurationID = config.id
        let check = WeightCheck(
            id: UUID(),
            createdAt: diveUITestReference,
            dateTime: start,
            linkedDiveID: dive.id,
            notes: "Felt neutral",
            equipmentConfigurationID: config.id,
            waterType: .salt,
            totalWeight: Mass(grams: 14_000),
            distribution: WeightDistribution(
                ditchable: Mass(grams: 4_000),
                backplate: Mass(grams: 4_000),
                trimPockets: Mass(grams: 6_000)
            ),
            tankGasState: .full,
            outcome: .neutral(
                stopDepth: UnitConversion.depth(3, in: .metres),
                reserveGas: UnitConversion.pressure(50, in: .bar)
            )
        )
        try await store.saveWeightCheck(check)
        dive.weightCheckID = check.id
        var bundle = current.bundle
        bundle.dive = dive
        _ = try await store.upsertImportedBundle(bundle)

        let recordedAt = diveUITestDate(2026, 1, 15, 12, 0)
        let override = Override(
            targetID: dive.id,
            fieldKey: SCRFieldKey.endPressure,
            value: .pressure(UnitConversion.pressure(160, in: .bar)),
            source: .userEntered,
            recordedAt: recordedAt
        )
        try await store.saveOverride(override)

        let service = DiveEditingService(store: store)
        let model = DiveDetailViewModel(
            store: store,
            editingService: service,
            diveID: dive.id,
            displayUnitSystem: .metric,
            calendar: diveUITestCalendar(),
            locale: diveUITestLocale()
        )
        await model.reload()

        #expect(try diveDetailContent(model).displayName == "Deep wall")
        #expect(try diveDetailContent(model).siteSubtitle == "Blue Hole")
        #expect(try diveDetailContent(model).dateTimeText == "2026-01-15 10:00")
        #expect(try diveDetailContent(model).durationText == "10:00")
        #expect(try diveDetailContent(model).maxDepthText == "10 m")

        let logbook = try diveDetailContent(model).logbook
        #expect(logbook.name == "Deep wall")
        #expect(logbook.diveNumberText == "99")
        #expect(logbook.diveNumberIsOverridden == true)
        #expect(logbook.siteName == "Blue Hole")
        #expect(logbook.teammates == ["Alex"])
        #expect(logbook.labels == ["Training"])
        #expect(logbook.notes == "Great dive")
        #expect(logbook.weather == "Sunny")
        #expect(logbook.visibilityText == "20 m")
        #expect(logbook.airTemperatureText == "24 °C")
        #expect(logbook.entryText == "Boat")

        #expect(try diveDetailContent(model).equipment?.name == "D12 drysuit")
        #expect(try diveDetailContent(model).equipment?.components.contains { $0.contains("12 L") } == true)

        let weight = try #require(try diveDetailContent(model).weightCheckSummary)
        #expect(weight.configurationName == "D12 drysuit")
        #expect(weight.waterTypeText == "Salt")
        #expect(weight.totalWeightText == "14 kg")
        #expect(
            weight.distributionText
                == "Ditchable 4 kg · Backplate 4 kg · Trim 6 kg"
        )
        #expect(weight.tankGasStateText == "Full")
        #expect(weight.outcomeText == "Neutral at 3 m with 50 bar reserve")
        #expect(weight.notes == "Felt neutral")

        let derived = try diveDetailContent(model).derived
        #expect(derived.inWaterDurationText == "10:00")
        #expect(derived.deviceDurationText == "11:40")
        #expect(derived.deviceDurationDiffers == true)
        #expect(derived.averageDepthText == "10 m")
        #expect(derived.meanTemperatureText == "18 °C")
        #expect(derived.temperatureRangeText == "17 °C – 19 °C")
        #expect(derived.surfaceIntervalText == "50:00")
        #expect(derived.gasSupplyStartPressureText == "200 bar")
        #expect(derived.gasSupplyEndPressureText == "150 bar")
        #expect(derived.scr.isAvailable == true)
        #expect(derived.scr.valueText == "24.0 L/min")
        #expect(derived.scr.isOverridden == true)
        #expect(derived.scr.unavailableReasons.isEmpty)
        let overridePresentation = try #require(derived.overrideProvenance.first)
        #expect(overridePresentation.fieldLabel == "End pressure")
        #expect(overridePresentation.valueText == "160 bar")
        #expect(overridePresentation.sourceText == "User entered")
        #expect(overridePresentation.recordedAtText == "2026-01-15 12:00")

        let imported = try #require(try diveDetailContent(model).importedData)
        #expect(imported.isReadOnly == true)
        #expect(imported.records.count == 1)
        let record = imported.records[0]
        #expect(record.modelText == "Peregrine TX")
        #expect(record.firmwareText == "V105")
        #expect(record.logversionText == "17")
        #expect(record.serialText == "00000000")
        #expect(record.deviceDurationText == "11:40")
        #expect(record.deviceMaxDepthText == "20 m")
        #expect(record.readOnlyNote == "Imported data is read-only")
        #expect(imported.overrides.contains { $0.fieldLabel == "End pressure" })

        #expect(try diveDetailContent(model).profile.depthPoints.count == 2)
        #expect(try diveDetailContent(model).profile.depthPoints.first?.timeMilliseconds == 0)
        #expect(try diveDetailContent(model).profile.depthPoints.first?.depth.millimetres == 10_000)
        #expect(try diveDetailContent(model).profile.durationMilliseconds == 600_000)
        #expect(try diveDetailContent(model).profile.pressure.segments.count == 1)
        #expect(try diveDetailContent(model).profile.pressure.segments[0].count == 2)
    }

    @Test("Detail presents the live dive computer name, Serial fallback and nil for manual dives")
    func detailComputerName() async throws {
        let store = InMemoryGoodDiveStore()
        let namedSerial = DiveComputerSerial("ABC123")
        try await store.setDiveComputerName("My Peregrine TX", for: namedSerial)
        let start = diveUITestDate(2026, 3, 1, 9, 0)
        let namedImport = try diveUITestBundle(
            fingerprint: 0x4101,
            start: start,
            samples: [diveUITestSample(0, depthMetres: 10, pressure: 200)],
            serial: namedSerial
        )
        _ = try await store.upsertImportedBundle(namedImport.bundle)
        let unnamedImport = try diveUITestBundle(
            fingerprint: 0x4102,
            start: start.addingTimeInterval(600),
            samples: [diveUITestSample(0, depthMetres: 8, pressure: 200)],
            serial: DiveComputerSerial("ZZ999")
        )
        _ = try await store.upsertImportedBundle(unnamedImport.bundle)
        let manual = diveUITestDive(
            name: "Manual dive",
            startDateTime: LocalDateTime(storedWallClock: start.addingTimeInterval(1_200))
        )
        try await store.saveDive(manual)

        func detail(_ diveID: UUID) async throws -> DiveDetailViewModel {
            let model = DiveDetailViewModel(
                store: store,
                editingService: DiveEditingService(store: store),
                diveID: diveID,
                displayUnitSystem: .metric,
                calendar: diveUITestCalendar(),
                locale: diveUITestLocale()
            )
            await model.reload()
            return model
        }

        let namedModel = try await detail(namedImport.diveID)
        #expect(try diveDetailContent(namedModel).computerName == "My Peregrine TX")
        let unnamedModel = try await detail(unnamedImport.diveID)
        #expect(try diveDetailContent(unnamedModel).computerName == "Serial ZZ999")
        let manualModel = try await detail(manual.id)
        #expect(try diveDetailContent(manualModel).computerName == nil)

        // Renaming and forgetting are looked up live on the next detail load.
        try await store.setDiveComputerName("Renamed computer", for: namedSerial)
        let renamedModel = try await detail(namedImport.diveID)
        #expect(try diveDetailContent(renamedModel).computerName == "Renamed computer")

        try await store.clearDiveComputerName(for: namedSerial)
        let forgottenModel = try await detail(namedImport.diveID)
        #expect(try diveDetailContent(forgottenModel).computerName == "Serial ABC123")
    }

    @Test("Detail profile trims and anchors without mutating resolved samples or derived values")
    func profileTrimsPresentationOnly() async throws {
        let store = InMemoryGoodDiveStore()
        let start = diveUITestDate(2026, 2, 1, 10, 0)
        let samples: [DiveSample] = [
            diveUITestSample(10, depthMetres: 5, pressure: 200, temperatureCelsius: 18),
            diveUITestSample(70, depthMetres: 10, pressure: 190, temperatureCelsius: 18),
            diveUITestSample(130, depthMetres: 12, pressure: 180, temperatureCelsius: 18),
            diveUITestSample(190, depthMetres: 0, pressure: 175, temperatureCelsius: 18),
            diveUITestSample(250, depthMetres: 0, pressure: 170, temperatureCelsius: 18),
        ]
        let imported = try diveUITestBundle(
            fingerprint: 0x2062,
            start: start,
            samples: samples,
            deviceDuration: 300,
            deviceMaxDepthMetres: 12
        )
        _ = try await store.upsertImportedBundle(imported.bundle)

        let service = DiveEditingService(store: store)
        let model = DiveDetailViewModel(
            store: store,
            editingService: service,
            diveID: imported.diveID,
            displayUnitSystem: .metric,
            calendar: diveUITestCalendar(),
            locale: diveUITestLocale()
        )
        await model.reload()

        // Resolved source samples stay full-length; trimming is presentation only.
        #expect(try await service.samples(for: imported.diveID) == samples)

        #expect(
            try diveDetailContent(model).profile.depthPoints.map(\.timeMilliseconds)
                == [0, 10_000, 70_000, 130_000, 190_000]
        )
        #expect(
            try diveDetailContent(model).profile.depthPoints.map(\.depth.millimetres)
                == [0, 5_000, 10_000, 12_000, 0]
        )
        #expect(try diveDetailContent(model).profile.durationMilliseconds == 190_000)
        #expect(try diveDetailContent(model).profile.maxDepth == Depth(millimetres: 12_000))
        #expect(
            try diveDetailContent(model).profile.pressure.segments.map { segment in
                segment.map(\.pressure.millibars)
            } == [[200_000, 190_000, 180_000]]
        )
        #expect(
            try diveDetailContent(model).profile.pressure.segments.map { segment in
                segment.map(\.timeMilliseconds)
            } == [[10_000, 70_000, 130_000]]
        )

        // Derived values and secondary device duration are unchanged.
        #expect(try diveDetailContent(model).derived.inWaterDurationText == "2:00")
        #expect(try diveDetailContent(model).derived.deviceDurationText == "5:00")
        #expect(try diveDetailContent(model).derived.deviceDurationDiffers == true)
        #expect(try diveDetailContent(model).derived.gasSupplyStartPressureText == "200 bar")
        #expect(try diveDetailContent(model).derived.gasSupplyEndPressureText == "180 bar")
        #expect(try diveDetailContent(model).derived.meanTemperatureText == "18 °C")
        #expect(try diveDetailContent(model).importedData?.records.first?.deviceDurationText == "5:00")
    }
    @Test("AI-off dive keeps its gas supply but omits the pressure series and pressure rows")
    func aiOffDiveHasNoPressureSeries() async throws {
        let store = InMemoryGoodDiveStore()
        let imported = try diveUITestBundle(
            fingerprint: 0x6809,
            start: diveUITestReference,
            samples: [
                diveUITestSample(0, depthMetres: 0),
                diveUITestSample(20, depthMetres: 10),
                diveUITestSample(40, depthMetres: 0),
            ]
        )
        _ = try await store.upsertImportedBundle(imported.bundle)
        let model = DiveDetailViewModel(
            store: store,
            editingService: DiveEditingService(store: store),
            diveID: imported.diveID,
            displayUnitSystem: .metric,
            calendar: diveUITestCalendar(),
            locale: diveUITestLocale()
        )
        await model.reload()

        let content = try diveDetailContent(model)
        #expect(content.gasSupplies.count == 1)
        #expect(content.profile.pressure.isEmpty)
        #expect(content.derived.gasSupplyStartPressureText == nil)
        #expect(content.derived.gasSupplyEndPressureText == nil)
    }

    @Test("Manual dive without gas supply reports SCR unavailable reasons and no imported data")
    func unavailableSCRAndManualDive() async throws {
        let store = InMemoryGoodDiveStore()
        let dive = diveUITestDive(
            name: "Manual dive",
            startDateTime: LocalDateTime(storedWallClock: diveUITestDate(2026, 1, 15, 9, 0))
        )
        try await store.saveDive(dive)
        let service = DiveEditingService(store: store)
        let model = DiveDetailViewModel(
            store: store,
            editingService: service,
            diveID: dive.id,
            displayUnitSystem: .metric,
            calendar: diveUITestCalendar(),
            locale: diveUITestLocale()
        )
        await model.reload()

        #expect(try diveDetailContent(model).importedData == nil)
        #expect(try diveDetailContent(model).derived.deviceDurationText == nil)
        #expect(try diveDetailContent(model).derived.deviceDurationDiffers == false)
        #expect(try diveDetailContent(model).derived.scr.isAvailable == false)
        #expect(try diveDetailContent(model).derived.scr.valueText == nil)
        #expect(
            try diveDetailContent(model).derived.scr.unavailableReasons == [
                "No primary gas supply",
                "Missing pressure readings",
                "Missing in-water duration",
                "Missing depth data",
            ]
        )
        #expect(try diveDetailContent(model).profile.depthPoints.isEmpty)
        #expect(try diveDetailContent(model).splitCandidates.isEmpty)
        #expect(model.canSplit == false)
        #expect(model.canUndo == false)
    }
}
