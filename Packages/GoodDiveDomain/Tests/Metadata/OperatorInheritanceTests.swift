import Foundation
import Testing
import GoodDiveDomain

private let referenceDate = Date(timeIntervalSince1970: 1_800_000_000)

private func makeID(_ suffix: String) -> UUID {
    UUID(uuidString: "00000000-0000-0000-0000-0000000000\(suffix)")!
}

@Suite("Operator delete: Trip references and Dive overrides")
struct OperatorInheritanceTests {
    @Test("only the Operator inherits from a Trip; no other Trip metadata reaches its Dives")
    func onlyOperatorInherits() async throws {
        let store = InMemoryGoodDiveStore()
        let service = MetadataService(store: store)

        let shop = try await service.createOperator(name: "Sea of Cortez Divers", id: makeID("01"))
        let trip = try await service.createTrip(
            name: "Baja 2026",
            startDay: LocalDate(year: 2026, month: 1, day: 15),
            endDay: LocalDate(year: 2026, month: 1, day: 22),
            operatorID: shop.id,
            location: "Sea of Cortez",
            notes: "Liveaboard week",
            id: makeID("02"),
            createdAt: referenceDate
        )
        let diveID = makeID("11")
        try await store.saveDive(Dive(id: diveID, createdAt: referenceDate, tripID: trip.id))

        let dive = try #require(try await store.dive(id: diveID))
        // The only derived value is the Operator.
        #expect(EffectiveOperator.resolve(for: dive, tripOperatorIDs: [trip.id: shop.id]) == shop.id)
        // Everything else stays the Dive's own: no inherited location, notes or dates.
        #expect(dive.name == nil)
        #expect(dive.notes == nil)
        #expect(dive.diveSiteID == nil)
        #expect(dive.startDateTime == nil)
        #expect(dive.conditions == DiveConditions())
        #expect(dive.leadership == nil)
        #expect(dive.ownRole == nil)
        #expect(dive.operatorOverrideID == nil)

        // Linking is not a logbook edit: no revision bump, no copied value.
        #expect(dive.logbookRevision == 0)
        #expect(try await store.allDives() == [dive])
    }

    @Test("deleting an Operator clears Trip references and Dive overrides and bumps affected dive revisions")
    func deleteClearsReferences() async throws {
        let store = InMemoryGoodDiveStore()
        let service = MetadataService(store: store)

        let shop = try await service.createOperator(
            name: "Monterey Dive Shop",
            id: makeID("01"),
            createdAt: referenceDate
        )
        let trip = try await service.createTrip(
            name: "Baja 2026",
            operatorID: shop.id,
            id: makeID("02"),
            createdAt: referenceDate
        )

        let inheritingID = makeID("11")
        let overriddenID = makeID("12")
        let untouchedID = makeID("13")
        try await store.saveDive(Dive(
            id: inheritingID,
            createdAt: referenceDate,
            tripID: trip.id,
            logbookRevision: 3
        ))
        try await store.saveDive(Dive(
            id: overriddenID,
            createdAt: referenceDate,
            tripID: trip.id,
            operatorOverrideID: shop.id,
            logbookRevision: 5
        ))
        try await store.saveDive(Dive(id: untouchedID, createdAt: referenceDate))

        try await service.deleteOperator(id: shop.id)

        #expect(try await store.operator(id: shop.id) == nil)
        #expect(try await store.trip(id: trip.id)?.operatorID == nil)

        // The explicit override is cleared and counted as a logbook edit.
        let overridden = try #require(try await store.dive(id: overriddenID))
        #expect(overridden.operatorOverrideID == nil)
        #expect(overridden.logbookRevision == 6)
        #expect(overridden.tripID == trip.id)

        // A dive that only inherited the Operator keeps its own metadata, so its
        // revision and Trip link are untouched.
        let inheriting = try #require(try await store.dive(id: inheritingID))
        #expect(inheriting.operatorOverrideID == nil)
        #expect(inheriting.tripID == trip.id)
        #expect(inheriting.logbookRevision == 3)

        let untouched = try #require(try await store.dive(id: untouchedID))
        #expect(untouched.logbookRevision == 0)
    }
}
