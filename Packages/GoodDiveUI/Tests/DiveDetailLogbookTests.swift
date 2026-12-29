import Foundation
import Testing
import GoodDiveDomain
@testable import GoodDiveUI

@Suite("Dive detail logbook editing")
@MainActor
struct DiveDetailLogbookTests {
    @Test("Saving logbook fields persists Good Dive-owned metadata and bumps logbookRevision")
    func saveLogbookFields() async throws {
        let store = InMemoryGoodDiveStore()
        let site = DiveSite(createdAt: diveUITestReference, name: "Blue Hole")
        let teammate = Person(createdAt: diveUITestReference, name: "Alex")
        let label = Label(createdAt: diveUITestReference, name: "Training")
        let config = EquipmentConfiguration(
            id: UUID(),
            createdAt: diveUITestReference,
            name: "D12 drysuit"
        )
        try await store.saveDiveSite(site)
        try await store.savePerson(teammate)
        try await store.saveLabel(label)
        try await store.saveEquipmentConfiguration(config)

        let start = diveUITestDate(2026, 1, 15, 10, 0)
        let imported = try diveUITestBundle(
            fingerprint: 0x4001,
            start: start,
            samples: [diveUITestSample(0, depthMetres: 10, pressure: 200)]
        )
        var dive = imported.dive
        dive.name = "Original"
        dive.diveSiteID = site.id
        dive.teammateIDs = [teammate.id]
        dive.labelIDs = [label.id]
        dive.logbookRevision = 2
        var bundle = imported.bundle
        bundle.dive = dive
        _ = try await store.upsertImportedBundle(bundle)

        let service = DiveEditingService(store: store)
        let model = DiveDetailViewModel(
            store: store,
            editingService: service,
            diveID: imported.diveID,
            calendar: diveUITestCalendar(),
            locale: diveUITestLocale()
        )
        await model.reload()

        var draft = model.logbookDraft
        #expect(draft.name == "Original")
        #expect(draft.diveSiteID == site.id)
        #expect(draft.teammateIDs == [teammate.id])
        #expect(draft.labelIDs == [label.id])

        draft.name = "Edited dive"
        draft.diveNumber = "7"
        draft.notes = "  Updated notes  "
        draft.weather = "Cloudy"
        draft.visibility = "15"
        draft.airTemperature = "25"
        draft.entry = .shore
        draft.equipmentConfigurationID = config.id
        draft.teammateIDs.insert(teammate.id)
        draft.labelIDs.insert(label.id)

        let saved = await model.saveLogbook(draft)
        #expect(saved == true)
        #expect(model.errorMessage == nil)
        let persisted = try #require(try await store.dive(id: imported.diveID))
        #expect(persisted.name == "Edited dive")
        #expect(persisted.diveNumber == 7)
        #expect(persisted.notes == "Updated notes")
        #expect(persisted.conditions.weather == "Cloudy")
        #expect(persisted.conditions.visibility == UnitConversion.depth(15, in: .metres))
        #expect(persisted.conditions.airTemperature == Temperature(centidegreesCelsius: 2_500))
        #expect(persisted.entry == .shore)
        #expect(persisted.equipmentConfigurationID == config.id)
        #expect(persisted.logbookRevision == 3)
        #expect(try diveDetailContent(model).logbook.name == "Edited dive")
        #expect(try diveDetailContent(model).logbook.diveNumberText == "7")
        #expect(try diveDetailContent(model).logbook.entryText == "Shore")
        #expect(try diveDetailContent(model).logbook.equipmentName == "D12 drysuit")
        #expect(try diveDetailContent(model).logbook.airTemperatureText == "25 °C")

        // Saving an unchanged draft does not bump the revision again.
        let unchanged = await model.saveLogbook(model.logbookDraft)
        #expect(unchanged == true)
        #expect(try await store.dive(id: imported.diveID)?.logbookRevision == 3)

        // Invalid numbers are rejected without writing.
        var invalid = model.logbookDraft
        invalid.diveNumber = "not a number"
        let badNumber = await model.saveLogbook(invalid)
        #expect(badNumber == false)
        #expect(model.errorMessage != nil)
        #expect(try await store.dive(id: imported.diveID)?.logbookRevision == 3)

        invalid = model.logbookDraft
        invalid.airTemperature = "hot"
        let badTemperature = await model.saveLogbook(invalid)
        #expect(badTemperature == false)
        #expect(model.errorMessage != nil)
    }

    @Test(
        "Air temperature follows the Display unit for input and output and stores canonical only",
        arguments: [(UnitSystem.metric, "25", "25 °C"), (UnitSystem.imperial, "77", "77 °F")])
    func airTemperatureFollowsDisplayUnit(
        system: UnitSystem,
        input: String,
        expectedText: String
    ) async throws {
        let store = InMemoryGoodDiveStore()
        let imported = try diveUITestBundle(
            fingerprint: 0x5501,
            start: diveUITestReference,
            samples: [diveUITestSample(0, depthMetres: 10, pressure: 200)]
        )
        _ = try await store.upsertImportedBundle(imported.bundle)
        let model = DiveDetailViewModel(
            store: store,
            editingService: DiveEditingService(store: store),
            diveID: imported.diveID,
            displayUnitSystem: system,
            calendar: diveUITestCalendar(),
            locale: diveUITestLocale(),
            now: { diveUITestReference }
        )
        await model.reload()

        var draft = model.logbookDraft
        draft.airTemperature = input
        #expect(await model.saveLogbook(draft) == true)

        let persisted = try #require(try await store.dive(id: imported.diveID))
        #expect(persisted.conditions.airTemperature == Temperature(centidegreesCelsius: 2_500))
        #expect(try diveDetailContent(model).logbook.airTemperatureText == expectedText)
        #expect(model.logbookDraft.airTemperature == input)

        // Switching the preference converts the display; the stored value stays.
        let other: UnitSystem = system == .metric ? .imperial : .metric
        model.displayUnitSystem = other
        let after = try #require(try await store.dive(id: imported.diveID))
        #expect(after.conditions.airTemperature == Temperature(centidegreesCelsius: 2_500))
        let relabelled = other == .metric ? "25" : "77"
        #expect(model.logbookDraft.airTemperature == relabelled)
    }

    @Test("Imperial pressure overrides round-trip through the logbook draft without canonical drift")
    func pressureRoundTripImperial() async throws {
        let store = InMemoryGoodDiveStore()
        let imported = try diveUITestBundle(
            fingerprint: 0x5401,
            start: diveUITestReference,
            samples: [
                diveUITestSample(0, depthMetres: 10, pressure: 200),
                diveUITestSample(600, depthMetres: 10, pressure: 150),
            ]
        )
        _ = try await store.upsertImportedBundle(imported.bundle)
        let model = DiveDetailViewModel(
            store: store,
            editingService: DiveEditingService(store: store),
            diveID: imported.diveID,
            displayUnitSystem: .imperial,
            calendar: diveUITestCalendar(),
            locale: diveUITestLocale(),
            now: { diveUITestReference }
        )
        await model.reload()

        var draft = model.logbookDraft
        draft.startPressureText = "3100"
        draft.endPressureText = "200"
        #expect(await model.saveLogbook(draft))

        let expectedStart = UnitConversion.pressure(3100, in: .psi)
        let expectedEnd = UnitConversion.pressure(200, in: .psi)
        let firstOverrides = try await store.overrides(targetID: imported.diveID)
        let firstStart = try #require(
            firstOverrides.last {
                OverrideFieldKey.startPressure.aliases.contains($0.fieldKey)
            })
        let firstEnd = try #require(
            firstOverrides.last {
                OverrideFieldKey.endPressure.aliases.contains($0.fieldKey)
            })
        #expect(firstStart.value == .pressure(expectedStart))
        #expect(firstEnd.value == .pressure(expectedEnd))

        let reopened = model.logbookDraft
        #expect(reopened.startPressureText == "3100")
        #expect(reopened.endPressureText == "200")
        #expect(await model.saveLogbook(reopened))

        let resaved = try await store.overrides(targetID: imported.diveID)
        let resavedStart = try #require(
            resaved.last {
                OverrideFieldKey.startPressure.aliases.contains($0.fieldKey)
            })
        let resavedEnd = try #require(
            resaved.last {
                OverrideFieldKey.endPressure.aliases.contains($0.fieldKey)
            })
        #expect(resavedStart.id == firstStart.id)
        #expect(resavedEnd.id == firstEnd.id)
        #expect(resavedStart.value == .pressure(expectedStart))
        #expect(resavedEnd.value == .pressure(expectedEnd))
    }

    @Test("Bar pressure overrides round-trip through the logbook draft without canonical drift")
    func pressureRoundTripBar() async throws {
        let store = InMemoryGoodDiveStore()
        let dive = diveUITestDive(
            name: "Metric dive", startDateTime: LocalDateTime(storedWallClock: diveUITestReference))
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

        var draft = model.logbookDraft
        draft.startPressureText = "200.1"
        draft.endPressureText = "50"
        #expect(await model.saveLogbook(draft))

        let reopened = model.logbookDraft
        #expect(reopened.startPressureText == "200.1")
        #expect(reopened.endPressureText == "50")
        #expect(await model.saveLogbook(reopened))

        let overrides = try await store.overrides(targetID: dive.id)
        let start = try #require(
            overrides.last {
                OverrideFieldKey.startPressure.aliases.contains($0.fieldKey)
            })
        let end = try #require(
            overrides.last {
                OverrideFieldKey.endPressure.aliases.contains($0.fieldKey)
            })
        #expect(start.value == .pressure(UnitConversion.pressure(Decimal(string: "200.1")!, in: .bar)))
        #expect(end.value == .pressure(UnitConversion.pressure(50, in: .bar)))
    }

    @Test("Imperial average depth overrides round-trip through the logbook draft without canonical drift")
    func averageDepthRoundTripImperial() async throws {
        let store = InMemoryGoodDiveStore()
        let dive = diveUITestDive(
            name: "Imperial dive", startDateTime: LocalDateTime(storedWallClock: diveUITestReference))
        try await store.saveDive(dive)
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

        var draft = model.logbookDraft
        draft.averageDepthText = "33"
        #expect(await model.saveLogbook(draft))

        let expectedDepth = UnitConversion.depth(33, in: .feet)
        let reopened = model.logbookDraft
        #expect(reopened.averageDepthText == "33")
        #expect(await model.saveLogbook(reopened))

        let overrides = try await store.overrides(targetID: dive.id)
        let depth = try #require(
            overrides.last {
                OverrideFieldKey.averageDepth.aliases.contains($0.fieldKey)
            })
        #expect(depth.value == .depth(expectedDepth))
    }

    @Test("Re-saving an untouched pressure override preserves its canonical value across display units")
    func pressureRoundTripPreservesCanonicalAcrossUnits() async throws {
        let store = InMemoryGoodDiveStore()
        let dive = diveUITestDive(
            name: "Metric dive", startDateTime: LocalDateTime(storedWallClock: diveUITestReference))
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

        var draft = model.logbookDraft
        draft.startPressureText = "200.25"
        #expect(await model.saveLogbook(draft))
        let canonical = Pressure(millibars: 200_250)

        model.displayUnitSystem = .imperial
        await model.reload()
        let reopened = model.logbookDraft
        #expect(reopened.startPressureText == "2904")
        #expect(await model.saveLogbook(reopened))

        let overrides = try await store.overrides(targetID: dive.id)
        let start = try #require(
            overrides.last {
                OverrideFieldKey.startPressure.aliases.contains($0.fieldKey)
            })
        #expect(start.value == .pressure(canonical))
    }

    @Test("Logbook draft prefills derived duration and average depth for an imported dive without overrides")
    func draftPrefillsDerivedDurationAndAverageDepth() async throws {
        let store = InMemoryGoodDiveStore()
        let imported = try diveUITestBundle(
            fingerprint: 0x5402,
            start: diveUITestReference,
            samples: [
                diveUITestSample(0, depthMetres: 10),
                diveUITestSample(600, depthMetres: 10),
            ]
        )
        _ = try await store.upsertImportedBundle(imported.bundle)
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

        let draft = model.logbookDraft
        #expect(draft.durationText == "10:00")
        #expect(draft.averageDepthText == "10")
        #expect(draft.startPressureText == "")
        #expect(draft.endPressureText == "")
        #expect(try await store.overrides(targetID: imported.diveID).isEmpty)
    }

    @Test("Editing derived prefills to the same canonical value creates no Override")
    func equivalentDerivedTextCreatesNoOverride() async throws {
        let store = InMemoryGoodDiveStore()
        let imported = try diveUITestBundle(
            fingerprint: 0x5403,
            start: diveUITestReference,
            samples: [
                diveUITestSample(0, depthMetres: 10),
                diveUITestSample(600, depthMetres: 10),
            ]
        )
        _ = try await store.upsertImportedBundle(imported.bundle)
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

        var draft = model.logbookDraft
        draft.notes = "Notes only"
        draft.durationText = "600"
        draft.averageDepthText = "10.0"
        #expect(await model.saveLogbook(draft))
        #expect(try await store.overrides(targetID: imported.diveID).isEmpty)
        #expect(try await store.dive(id: imported.diveID)?.notes == "Notes only")
        #expect(model.logbookDraft.durationText == "10:00")
        #expect(model.logbookDraft.averageDepthText == "10")
    }

    @Test("Saving a notes-only logbook edit creates no Overrides for prefilled derived values")
    func notesOnlySaveCreatesNoOverrides() async throws {
        let store = InMemoryGoodDiveStore()
        let imported = try diveUITestBundle(
            fingerprint: 0x5404,
            start: diveUITestReference,
            samples: [
                diveUITestSample(0, depthMetres: 10, pressure: 200),
                diveUITestSample(600, depthMetres: 10, pressure: 150),
            ]
        )
        _ = try await store.upsertImportedBundle(imported.bundle)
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

        var draft = model.logbookDraft
        #expect(draft.durationText == "10:00")
        #expect(draft.averageDepthText == "10")
        draft.notes = "Only notes changed"
        #expect(await model.saveLogbook(draft))
        #expect(model.errorMessage == nil)
        #expect(try await store.overrides(targetID: imported.diveID).isEmpty)
        let persisted = try #require(try await store.dive(id: imported.diveID))
        #expect(persisted.notes == "Only notes changed")
        #expect(persisted.logbookRevision == 1)
        #expect(model.logbookDraft.durationText == "10:00")
        #expect(model.logbookDraft.averageDepthText == "10")
    }

    @Test("Editing one prefilled field creates only that Override")
    func editingOnePrefilledFieldCreatesOnlyThatOverride() async throws {
        let store = InMemoryGoodDiveStore()
        let imported = try diveUITestBundle(
            fingerprint: 0x5405,
            start: diveUITestReference,
            samples: [
                diveUITestSample(0, depthMetres: 10),
                diveUITestSample(600, depthMetres: 10),
            ]
        )
        _ = try await store.upsertImportedBundle(imported.bundle)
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

        var draft = model.logbookDraft
        draft.averageDepthText = "12"
        #expect(await model.saveLogbook(draft))
        let overrides = try await store.overrides(targetID: imported.diveID)
        #expect(overrides.count == 1)
        #expect(overrides.first?.fieldKey == OverrideFieldKey.averageDepth.rawValue)
        #expect(overrides.first?.value == .depth(UnitConversion.depth(12, in: .metres)))
        #expect(model.logbookDraft.averageDepthText == "12")
        #expect(model.logbookDraft.durationText == "10:00")
    }

    @Test("Clearing an Override removes it and reverts to the derived value")
    func clearingOverrideRevertsToDerived() async throws {
        let store = InMemoryGoodDiveStore()
        let imported = try diveUITestBundle(
            fingerprint: 0x5406,
            start: diveUITestReference,
            samples: [
                diveUITestSample(0, depthMetres: 10, pressure: 200),
                diveUITestSample(600, depthMetres: 10, pressure: 150),
            ]
        )
        _ = try await store.upsertImportedBundle(imported.bundle)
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

        var draft = model.logbookDraft
        draft.durationText = "12:00"
        draft.averageDepthText = "12"
        draft.startPressureText = "190"
        #expect(await model.saveLogbook(draft))
        #expect(try await store.overrides(targetID: imported.diveID).count == 3)
        #expect(model.logbookDraft.durationText == "12:00")
        #expect(model.logbookDraft.averageDepthText == "12")
        #expect(model.logbookDraft.startPressureText == "190")

        var cleared = model.logbookDraft
        cleared.averageDepthText = ""
        cleared.startPressureText = ""
        #expect(await model.saveLogbook(cleared))
        let remaining = try await store.overrides(targetID: imported.diveID)
        #expect(Set(remaining.map(\.fieldKey)) == [OverrideFieldKey.duration.rawValue])
        #expect(model.logbookDraft.durationText == "12:00")
        #expect(model.logbookDraft.averageDepthText == "10")
        #expect(model.logbookDraft.startPressureText == "")
    }

    @Test("An existing Override displays its value and round-trips unchanged")
    func existingOverrideRoundTrips() async throws {
        let store = InMemoryGoodDiveStore()
        let imported = try diveUITestBundle(
            fingerprint: 0x5407,
            start: diveUITestReference,
            samples: [
                diveUITestSample(0, depthMetres: 10),
                diveUITestSample(600, depthMetres: 10),
            ]
        )
        _ = try await store.upsertImportedBundle(imported.bundle)
        try await store.saveOverride(
            Override(
                targetID: imported.diveID,
                fieldKey: OverrideFieldKey.duration.rawValue,
                value: .duration(DeviceDuration(seconds: 720)),
                source: .userEntered,
                recordedAt: diveUITestReference
            )
        )
        try await store.saveOverride(
            Override(
                targetID: imported.diveID,
                fieldKey: OverrideFieldKey.averageDepth.rawValue,
                value: .depth(Depth(millimetres: 12_000)),
                source: .userEntered,
                recordedAt: diveUITestReference
            )
        )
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

        let draft = model.logbookDraft
        #expect(draft.durationText == "12:00")
        #expect(draft.averageDepthText == "12")
        let before = try await store.overrides(targetID: imported.diveID)
        #expect(await model.saveLogbook(draft))
        let after = try await store.overrides(targetID: imported.diveID)
        #expect(Set(after.map(\.id)) == Set(before.map(\.id)))
        #expect(model.logbookDraft.durationText == "12:00")
        #expect(model.logbookDraft.averageDepthText == "12")
    }

    @Test("Logbook draft falls back to device duration and imported average depth when samples are absent")
    func draftPrefillsDeviceDurationFallback() async throws {
        let store = InMemoryGoodDiveStore()
        let imported = try diveUITestBundle(
            fingerprint: 0x5408,
            start: diveUITestReference,
            samples: [],
            deviceDuration: 600
        )
        var record = imported.bundle.sourceRecord
        record.deviceAverageDepth = Depth(millimetres: 15_000)
        var bundle = imported.bundle
        bundle.sourceRecord = record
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

        let draft = model.logbookDraft
        #expect(draft.durationText == "10:00")
        #expect(draft.averageDepthText == "15")
    }

    @Test("saveLogbook rejects partial numeric parses with the same strict messages as the form")
    func saveLogbookRejectsPartialNumericParses() async throws {
        let store = InMemoryGoodDiveStore()
        let dive = diveUITestDive(
            name: "Strict dive", startDateTime: LocalDateTime(storedWallClock: diveUITestReference))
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

        var draft = model.logbookDraft
        draft.airTemperature = "25C"
        #expect(await model.saveLogbook(draft) == false)
        #expect(model.errorMessage == "Air temperature must be a number")

        draft = model.logbookDraft
        draft.startPressureText = "200bar"
        #expect(await model.saveLogbook(draft) == false)
        #expect(model.errorMessage == "Start pressure must be a positive number")

        draft = model.logbookDraft
        draft.durationText = "10:10abc"
        #expect(await model.saveLogbook(draft) == false)
        #expect(model.errorMessage == "Duration must be mm:ss or seconds")
        #expect(try await store.overrides(targetID: dive.id).isEmpty)
    }

    @Test("Logbook editor can create reusable site, person and label entities")
    func createMetadataEntities() async throws {
        let store = InMemoryGoodDiveStore()
        let dive = diveUITestDive(name: "Dive", startDateTime: LocalDateTime(storedWallClock: diveUITestReference))
        try await store.saveDive(dive)
        let service = DiveEditingService(store: store)
        let model = DiveDetailViewModel(
            store: store,
            editingService: service,
            diveID: dive.id,
            calendar: diveUITestCalendar(),
            locale: diveUITestLocale()
        )
        await model.reload()

        let site = await model.createSite(name: "New Site")
        #expect(site?.name == "New Site")
        let person = await model.createPerson(name: "Sam")
        #expect(person?.name == "Sam")
        let label = await model.createLabel(name: "Deep")
        #expect(label?.name == "Deep")
        #expect(model.allSites.contains { $0.name == "New Site" })
        #expect(model.allPeople.contains { $0.name == "Sam" })
        #expect(model.allLabels.contains { $0.name == "Deep" })
        #expect(model.errorMessage == nil)

        let duplicateLabel = await model.createLabel(name: "deep")
        #expect(duplicateLabel == nil)
        #expect(model.errorMessage != nil)
    }

    @Test("Logbook editor links a Dive to one Trip, changes it, and clears it")
    func saveTripLink() async throws {
        let store = InMemoryGoodDiveStore()
        let first = Trip(
            createdAt: diveUITestReference,
            name: "Baja 2026",
            startDay: LocalDate(year: 2026, month: 1, day: 15),
            endDay: LocalDate(year: 2026, month: 1, day: 22)
        )
        let second = Trip(createdAt: diveUITestReference, name: "Red Sea")
        try await store.saveTrip(first)
        try await store.saveTrip(second)
        let dive = diveUITestDive(name: "Dive", startDateTime: LocalDateTime(storedWallClock: diveUITestReference))
        try await store.saveDive(dive)
        let model = DiveDetailViewModel(
            store: store,
            editingService: DiveEditingService(store: store),
            diveID: dive.id,
            calendar: diveUITestCalendar(),
            locale: diveUITestLocale()
        )
        await model.reload()

        #expect(model.logbookDraft.tripID == nil)
        #expect(model.allTrips.map(\.name) == ["Baja 2026", "Red Sea"])
        #expect(try diveDetailContent(model).logbook.tripName == nil)

        var draft = model.logbookDraft
        draft.tripID = first.id
        #expect(await model.saveLogbook(draft) == true)
        #expect(try await store.dive(id: dive.id)?.tripID == first.id)
        #expect(try await store.dive(id: dive.id)?.logbookRevision == 1)
        #expect(model.logbookDraft.tripID == first.id)
        #expect(try diveDetailContent(model).logbook.tripName == "Baja 2026")

        // Changing the link keeps the Dive on exactly one Trip.
        draft = model.logbookDraft
        draft.tripID = second.id
        #expect(await model.saveLogbook(draft) == true)
        #expect(try await store.dive(id: dive.id)?.tripID == second.id)
        #expect(try await store.dive(id: dive.id)?.logbookRevision == 2)
        #expect(try diveDetailContent(model).logbook.tripName == "Red Sea")

        // Clearing the link works and bumps the revision again.
        draft = model.logbookDraft
        draft.tripID = nil
        #expect(await model.saveLogbook(draft) == true)
        #expect(try await store.dive(id: dive.id)?.tripID == nil)
        #expect(try await store.dive(id: dive.id)?.logbookRevision == 3)
        #expect(try diveDetailContent(model).logbook.tripName == nil)
    }

    @Test("Logbook editor can create a Trip inline")
    func createTripInline() async throws {
        let store = InMemoryGoodDiveStore()
        let dive = diveUITestDive(name: "Dive", startDateTime: LocalDateTime(storedWallClock: diveUITestReference))
        try await store.saveDive(dive)
        let model = DiveDetailViewModel(
            store: store,
            editingService: DiveEditingService(store: store),
            diveID: dive.id,
            calendar: diveUITestCalendar(),
            locale: diveUITestLocale()
        )
        await model.reload()

        let trip = await model.createTrip(name: "  Baja 2026 ")
        #expect(trip?.name == "Baja 2026")
        #expect(model.allTrips.contains { $0.name == "Baja 2026" })
        #expect(model.errorMessage == nil)

        let blank = await model.createTrip(name: "   ")
        #expect(blank == nil)
        #expect(model.errorMessage != nil)
    }

    @Test("Logbook editor sets a Dive Operator override, shows provenance, and clears it back to the Trip's Operator")
    func saveOperatorOverride() async throws {
        let store = InMemoryGoodDiveStore()
        let tripOperator = Operator(createdAt: diveUITestReference, name: "Sea of Cortez Divers")
        let operatorRecord = Operator(createdAt: diveUITestReference, name: "Cabo Day Boats")
        try await store.saveOperator(tripOperator)
        try await store.saveOperator(operatorRecord)
        let trip = Trip(createdAt: diveUITestReference, name: "Baja 2026", operatorID: tripOperator.id)
        try await store.saveTrip(trip)
        let dive = diveUITestDive(name: "Dive", startDateTime: LocalDateTime(storedWallClock: diveUITestReference))
        try await store.saveDive(dive)
        let model = DiveDetailViewModel(
            store: store,
            editingService: DiveEditingService(store: store),
            diveID: dive.id,
            calendar: diveUITestCalendar(),
            locale: diveUITestLocale()
        )
        await model.reload()

        #expect(model.logbookDraft.operatorOverrideID == nil)
        #expect(model.allOperators.map(\.name) == ["Cabo Day Boats", "Sea of Cortez Divers"])

        // Link the Trip: the Dive inherits its Operator without owning a copy.
        var draft = model.logbookDraft
        draft.tripID = trip.id
        #expect(await model.saveLogbook(draft) == true)
        #expect(try await store.dive(id: dive.id)?.operatorOverrideID == nil)
        var logbook = try diveDetailContent(model).logbook
        #expect(logbook.operatorName == "Sea of Cortez Divers")
        #expect(!logbook.operatorIsOverridden)
        #expect(logbook.operatorSourceText == "Inherited from Baja 2026")

        // Set an explicit override on the Dive.
        draft = model.logbookDraft
        draft.operatorOverrideID = operatorRecord.id
        #expect(await model.saveLogbook(draft) == true)
        #expect(try await store.dive(id: dive.id)?.operatorOverrideID == operatorRecord.id)
        logbook = try diveDetailContent(model).logbook
        #expect(logbook.operatorName == "Cabo Day Boats")
        #expect(logbook.operatorIsOverridden)
        #expect(logbook.operatorSourceText == "Override · inherited Sea of Cortez Divers suppressed")

        // Clearing the override restores the inherited value.
        draft = model.logbookDraft
        draft.operatorOverrideID = nil
        #expect(await model.saveLogbook(draft) == true)
        #expect(try await store.dive(id: dive.id)?.operatorOverrideID == nil)
        logbook = try diveDetailContent(model).logbook
        #expect(logbook.operatorName == "Sea of Cortez Divers")
        #expect(!logbook.operatorIsOverridden)

        // The detail's clear-override action removes an override directly.
        draft = model.logbookDraft
        draft.operatorOverrideID = operatorRecord.id
        #expect(await model.saveLogbook(draft) == true)
        #expect(await model.clearOperatorOverride() == true)
        #expect(try await store.dive(id: dive.id)?.operatorOverrideID == nil)
        #expect(try diveDetailContent(model).logbook.operatorIsOverridden == false)
    }

    @Test("an ungrouped Dive with no override shows no Operator and no provenance")
    func noOperatorShowsNothing() async throws {
        let store = InMemoryGoodDiveStore()
        let dive = diveUITestDive(name: "Dive", startDateTime: LocalDateTime(storedWallClock: diveUITestReference))
        try await store.saveDive(dive)
        let model = DiveDetailViewModel(
            store: store,
            editingService: DiveEditingService(store: store),
            diveID: dive.id,
            calendar: diveUITestCalendar(),
            locale: diveUITestLocale()
        )
        await model.reload()

        let logbook = try diveDetailContent(model).logbook
        #expect(logbook.operatorName == nil)
        #expect(!logbook.operatorIsOverridden)
        #expect(logbook.operatorSourceText == nil)
    }

    @Test(
        "Visibility follows the Display unit for input and output and stores canonical only",
        arguments: [(UnitSystem.metric, "15", "15 m"), (UnitSystem.imperial, "50", "50 ft")])
    func visibilityFollowsDisplayUnit(
        system: UnitSystem,
        input: String,
        expectedText: String
    ) async throws {
        let store = InMemoryGoodDiveStore()
        let imported = try diveUITestBundle(
            fingerprint: 0x5502,
            start: diveUITestReference,
            samples: [diveUITestSample(0, depthMetres: 10, pressure: 200)]
        )
        _ = try await store.upsertImportedBundle(imported.bundle)
        let model = DiveDetailViewModel(
            store: store,
            editingService: DiveEditingService(store: store),
            diveID: imported.diveID,
            displayUnitSystem: system,
            calendar: diveUITestCalendar(),
            locale: diveUITestLocale(),
            now: { diveUITestReference }
        )
        await model.reload()

        var draft = model.logbookDraft
        draft.visibility = input
        #expect(await model.saveLogbook(draft) == true)

        let persisted = try #require(try await store.dive(id: imported.diveID))
        let expected = UnitConversion.depth(Decimal(string: input)!, in: system.depthUnit)
        #expect(persisted.conditions.visibility == expected)
        #expect(try diveDetailContent(model).logbook.visibilityText == expectedText)
        #expect(model.logbookDraft.visibility == input)
    }

    @Test("Changing the Display unit re-renders visibility and leaves the stored value unchanged")
    func visibilityRerendersInOtherUnit() async throws {
        let store = InMemoryGoodDiveStore()
        let imported = try diveUITestBundle(
            fingerprint: 0x5503,
            start: diveUITestReference,
            samples: [diveUITestSample(0, depthMetres: 10, pressure: 200)]
        )
        var dive = imported.dive
        dive.conditions = DiveConditions(visibility: Depth(millimetres: 15_240))
        var bundle = imported.bundle
        bundle.dive = dive
        _ = try await store.upsertImportedBundle(bundle)

        for (system, text, draftText) in [(UnitSystem.metric, "15.2 m", "15.2"), (.imperial, "50 ft", "50")] {
            let model = DiveDetailViewModel(
                store: store,
                editingService: DiveEditingService(store: store),
                diveID: imported.diveID,
                displayUnitSystem: system,
                calendar: diveUITestCalendar(),
                locale: diveUITestLocale(),
                now: { diveUITestReference }
            )
            await model.reload()
            #expect(try diveDetailContent(model).logbook.visibilityText == text)
            #expect(model.logbookDraft.visibility == draftText)
        }
        let stored = try #require(try await store.dive(id: imported.diveID))
        #expect(stored.conditions.visibility == Depth(millimetres: 15_240))
    }

    @Test("Non-numeric visibility is rejected without writing")
    func invalidVisibilityRejected() async throws {
        let store = InMemoryGoodDiveStore()
        let imported = try diveUITestBundle(
            fingerprint: 0x5504,
            start: diveUITestReference,
            samples: [diveUITestSample(0, depthMetres: 10, pressure: 200)]
        )
        _ = try await store.upsertImportedBundle(imported.bundle)
        let model = DiveDetailViewModel(
            store: store,
            editingService: DiveEditingService(store: store),
            diveID: imported.diveID,
            calendar: diveUITestCalendar(),
            locale: diveUITestLocale(),
            now: { diveUITestReference }
        )
        await model.reload()
        var draft = model.logbookDraft
        draft.visibility = "clear"
        #expect(await model.saveLogbook(draft) == false)
        #expect(model.errorMessage != nil)
        #expect(try await store.dive(id: imported.diveID)?.conditions.visibility == nil)
    }
}
