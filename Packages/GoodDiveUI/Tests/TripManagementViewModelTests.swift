import Foundation
import Testing
import GoodDiveDomain
@testable import GoodDiveUI

private let tripReference = Date(timeIntervalSince1970: 1_800_000_000)

private func tripID(_ suffix: String) -> UUID {
    UUID(uuidString: "00000000-0000-0000-0000-0000000000\(suffix)")!
}

@Suite("Trip management view model")
@MainActor
struct TripManagementViewModelTests {
    @Test("lists every Trip by name with its dates and operator names available")
    func listsTrips() async throws {
        let store = InMemoryGoodDiveStore()
        try await store.saveOperator(
            Operator(id: tripID("E1"), createdAt: tripReference, name: "Sea of Cortez Divers")
        )
        try await store.saveTrip(
            Trip(
                id: tripID("B2"),
                createdAt: tripReference,
                name: "blue water",
                startDay: LocalDate(year: 2026, month: 2, day: 1),
                endDay: LocalDate(year: 2026, month: 2, day: 8),
                operatorID: tripID("E1"),
                location: "Bonaire"
            )
        )
        try await store.saveTrip(
            Trip(id: tripID("A1"), createdAt: tripReference, name: "Aqua Week")
        )

        let model = TripManagementViewModel(store: store)
        await model.reload()

        let presentation = try #require(model.state.content)
        #expect(presentation.trips.map(\.name) == ["Aqua Week", "blue water"])
        #expect(presentation.operatorName(for: tripID("E1")) == "Sea of Cortez Divers")
        #expect(presentation.operatorName(for: nil) == nil)
        #expect(!presentation.isEmpty)
        #expect(model.reloadErrorMessage == nil)
        #expect(model.errorMessage == nil)

        let emptyModel = TripManagementViewModel(store: InMemoryGoodDiveStore())
        await emptyModel.reload()
        #expect(try #require(emptyModel.state.content).isEmpty)
    }

    @Test("creating a Trip trims text, keeps the days and operator, and reloads")
    func createTrip() async throws {
        let store = InMemoryGoodDiveStore()
        try await store.saveOperator(
            Operator(id: tripID("E1"), createdAt: tripReference, name: "Sea of Cortez Divers")
        )
        let model = TripManagementViewModel(store: store)
        await model.reload()

        let form = model.makeForm()
        form.name = "  Baja 2026 "
        form.startDay = LocalDate(year: 2026, month: 1, day: 15)
        form.endDay = LocalDate(year: 2026, month: 1, day: 22)
        form.operatorID = tripID("E1")
        form.location = "  Sea of Cortez "
        form.notes = "   "

        #expect(await model.saveTrip(form))
        let stored = try await store.allTrips()
        #expect(stored.map(\.name) == ["Baja 2026"])
        #expect(stored.first?.startDay == LocalDate(year: 2026, month: 1, day: 15))
        #expect(stored.first?.endDay == LocalDate(year: 2026, month: 1, day: 22))
        #expect(stored.first?.operatorID == tripID("E1"))
        #expect(stored.first?.location == "Sea of Cortez")
        #expect(stored.first?.notes == nil)
        #expect(try #require(model.state.content).trips.map(\.name) == ["Baja 2026"])
        #expect(model.errorMessage == nil)
    }

    @Test("an invalid Trip writes nothing and reports the first issue")
    func createRequiresName() async throws {
        let store = InMemoryGoodDiveStore()
        let model = TripManagementViewModel(store: store)
        await model.reload()

        let form = model.makeForm()
        form.name = "   "
        #expect(!(await model.saveTrip(form)))
        #expect(try await store.allTrips().isEmpty)
        #expect(model.errorMessage == "Trip name is required.")

        let backwards = model.makeForm()
        backwards.name = "Baja"
        backwards.startDay = LocalDate(year: 2026, month: 1, day: 22)
        backwards.endDay = LocalDate(year: 2026, month: 1, day: 15)
        #expect(!(await model.saveTrip(backwards)))
        #expect(try await store.allTrips().isEmpty)
        #expect(model.errorMessage == "End date must not be before the start date.")
    }

    @Test("editing keeps identity and creation date and rewrites the fields")
    func editTrip() async throws {
        let store = InMemoryGoodDiveStore()
        let trip = Trip(
            id: tripID("A1"),
            createdAt: tripReference,
            name: "Baja",
            startDay: LocalDate(year: 2026, month: 1, day: 15),
            location: "Sea of Cortez"
        )
        try await store.saveTrip(trip)
        let model = TripManagementViewModel(store: store)
        await model.reload()

        let form = model.makeForm(editing: trip)
        #expect(form.name == "Baja")
        #expect(form.startDay == trip.startDay)
        form.name = "  Baja 2027 "
        form.endDay = LocalDate(year: 2026, month: 1, day: 22)
        form.notes = "  Moved a year "
        #expect(await model.saveTrip(form))

        let stored = try #require(try await store.trip(id: trip.id))
        #expect(stored.name == "Baja 2027")
        #expect(stored.endDay == LocalDate(year: 2026, month: 1, day: 22))
        #expect(stored.notes == "Moved a year")
        #expect(stored.createdAt == trip.createdAt)
    }

    @Test("deleting a Trip unlinks its dives, bumps their revisions and keeps the dives")
    func deleteTrip() async throws {
        let store = InMemoryGoodDiveStore()
        let trip = Trip(id: tripID("A1"), createdAt: tripReference, name: "Baja")
        try await store.saveTrip(trip)
        let laterTrip = Trip(id: tripID("A2"), createdAt: tripReference, name: "Red Sea")
        try await store.saveTrip(laterTrip)
        let linkedID = tripID("D1")
        try await store.saveDive(Dive(id: linkedID, createdAt: tripReference, tripID: trip.id, logbookRevision: 2))
        let otherID = tripID("D2")
        try await store.saveDive(Dive(id: otherID, createdAt: tripReference, tripID: laterTrip.id))

        let model = TripManagementViewModel(store: store)
        await model.reload()
        await model.deleteTrip(id: trip.id)

        #expect(try await store.trip(id: trip.id) == nil)
        #expect(try await store.allTrips() == [laterTrip])
        let unlinked = try #require(try await store.dive(id: linkedID))
        #expect(unlinked.tripID == nil)
        #expect(unlinked.logbookRevision == 3)
        #expect(try await store.dive(id: otherID)?.tripID == laterTrip.id)
        #expect(try #require(model.state.content).trips == [laterTrip])
        #expect(model.errorMessage == nil)
    }
}
