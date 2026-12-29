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

    @Test("people require a non-empty name and keep optional notes")
    func personValidation() async throws {
        let store = InMemoryGoodDiveStore()
        let service = MetadataService(store: store)

        await #expect(throws: MetadataValidationError.emptyName(entity: .person)) {
            _ = try await service.createPerson(name: "\n", id: makeID("11"), createdAt: referenceDate)
        }

        let person = try await service.createPerson(
            name: " Sam ",
            notes: "GUE-F",
            id: makeID("12"),
            createdAt: referenceDate
        )
        #expect(person.name == "Sam")
        #expect(person.notes == "GUE-F")
        #expect(try await store.person(id: person.id) == person)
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
        let person = try await service.createPerson(name: "Old mate", createdAt: referenceDate)
        let label = try await service.createLabel(name: "Old label", createdAt: referenceDate)

        let dive = Dive(
            id: makeID("31"),
            createdAt: referenceDate,
            startDateTime: LocalDateTime(storedWallClock: referenceDate),
            diveSiteID: site.id,
            teammateIDs: [person.id],
            labelIDs: [label.id]
        )
        try await store.saveDive(dive)

        let renamedSite = try await service.renameDiveSite(id: site.id, to: "New site")
        let renamedPerson = try await service.renamePerson(id: person.id, to: "New mate")
        let renamedLabel = try await service.renameLabel(id: label.id, to: "New label")

        #expect(renamedSite.name == "New site")
        #expect(renamedPerson.name == "New mate")
        #expect(renamedLabel.name == "New label")

        let stored = try await store.dive(id: dive.id)
        #expect(stored?.diveSiteID == site.id)
        #expect(stored?.teammateIDs == [person.id])
        #expect(stored?.labelIDs == [label.id])

        let display = try await service.displayName(for: stored!, dateFormatter: .utcTesting)
        #expect(display.value == "New site")
        #expect(display.source == .diveSite)
        #expect(try await store.diveSite(id: site.id)?.name == "New site")
        #expect(try await store.person(id: person.id)?.name == "New mate")
        #expect(try await store.label(id: label.id)?.name == "New label")
    }

    @Test("operators require a non-empty name and keep optional type, location and notes")
    func operatorValidation() async throws {
        let store = InMemoryGoodDiveStore()
        let service = MetadataService(store: store)

        await #expect(throws: MetadataValidationError.emptyName(entity: .operator)) {
            _ = try await service.createOperator(name: " \n ", id: makeID("51"), createdAt: referenceDate)
        }

        let shop = try await service.createOperator(
            name: "  Monterey Dive Shop ",
            type: .diveShop,
            location: "  Monterey, CA ",
            notes: "  Fills Nitrox ",
            id: makeID("52"),
            createdAt: referenceDate
        )
        #expect(shop.name == "Monterey Dive Shop")
        #expect(shop.type == .diveShop)
        #expect(shop.location == "Monterey, CA")
        #expect(shop.notes == "Fills Nitrox")
        #expect(try await store.operator(id: shop.id) == shop)

        // An operator whose type is unknown is valid; unset stays unset.
        let bare = try await service.createOperator(
            name: "Blue Water",
            id: makeID("53"),
            createdAt: referenceDate
        )
        #expect(bare.type == nil)
        #expect(bare.location == nil)
        #expect(bare.notes == nil)

        // Updating validates the name and normalises optional text.
        var edited = shop
        edited.name = "  Monterey Dive Company "
        edited.type = .liveaboard
        edited.location = "   "
        edited.notes = "Drysuit rentals"
        let updated = try await service.updateOperator(edited)
        #expect(updated.name == "Monterey Dive Company")
        #expect(updated.type == .liveaboard)
        #expect(updated.location == nil)
        #expect(updated.notes == "Drysuit rentals")
        #expect(try await store.operator(id: shop.id) == updated)

        var blank = shop
        blank.name = "  "
        await #expect(throws: MetadataValidationError.emptyName(entity: .operator)) {
            _ = try await service.updateOperator(blank)
        }
        await #expect(throws: MetadataValidationError.notFound(entity: .operator, id: makeID("FF"))) {
            _ = try await service.updateOperator(
                Operator(id: makeID("FF"), createdAt: referenceDate, name: "Missing")
            )
        }
        await #expect(throws: MetadataValidationError.notFound(entity: .operator, id: makeID("FF"))) {
            _ = try await service.renameOperator(id: makeID("FF"), to: "Missing")
        }

        let renamed = try await service.renameOperator(id: bare.id, to: "  Blue Water Divers ")
        #expect(renamed.name == "Blue Water Divers")
        #expect(renamed.type == nil)
        #expect(try await store.operator(id: bare.id)?.name == "Blue Water Divers")
    }

    @Test("deleting an operator removes only the record and never cascades")
    func deletingOperatorDoesNotCascade() async throws {
        let store = InMemoryGoodDiveStore()
        let service = MetadataService(store: store)
        let shop = try await service.createOperator(
            name: "Monterey Dive Shop",
            type: .diveShop,
            id: makeID("61"),
            createdAt: referenceDate
        )
        let keep = try await service.createOperator(name: "Blue Water", id: makeID("62"), createdAt: referenceDate)
        let dive = Dive(
            id: makeID("63"),
            createdAt: referenceDate,
            startDateTime: LocalDateTime(storedWallClock: referenceDate),
            logbookRevision: 3
        )
        try await store.saveDive(dive)

        try await service.deleteOperator(id: shop.id)
        #expect(try await store.operator(id: shop.id) == nil)
        #expect(try await store.allOperators() == [keep])
        #expect(try await store.dive(id: dive.id) == dive)

        // Deleting a missing operator is a no-op.
        try await service.deleteOperator(id: makeID("FE"))
        #expect(try await store.allOperators() == [keep])
    }

    @Test("deleting a person unlinks it from every dive's teammates and deleting a label removes it from all dives")
    func deletingCollectionsPropagates() async throws {
        let store = InMemoryGoodDiveStore()
        let service = MetadataService(store: store)
        let keepMate = try await service.createPerson(name: "Keep", id: makeID("41"), createdAt: referenceDate)
        let dropMate = try await service.createPerson(name: "Drop", id: makeID("42"), createdAt: referenceDate)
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

        try await service.deletePerson(id: dropMate.id)
        #expect(try await store.person(id: dropMate.id) == nil)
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
        try await service.deletePerson(id: makeID("FE"))
    }

    @Test("deleting a person unlinks them as Dive leader or Instructor, and renaming keeps the reference")
    func deletingPersonClearsLeadership() async throws {
        let store = InMemoryGoodDiveStore()
        let service = MetadataService(store: store)
        let leader = try await service.createPerson(name: "  Guide  ", id: makeID("71"), createdAt: referenceDate)
        let instructor = try await service.createPerson(name: "Coach", id: makeID("72"), createdAt: referenceDate)
        let bystander = try await service.createPerson(name: "Buddy", id: makeID("73"), createdAt: referenceDate)

        let ledDiveID = makeID("74")
        let taughtDiveID = makeID("75")
        let bystanderDiveID = makeID("76")
        try await store.saveDive(Dive(
            id: ledDiveID,
            createdAt: referenceDate,
            startDateTime: LocalDateTime(storedWallClock: referenceDate),
            teammateIDs: [leader.id, bystander.id],
            leadership: DiveLeadership(role: .diveLeader, personID: leader.id),
            ownRole: .student
        ))
        try await store.saveDive(Dive(
            id: taughtDiveID,
            createdAt: referenceDate,
            startDateTime: LocalDateTime(storedWallClock: referenceDate.addingTimeInterval(-60)),
            leadership: DiveLeadership(role: .instructor, personID: instructor.id)
        ))
        try await store.saveDive(Dive(
            id: bystanderDiveID,
            createdAt: referenceDate,
            startDateTime: LocalDateTime(storedWallClock: referenceDate.addingTimeInterval(-120)),
            teammateIDs: [leader.id]
        ))

        // Renaming a Person keeps every dive reference; dives resolve by stable UUID.
        _ = try await service.renamePerson(id: instructor.id, to: "  Coach Smith ")
        #expect(try await store.person(id: instructor.id)?.name == "Coach Smith")
        #expect(try await store.dive(id: taughtDiveID)?.leadership == DiveLeadership(role: .instructor, personID: instructor.id))

        // Deleting the Dive leader unlinks both the leadership and the teammate role,
        // bumping the revision once for the dive metadata change.
        try await service.deletePerson(id: leader.id)
        let led = try await store.dive(id: ledDiveID)
        #expect(led?.leadership == nil)
        #expect(led?.teammateIDs == [bystander.id])
        #expect(led?.logbookRevision == 1)
        // Own role is the diver's own part, never derived from leadership.
        #expect(led?.ownRole == .student)
        #expect(try await store.dive(id: bystanderDiveID)?.teammateIDs == [])
        #expect(try await store.dive(id: bystanderDiveID)?.logbookRevision == 1)

        // The Instructor is a separate Person and stays linked until deleted.
        #expect(try await store.dive(id: taughtDiveID)?.leadership?.personID == instructor.id)
        #expect(try await store.dive(id: taughtDiveID)?.logbookRevision == 0)
        try await service.deletePerson(id: instructor.id)
        #expect(try await store.dive(id: taughtDiveID)?.leadership == nil)
        #expect(try await store.dive(id: taughtDiveID)?.logbookRevision == 1)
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

        let bareMate = try await service.createPerson(
            name: "Mate",
            notes: "  ",
            id: makeID("61"),
            createdAt: referenceDate
        )
        #expect(bareMate.notes == nil)
        var mate = bareMate
        mate.name = " Sam "
        mate.notes = " GUE-F "
        let updatedMate = try await service.updatePerson(mate)
        #expect(updatedMate.name == "Sam")
        #expect(updatedMate.notes == "GUE-F")
        #expect(try await store.person(id: mate.id) == updatedMate)

        await #expect(throws: MetadataValidationError.emptyName(entity: .person)) {
            _ = try await service.updatePerson(Person(id: mate.id, createdAt: referenceDate, name: ""))
        }
        await #expect(throws: MetadataValidationError.notFound(entity: .person, id: makeID("F3"))) {
            _ = try await service.updatePerson(Person(id: makeID("F3"), createdAt: referenceDate, name: "Ghost"))
        }
        await #expect(throws: MetadataValidationError.notFound(entity: .person, id: makeID("F4"))) {
            _ = try await service.renamePerson(id: makeID("F4"), to: "Ghost")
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
