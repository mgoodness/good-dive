import Foundation
import Testing
import GoodDiveDomain

private let referenceDate = Date(timeIntervalSince1970: 1_800_000_000)

private func makeID(_ suffix: String) -> UUID {
    UUID(uuidString: "00000000-0000-0000-0000-0000000000\(suffix)")!
}

@Suite("Metadata entities: validation, uniqueness and propagation")
struct MetadataEntityTests {
    @Test("dive sites require a non-empty name and keep optional location and coordinates")
    func diveSiteValidation() async throws {
        let store = InMemoryGoodDiveStore()
        let service = MetadataService(store: store)

        await #expect(throws: MetadataValidationError.emptyName(entity: .diveSite)) {
            _ = try await service.createDiveSite(name: "   ", id: makeID("01"), createdAt: referenceDate)
        }

        let coordinates = GeoCoordinates(latitude: Decimal(string: "36.6094")!, longitude: Decimal(string: "-121.8830")!)
        let site = try await service.createDiveSite(
            name: "  Monterey Breakwater  ",
            location: "  Monterey, CA ",
            coordinates: coordinates,
            id: makeID("02"),
            createdAt: referenceDate
        )
        #expect(site.name == "Monterey Breakwater")
        #expect(site.location == "Monterey, CA")
        #expect(site.coordinates == coordinates)
        #expect(try await store.diveSite(id: site.id) == site)

        // A site without optional fields is valid.
        let bare = try await service.createDiveSite(name: "Blue Hole", id: makeID("03"), createdAt: referenceDate)
        #expect(bare.location == nil)
        #expect(bare.coordinates == nil)
    }

    @Test("teammates require a non-empty name and keep optional notes")
    func teammateValidation() async throws {
        let store = InMemoryGoodDiveStore()
        let service = MetadataService(store: store)

        await #expect(throws: MetadataValidationError.emptyName(entity: .teammate)) {
            _ = try await service.createTeammate(name: "\n", id: makeID("11"), createdAt: referenceDate)
        }

        let teammate = try await service.createTeammate(
            name: " Sam ",
            notes: "GUE-F",
            id: makeID("12"),
            createdAt: referenceDate
        )
        #expect(teammate.name == "Sam")
        #expect(teammate.notes == "GUE-F")
        #expect(try await store.teammate(id: teammate.id) == teammate)
    }

    @Test("labels are case-insensitively unique on create and rename")
    func labelCaseInsensitiveUniqueness() async throws {
        let store = InMemoryGoodDiveStore()
        let service = MetadataService(store: store)

        await #expect(throws: MetadataValidationError.emptyName(entity: .label)) {
            _ = try await service.createLabel(name: " ", id: makeID("21"), createdAt: referenceDate)
        }

        let deep = try await service.createLabel(name: "Deep", id: makeID("22"), createdAt: referenceDate)
        #expect(deep.name == "Deep")

        await #expect(throws: MetadataValidationError.duplicateLabelName("deep")) {
            _ = try await service.createLabel(name: "  deep ", id: makeID("23"), createdAt: referenceDate)
        }
        await #expect(throws: MetadataValidationError.duplicateLabelName("DEEP")) {
            _ = try await service.createLabel(name: "DEEP", id: makeID("24"), createdAt: referenceDate)
        }
        #expect(try await store.allLabels().count == 1)

        let nitrox = try await service.createLabel(name: "Nitrox", id: makeID("25"), createdAt: referenceDate)
        await #expect(throws: MetadataValidationError.duplicateLabelName("deep")) {
            _ = try await service.renameLabel(id: nitrox.id, to: "deep")
        }
        // Renaming a label to a case variant of its own name is allowed.
        let recased = try await service.renameLabel(id: deep.id, to: "deep")
        #expect(recased.name == "deep")
        let renamed = try await service.renameLabel(id: nitrox.id, to: "EAN32")
        #expect(renamed.name == "EAN32")
        #expect(try await store.label(id: nitrox.id)?.name == "EAN32")

        await #expect(throws: MetadataValidationError.notFound(entity: .label, id: makeID("FF"))) {
            _ = try await service.renameLabel(id: makeID("FF"), to: "Missing")
        }
    }

    @Test("renaming reusable entities updates every dive that references them")
    func renamePropagatesToDives() async throws {
        let store = InMemoryGoodDiveStore()
        let service = MetadataService(store: store)
        let site = try await service.createDiveSite(name: "Old site", createdAt: referenceDate)
        let teammate = try await service.createTeammate(name: "Old mate", createdAt: referenceDate)
        let label = try await service.createLabel(name: "Old label", createdAt: referenceDate)

        let dive = Dive(
            id: makeID("31"),
            createdAt: referenceDate,
            startDateTime: LocalDateTime(storedWallClock: referenceDate),
            diveSiteID: site.id,
            teammateIDs: [teammate.id],
            labelIDs: [label.id]
        )
        try await store.saveDive(dive)

        let renamedSite = try await service.renameDiveSite(id: site.id, to: "New site")
        let renamedTeammate = try await service.renameTeammate(id: teammate.id, to: "New mate")
        let renamedLabel = try await service.renameLabel(id: label.id, to: "New label")

        #expect(renamedSite.name == "New site")
        #expect(renamedTeammate.name == "New mate")
        #expect(renamedLabel.name == "New label")

        let stored = try await store.dive(id: dive.id)
        #expect(stored?.diveSiteID == site.id)
        #expect(stored?.teammateIDs == [teammate.id])
        #expect(stored?.labelIDs == [label.id])

        let display = try await service.displayName(for: stored!, dateFormatter: .utcTesting)
        #expect(display.value == "New site")
        #expect(display.source == .diveSite)
        #expect(try await store.diveSite(id: site.id)?.name == "New site")
        #expect(try await store.teammate(id: teammate.id)?.name == "New mate")
        #expect(try await store.label(id: label.id)?.name == "New label")
    }

    @Test("deleting a teammate unlinks it and deleting a label removes it from all dives")
    func deletingCollectionsPropagates() async throws {
        let store = InMemoryGoodDiveStore()
        let service = MetadataService(store: store)
        let keepMate = try await service.createTeammate(name: "Keep", id: makeID("41"), createdAt: referenceDate)
        let dropMate = try await service.createTeammate(name: "Drop", id: makeID("42"), createdAt: referenceDate)
        let keepLabel = try await service.createLabel(name: "Keep", id: makeID("43"), createdAt: referenceDate)
        let dropLabel = try await service.createLabel(name: "Drop", id: makeID("44"), createdAt: referenceDate)

        let visibleID = makeID("45")
        let tombstonedID = makeID("46")
        try await store.saveDive(Dive(
            id: visibleID,
            createdAt: referenceDate,
            startDateTime: LocalDateTime(storedWallClock: referenceDate),
            teammateIDs: [keepMate.id, dropMate.id],
            labelIDs: [keepLabel.id, dropLabel.id]
        ))
        try await store.saveDive(Dive(
            id: tombstonedID,
            createdAt: referenceDate,
            startDateTime: LocalDateTime(storedWallClock: referenceDate),
            teammateIDs: [dropMate.id],
            labelIDs: [dropLabel.id]
        ))
        try await store.saveTombstone(DiveTombstone(
            absorbedDiveID: tombstonedID,
            mergedIntoDiveID: visibleID,
            createdAt: referenceDate
        ))

        try await service.deleteTeammate(id: dropMate.id)
        #expect(try await store.teammate(id: dropMate.id) == nil)
        #expect(try await store.dive(id: visibleID)?.teammateIDs == [keepMate.id])
        #expect(try await store.dive(id: tombstonedID)?.teammateIDs == [])
        #expect(try await store.dive(id: visibleID)?.logbookRevision == 1)

        try await service.deleteLabel(id: dropLabel.id)
        #expect(try await store.label(id: dropLabel.id) == nil)
        #expect(try await store.dive(id: visibleID)?.labelIDs == [keepLabel.id])
        #expect(try await store.dive(id: tombstonedID)?.labelIDs == [])
        #expect(try await store.dive(id: visibleID)?.logbookRevision == 2)

        // Deleting a missing entity is a no-op.
        try await service.deleteLabel(id: makeID("FE"))
        try await service.deleteTeammate(id: makeID("FE"))
    }

    @Test("deleting a dive site unlinks it from every dive")
    func deletingSiteUnlinks() async throws {
        let store = InMemoryGoodDiveStore()
        let service = MetadataService(store: store)
        let site = try await service.createDiveSite(name: "Wreck", id: makeID("51"), createdAt: referenceDate)
        let otherSite = try await service.createDiveSite(name: "Reef", id: makeID("52"), createdAt: referenceDate)
        let diveID = makeID("53")
        let otherDiveID = makeID("54")
        try await store.saveDive(Dive(
            id: diveID,
            createdAt: referenceDate,
            startDateTime: LocalDateTime(storedWallClock: referenceDate),
            diveSiteID: site.id
        ))
        try await store.saveDive(Dive(
            id: otherDiveID,
            createdAt: referenceDate,
            startDateTime: LocalDateTime(storedWallClock: referenceDate.addingTimeInterval(-60)),
            diveSiteID: otherSite.id
        ))

        try await service.deleteDiveSite(id: site.id)
        #expect(try await store.diveSite(id: site.id) == nil)
        #expect(try await store.dive(id: diveID)?.diveSiteID == nil)
        #expect(try await store.dive(id: diveID)?.logbookRevision == 1)
        #expect(try await store.dive(id: otherDiveID)?.diveSiteID == otherSite.id)
        #expect(try await store.dive(id: otherDiveID)?.logbookRevision == 0)

        try await service.deleteDiveSite(id: makeID("FE"))
    }

    @Test("updates validate names, normalise optional fields and reject missing entities")
    func updatesAndMissingEntities() async throws {
        let store = InMemoryGoodDiveStore()
        let service = MetadataService(store: store)

        let bareSite = try await service.createDiveSite(
            name: "Site",
            location: "   ",
            id: makeID("60"),
            createdAt: referenceDate
        )
        #expect(bareSite.location == nil)
        var site = bareSite
        site.name = "  Renamed site "
        site.location = "  Cove  "
        let updatedSite = try await service.updateDiveSite(site)
        #expect(updatedSite.name == "Renamed site")
        #expect(updatedSite.location == "Cove")
        #expect(try await store.diveSite(id: site.id) == updatedSite)

        await #expect(throws: MetadataValidationError.emptyName(entity: .diveSite)) {
            _ = try await service.updateDiveSite(DiveSite(id: site.id, createdAt: referenceDate, name: " "))
        }
        await #expect(throws: MetadataValidationError.notFound(entity: .diveSite, id: makeID("F1"))) {
            _ = try await service.updateDiveSite(DiveSite(id: makeID("F1"), createdAt: referenceDate, name: "Ghost"))
        }
        await #expect(throws: MetadataValidationError.notFound(entity: .diveSite, id: makeID("F2"))) {
            _ = try await service.renameDiveSite(id: makeID("F2"), to: "Ghost")
        }

        let bareMate = try await service.createTeammate(
            name: "Mate",
            notes: "  ",
            id: makeID("61"),
            createdAt: referenceDate
        )
        #expect(bareMate.notes == nil)
        var mate = bareMate
        mate.name = " Sam "
        mate.notes = " GUE-F "
        let updatedMate = try await service.updateTeammate(mate)
        #expect(updatedMate.name == "Sam")
        #expect(updatedMate.notes == "GUE-F")
        #expect(try await store.teammate(id: mate.id) == updatedMate)

        await #expect(throws: MetadataValidationError.emptyName(entity: .teammate)) {
            _ = try await service.updateTeammate(Teammate(id: mate.id, createdAt: referenceDate, name: ""))
        }
        await #expect(throws: MetadataValidationError.notFound(entity: .teammate, id: makeID("F3"))) {
            _ = try await service.updateTeammate(Teammate(id: makeID("F3"), createdAt: referenceDate, name: "Ghost"))
        }
        await #expect(throws: MetadataValidationError.notFound(entity: .teammate, id: makeID("F4"))) {
            _ = try await service.renameTeammate(id: makeID("F4"), to: "Ghost")
        }

        let label = try await service.createLabel(name: "Deep", id: makeID("62"), createdAt: referenceDate)
        let otherLabel = try await service.createLabel(name: "Other", id: makeID("63"), createdAt: referenceDate)
        var labelEdit = label
        labelEdit.name = "  Deeper  "
        let updatedLabel = try await service.updateLabel(labelEdit)
        #expect(updatedLabel.name == "Deeper")
        #expect(try await store.label(id: label.id) == updatedLabel)

        await #expect(throws: MetadataValidationError.duplicateLabelName("other")) {
            var duplicate = updatedLabel
            duplicate.name = "other"
            _ = try await service.updateLabel(duplicate)
        }
        #expect(try await store.label(id: otherLabel.id)?.name == "Other")
        await #expect(throws: MetadataValidationError.emptyName(entity: .label)) {
            _ = try await service.updateLabel(Label(id: label.id, createdAt: referenceDate, name: " "))
        }
        await #expect(throws: MetadataValidationError.notFound(entity: .label, id: makeID("F5"))) {
            _ = try await service.updateLabel(Label(id: makeID("F5"), createdAt: referenceDate, name: "Ghost"))
        }
    }
}
