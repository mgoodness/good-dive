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
        let teammate = Teammate(createdAt: diveUITestReference, name: "Alex")
        let label = Label(createdAt: diveUITestReference, name: "Training")
        let config = EquipmentConfiguration(
            id: UUID(),
            createdAt: diveUITestReference,
            name: "D12 drysuit"
        )
        try await store.saveDiveSite(site)
        try await store.saveTeammate(teammate)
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
            timeZone: diveUITestUTC(),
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
        draft.visibility = "15 m"
        draft.airTemperature = "25"
        draft.airTemperatureUnit = .celsius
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
        #expect(persisted.conditions.visibility == "15 m")
        #expect(persisted.conditions.airTemperature?.value == 25)
        #expect(persisted.entry == .shore)
        #expect(persisted.equipmentConfigurationID == config.id)
        #expect(persisted.logbookRevision == 3)
        #expect(model.logbook.name == "Edited dive")
        #expect(model.logbook.diveNumberText == "7")
        #expect(model.logbook.entryText == "Shore")
        #expect(model.logbook.equipmentName == "D12 drysuit")
        #expect(model.logbook.airTemperatureText == "25 °C")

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

    @Test("Logbook editor can create reusable site, teammate and label entities")
    func createMetadataEntities() async throws {
        let store = InMemoryGoodDiveStore()
        let dive = diveUITestDive(name: "Dive", startTime: diveUITestReference)
        try await store.saveDive(dive)
        let service = DiveEditingService(store: store)
        let model = DiveDetailViewModel(
            store: store,
            editingService: service,
            diveID: dive.id,
            calendar: diveUITestCalendar(),
            timeZone: diveUITestUTC(),
            locale: diveUITestLocale()
        )
        await model.reload()

        let site = await model.createSite(name: "New Site")
        #expect(site?.name == "New Site")
        let teammate = await model.createTeammate(name: "Sam")
        #expect(teammate?.name == "Sam")
        let label = await model.createLabel(name: "Deep")
        #expect(label?.name == "Deep")
        #expect(model.allSites.contains { $0.name == "New Site" })
        #expect(model.allTeammates.contains { $0.name == "Sam" })
        #expect(model.allLabels.contains { $0.name == "Deep" })
        #expect(model.errorMessage == nil)

        let duplicateLabel = await model.createLabel(name: "deep")
        #expect(duplicateLabel == nil)
        #expect(model.errorMessage != nil)
    }
}
