import Foundation
import Testing
import GoodDiveDomain

private let referenceDate = Date(timeIntervalSince1970: 1_800_000_000)

private func makeID(_ suffix: String) -> UUID {
    UUID(uuidString: "00000000-0000-0000-0000-0000000000\(suffix)")!
}

@Suite("Trips: validation, references and unlink-only delete")
struct TripTests {
    @Test("trips require a trimmed name and keep optional dates, operator, location and notes")
    func tripValidation() async throws {
        let store = InMemoryGoodDiveStore()
        let service = MetadataService(store: store)

        await #expect(throws: MetadataValidationError.emptyName(entity: .trip)) {
            _ = try await service.createTrip(name: "  ", id: makeID("01"), createdAt: referenceDate)
        }

        let shop = try await service.createOperator(
            name: "Sea of Cortez Divers",
            id: makeID("02"),
            createdAt: referenceDate
        )
        let start = LocalDate(year: 2026, month: 1, day: 15)
        let end = LocalDate(year: 2026, month: 1, day: 22)
        let trip = try await service.createTrip(
            name: "  Baja 2026 ",
            startDay: start,
            endDay: end,
            operatorID: shop.id,
            location: "  Sea of Cortez ",
            notes: "  Liveaboard week ",
            id: makeID("03"),
            createdAt: referenceDate
        )
        #expect(trip.name == "Baja 2026")
        #expect(trip.startDay == start)
        #expect(trip.endDay == end)
        #expect(trip.operatorID == shop.id)
        #expect(trip.location == "Sea of Cortez")
        #expect(trip.notes == "Liveaboard week")
        #expect(try await store.trip(id: trip.id) == trip)

        // A trip with only a name is valid: every other field is optional.
        let bare = try await service.createTrip(name: "Weekend", id: makeID("04"), createdAt: referenceDate)
        #expect(bare.startDay == nil)
        #expect(bare.endDay == nil)
        #expect(bare.operatorID == nil)
        #expect(bare.location == nil)
        #expect(bare.notes == nil)
    }

    @Test("a trip's start day may not be after its end day, on create or update")
    func tripDateOrder() async throws {
        let store = InMemoryGoodDiveStore()
        let service = MetadataService(store: store)
        let start = LocalDate(year: 2026, month: 1, day: 22)
        let end = LocalDate(year: 2026, month: 1, day: 15)

        await #expect(throws: MetadataValidationError.endBeforeStart) {
            _ = try await service.createTrip(
                name: "Backwards",
                startDay: start,
                endDay: end,
                id: makeID("11"),
                createdAt: referenceDate
            )
        }

        // A one-day trip and an open-ended trip are both valid.
        let oneDay = try await service.createTrip(
            name: "One day",
            startDay: start,
            endDay: start,
            id: makeID("12"),
            createdAt: referenceDate
        )
        #expect(oneDay.startDay == oneDay.endDay)
        let openEnded = try await service.createTrip(
            name: "Open ended",
            startDay: start,
            id: makeID("13"),
            createdAt: referenceDate
        )
        #expect(openEnded.endDay == nil)

        var edited = oneDay
        edited.endDay = LocalDate(year: 2026, month: 1, day: 21)
        await #expect(throws: MetadataValidationError.endBeforeStart) {
            _ = try await service.updateTrip(edited)
        }

        // Edits that keep the order stay valid.
        edited.endDay = LocalDate(year: 2026, month: 1, day: 25)
        let updated = try await service.updateTrip(edited)
        #expect(updated.endDay == LocalDate(year: 2026, month: 1, day: 25))
        #expect(try await store.trip(id: oneDay.id)?.endDay == LocalDate(year: 2026, month: 1, day: 25))
    }

    @Test("a dive holds at most one trip link and clearing it persists")
    func diveTripLink() async throws {
        let store = InMemoryGoodDiveStore()
        let trip = Trip(createdAt: referenceDate, name: "Baja 2026")
        try await store.saveTrip(trip)
        let diveID = makeID("21")
        let dive = Dive(
            id: diveID,
            createdAt: referenceDate,
            startDateTime: LocalDateTime(storedWallClock: referenceDate),
            tripID: trip.id
        )
        try await store.saveDive(dive)
        #expect(try await store.dive(id: diveID)?.tripID == trip.id)

        var cleared = try #require(try await store.dive(id: diveID))
        cleared.tripID = nil
        try await store.saveDive(cleared)
        #expect(try await store.dive(id: diveID)?.tripID == nil)
    }

    @Test("linking a Dive to a Trip supplies no defaults for any Dive field")
    func tripSuppliesNoDefaults() async throws {
        let store = InMemoryGoodDiveStore()
        let site = DiveSite(id: makeID("61"), createdAt: referenceDate, name: "Blue Hole")
        try await store.saveDiveSite(site)
        let shop = try await MetadataService(store: store).createOperator(
            name: "Sea of Cortez Divers",
            id: makeID("62"),
            createdAt: referenceDate
        )
        let trip = Trip(
            id: makeID("63"),
            createdAt: referenceDate,
            name: "Baja 2026",
            startDay: LocalDate(year: 2026, month: 1, day: 15),
            endDay: LocalDate(year: 2026, month: 1, day: 22),
            operatorID: shop.id,
            location: "Sea of Cortez",
            notes: "Liveaboard week"
        )
        try await store.saveTrip(trip)
        let diveID = makeID("64")
        let dive = Dive(
            id: diveID,
            createdAt: referenceDate,
            startDateTime: LocalDateTime(storedWallClock: referenceDate),
            tripID: trip.id
        )
        try await store.saveDive(dive)

        let stored = try #require(try await store.dive(id: diveID))
        #expect(stored.tripID == trip.id)
        #expect(stored.name == nil)
        #expect(stored.diveSiteID == nil)
        #expect(stored.teammateIDs.isEmpty)
        #expect(stored.labelIDs.isEmpty)
        #expect(stored.leadership == nil)
        #expect(stored.ownRole == nil)
        #expect(stored.notes == nil)
        #expect(stored.conditions == DiveConditions())
        #expect(stored.entry == nil)
        #expect(stored.logbookRevision == 0)
    }

    @Test("renaming a trip keeps its dive links; deleting it unlinks dives without deleting them")
    func renameAndDeleteTrip() async throws {
        let store = InMemoryGoodDiveStore()
        let service = MetadataService(store: store)
        let trip = try await service.createTrip(name: "Baja", id: makeID("31"), createdAt: referenceDate)
        let other = try await service.createTrip(name: "Red Sea", id: makeID("32"), createdAt: referenceDate)
        let linkedID = makeID("33")
        let otherID = makeID("34")
        try await store.saveDive(Dive(
            id: linkedID,
            createdAt: referenceDate,
            startDateTime: LocalDateTime(storedWallClock: referenceDate),
            tripID: trip.id,
            logbookRevision: 4
        ))
        try await store.saveDive(Dive(
            id: otherID,
            createdAt: referenceDate,
            startDateTime: LocalDateTime(storedWallClock: referenceDate),
            tripID: other.id
        ))

        let renamed = try await service.renameTrip(id: trip.id, to: "  Baja 2027 ")
        #expect(renamed.name == "Baja 2027")
        #expect(try await store.dive(id: linkedID)?.tripID == trip.id)
        #expect(try await store.dive(id: linkedID)?.logbookRevision == 4)

        await #expect(throws: MetadataValidationError.notFound(entity: .trip, id: makeID("FE"))) {
            _ = try await service.renameTrip(id: makeID("FE"), to: "Missing")
        }
        await #expect(throws: MetadataValidationError.notFound(entity: .trip, id: makeID("FE"))) {
            _ = try await service.updateTrip(Trip(id: makeID("FE"), createdAt: referenceDate, name: "Missing"))
        }

        try await service.deleteTrip(id: trip.id)
        #expect(try await store.trip(id: trip.id) == nil)
        let unlinked = try #require(try await store.dive(id: linkedID))
        #expect(unlinked.tripID == nil)
        #expect(unlinked.logbookRevision == 5)
        #expect(try await store.dive(id: otherID)?.tripID == other.id)
        #expect(try await store.dive(id: otherID)?.logbookRevision == 0)

        // Deleting a missing trip is a no-op.
        try await service.deleteTrip(id: makeID("FE"))
        #expect(try await store.allTrips() == [other])
    }

    @Test("deleting an operator clears every trip reference and keeps the trips")
    func deletingOperatorClearsTripReference() async throws {
        let store = InMemoryGoodDiveStore()
        let service = MetadataService(store: store)
        let drop = try await service.createOperator(name: "Drop", id: makeID("41"), createdAt: referenceDate)
        let keep = try await service.createOperator(name: "Keep", id: makeID("42"), createdAt: referenceDate)
        let linked = try await service.createTrip(
            name: "Baja",
            operatorID: drop.id,
            id: makeID("43"),
            createdAt: referenceDate
        )
        let other = try await service.createTrip(
            name: "Red Sea",
            operatorID: keep.id,
            id: makeID("44"),
            createdAt: referenceDate
        )

        try await service.deleteOperator(id: drop.id)
        #expect(try await store.operator(id: drop.id) == nil)
        #expect(try await store.trip(id: linked.id)?.operatorID == nil)
        #expect(try await store.trip(id: linked.id)?.name == "Baja")
        #expect(try await store.trip(id: other.id)?.operatorID == keep.id)
        #expect(try await store.allTrips().count == 2)
    }

    @Test("DiveQuery filters by Trip and combines with the existing filters")
    func tripFilter() async throws {
        let store = InMemoryGoodDiveStore()
        let service = MetadataService(store: store)
        let tripA = try await service.createTrip(name: "Baja", id: makeID("51"), createdAt: referenceDate)
        let tripB = try await service.createTrip(name: "Red Sea", id: makeID("52"), createdAt: referenceDate)
        let siteA = makeID("53")
        let siteB = makeID("54")
        let inA = Dive(
            id: makeID("55"),
            createdAt: referenceDate,
            startDateTime: LocalDateTime(storedWallClock: referenceDate),
            diveSiteID: siteA,
            tripID: tripA.id
        )
        let inB = Dive(
            id: makeID("56"),
            createdAt: referenceDate,
            startDateTime: LocalDateTime(storedWallClock: referenceDate),
            diveSiteID: siteB,
            tripID: tripB.id
        )
        let loose = Dive(
            id: makeID("57"),
            createdAt: referenceDate,
            startDateTime: LocalDateTime(storedWallClock: referenceDate),
            diveSiteID: siteA
        )
        for dive in [inA, inB, loose] {
            try await store.saveDive(dive)
        }

        #expect(try await store.dives(matching: DiveQuery(tripID: tripA.id)).map(\.id) == [inA.id])
        #expect(try await store.dives(matching: DiveQuery(tripID: tripB.id)).map(\.id) == [inB.id])
        #expect(try await store.dives(matching: DiveQuery(diveSiteID: siteB, tripID: tripA.id)).isEmpty)
        #expect(try await store.dives(matching: DiveQuery(tripID: nil)).count == 3)
        // A dive with no Trip is not matched by an empty-ish filter but a bare query matches all.
        #expect(DiveQuery().matches(loose))
    }
}
