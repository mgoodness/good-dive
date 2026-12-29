import Foundation
import Testing
import GoodDiveDomain
@testable import GoodDiveUI

@Suite("Operator management view model")
@MainActor
struct OperatorManagementViewModelTests {
    @Test("Lists every Operator by name, case-insensitively, with its type")
    func listsOperatorsByName() async throws {
        let store = InMemoryGoodDiveStore()
        try await store.saveOperator(
            Operator(
                id: makeID("B2"),
                createdAt: referenceDate,
                name: "blue water",
                type: .resort,
                location: "Bonaire"
            )
        )
        try await store.saveOperator(
            Operator(id: makeID("A1"), createdAt: referenceDate, name: "Aqua Shop", type: .diveShop)
        )
        try await store.saveOperator(
            Operator(id: makeID("C3"), createdAt: referenceDate, name: "Coral Queen", type: .liveaboard)
        )

        let model = OperatorManagementViewModel(store: store)
        await model.reload()

        let presentation = try #require(model.state.content)
        #expect(presentation.operators.map(\.name) == ["Aqua Shop", "blue water", "Coral Queen"])
        #expect(presentation.operators.map(\.type) == [.diveShop, .resort, .liveaboard])
        #expect(presentation.allOperators.count == 3)
        #expect(presentation.typeFilter == nil)
        #expect(model.reloadErrorMessage == nil)
        #expect(model.errorMessage == nil)
    }

    @Test("An empty store lists no operators and offers no rows")
    func emptyStore() async throws {
        let model = OperatorManagementViewModel(store: InMemoryGoodDiveStore())
        await model.reload()

        let presentation = try #require(model.state.content)
        #expect(presentation.operators.isEmpty)
        #expect(presentation.isEmpty)
    }

    @Test("Creating an operator trims text, keeps the type and reloads the list")
    func createOperator() async throws {
        let store = InMemoryGoodDiveStore()
        let model = OperatorManagementViewModel(store: store)
        await model.reload()

        let form = model.makeForm()
        form.name = "  Monterey Dive Shop  "
        form.type = .diveShop
        form.location = "  Monterey, CA "
        form.notes = "   "

        #expect(await model.saveOperator(form))

        let stored = try await store.allOperators()
        #expect(stored.map(\.name) == ["Monterey Dive Shop"])
        #expect(stored.first?.type == .diveShop)
        #expect(stored.first?.location == "Monterey, CA")
        #expect(stored.first?.notes == nil)
        #expect(try #require(model.state.content).operators.map(\.name) == ["Monterey Dive Shop"])
        #expect(model.errorMessage == nil)
    }

    @Test("Creating without a type is allowed and stores no type")
    func createWithoutType() async throws {
        let store = InMemoryGoodDiveStore()
        let model = OperatorManagementViewModel(store: store)
        await model.reload()

        let form = model.makeForm()
        form.name = "Unknown Operator"

        #expect(await model.saveOperator(form))
        #expect(try await store.allOperators().first?.type == nil)
    }

    @Test("Creating with a blank name writes nothing and reports the required name")
    func createRequiresName() async throws {
        let store = InMemoryGoodDiveStore()
        let model = OperatorManagementViewModel(store: store)
        await model.reload()

        let form = model.makeForm()
        form.name = "   "
        form.type = .other

        #expect(!(await model.saveOperator(form)))
        #expect(try await store.allOperators().isEmpty)
        #expect(model.errorMessage == "Operator name is required.")
    }

    @Test("Editing rewrites name, type, location and notes without changing identity")
    func editOperator() async throws {
        let store = InMemoryGoodDiveStore()
        let operatorRecord = Operator(
            id: makeID("A1"),
            createdAt: referenceDate,
            name: "Aqua Shop",
            type: .diveShop,
            location: "Monterey, CA",
            notes: "Fills Nitrox"
        )
        try await store.saveOperator(operatorRecord)
        let dive = Dive(id: makeID("D1"), createdAt: referenceDate, logbookRevision: 4)
        try await store.saveDive(dive)

        let model = OperatorManagementViewModel(store: store)
        await model.reload()
        let form = model.makeForm(editing: operatorRecord)
        #expect(form.name == "Aqua Shop")
        #expect(form.type == .diveShop)
        #expect(form.location == "Monterey, CA")
        #expect(form.notes == "Fills Nitrox")

        form.name = "  Aqua Shop Divers "
        form.type = .liveaboard
        form.location = "  "
        form.notes = "  Drysuit rentals  "
        #expect(await model.saveOperator(form))

        let stored = try #require(try await store.operator(id: operatorRecord.id))
        #expect(stored.name == "Aqua Shop Divers")
        #expect(stored.type == .liveaboard)
        #expect(stored.location == nil)
        #expect(stored.notes == "Drysuit rentals")
        #expect(stored.id == operatorRecord.id)
        #expect(stored.createdAt == operatorRecord.createdAt)
        #expect(try #require(model.state.content).operators.map(\.name) == ["Aqua Shop Divers"])
        #expect(model.errorMessage == nil)

        // No Dive references an Operator in this version, so dives are untouched.
        let untouchedDive = try #require(try await store.dive(id: dive.id))
        #expect(untouchedDive.logbookRevision == 4)
    }

    @Test("Clearing the type on an existing operator stores no type")
    func editClearsType() async throws {
        let store = InMemoryGoodDiveStore()
        let operatorRecord = Operator(
            id: makeID("A1"),
            createdAt: referenceDate,
            name: "Aqua Shop",
            type: .resort
        )
        try await store.saveOperator(operatorRecord)
        let model = OperatorManagementViewModel(store: store)
        await model.reload()

        let form = model.makeForm(editing: operatorRecord)
        form.type = nil

        #expect(await model.saveOperator(form))
        #expect(try await store.operator(id: operatorRecord.id)?.type == nil)
    }

    @Test("Editing an operator that no longer exists reports the failure and writes nothing")
    func editMissingOperatorFails() async throws {
        let store = InMemoryGoodDiveStore()
        let operatorRecord = Operator(id: makeID("A1"), createdAt: referenceDate, name: "Aqua Shop")
        let model = OperatorManagementViewModel(store: store)
        await model.reload()
        let form = model.makeForm(editing: operatorRecord)
        form.name = "Ghost"

        #expect(!(await model.saveOperator(form)))
        #expect(model.errorMessage?.hasPrefix("Could not save operator:") == true)
        #expect(try await store.allOperators().isEmpty)
    }

    @Test("Deleting an operator clears Trip references and Dive overrides and bumps changed dives")
    func deleteOperatorClearsTripReferencesAndDiveOverrides() async throws {
        let store = InMemoryGoodDiveStore()
        let drop = Operator(id: makeID("A1"), createdAt: referenceDate, name: "Aqua Shop")
        let keep = Operator(id: makeID("B2"), createdAt: referenceDate, name: "Blue Water")
        try await store.saveOperator(drop)
        try await store.saveOperator(keep)
        let linkedTrip = Trip(
            id: makeID("C1"),
            createdAt: referenceDate,
            name: "Baja",
            operatorID: drop.id
        )
        let otherTrip = Trip(
            id: makeID("C2"),
            createdAt: referenceDate,
            name: "Red Sea",
            operatorID: keep.id
        )
        try await store.saveTrip(linkedTrip)
        try await store.saveTrip(otherTrip)
        let inheriting = Dive(
            id: makeID("D1"),
            createdAt: referenceDate,
            tripID: linkedTrip.id,
            logbookRevision: 2
        )
        let overridden = Dive(
            id: makeID("D2"),
            createdAt: referenceDate,
            tripID: linkedTrip.id,
            operatorOverrideID: drop.id,
            logbookRevision: 4
        )
        try await store.saveDive(inheriting)
        try await store.saveDive(overridden)

        let model = OperatorManagementViewModel(store: store)
        await model.reload()

        await model.deleteOperator(id: drop.id)

        #expect(try await store.operator(id: drop.id) == nil)
        #expect(try #require(model.state.content).operators.map(\.name) == ["Blue Water"])
        #expect(model.errorMessage == nil)
        #expect(try await store.trip(id: linkedTrip.id)?.operatorID == nil)
        #expect(try await store.trip(id: otherTrip.id)?.operatorID == keep.id)

        // The explicit override is cleared and counted as a logbook edit.
        let cleared = try #require(try await store.dive(id: overridden.id))
        #expect(cleared.operatorOverrideID == nil)
        #expect(cleared.tripID == linkedTrip.id)
        #expect(cleared.logbookRevision == 5)

        // A Dive that only inherited the value keeps its own metadata.
        let stillInheriting = try #require(try await store.dive(id: inheriting.id))
        #expect(stillInheriting.tripID == linkedTrip.id)
        #expect(stillInheriting.logbookRevision == 2)
        #expect(try await store.allDives().count == 2)
    }

    @Test("Deleting an operator that does not exist is a no-op")
    func deleteMissingOperatorIsNoOp() async throws {
        let store = InMemoryGoodDiveStore()
        let keep = Operator(id: makeID("A1"), createdAt: referenceDate, name: "Aqua Shop")
        try await store.saveOperator(keep)
        let model = OperatorManagementViewModel(store: store)
        await model.reload()

        await model.deleteOperator(id: makeID("FF"))

        #expect(try await store.allOperators() == [keep])
        #expect(model.errorMessage == nil)
    }

    @Test("Filtering by type shows only that type and clearing the filter shows every operator")
    func filtersByType() async throws {
        let store = InMemoryGoodDiveStore()
        try await store.saveOperator(
            Operator(id: makeID("A1"), createdAt: referenceDate, name: "Aqua Shop", type: .diveShop)
        )
        try await store.saveOperator(
            Operator(id: makeID("B2"), createdAt: referenceDate, name: "Blue Water", type: .resort)
        )
        try await store.saveOperator(
            Operator(id: makeID("C3"), createdAt: referenceDate, name: "Coral Queen", type: .liveaboard)
        )
        try await store.saveOperator(
            Operator(id: makeID("D4"), createdAt: referenceDate, name: "Dive Unknown")
        )

        let model = OperatorManagementViewModel(store: store)
        await model.reload()

        await model.setTypeFilter(.resort)
        var presentation = try #require(model.state.content)
        #expect(presentation.operators.map(\.name) == ["Blue Water"])
        #expect(presentation.allOperators.count == 4)
        #expect(presentation.typeFilter == .resort)
        #expect(!presentation.isEmpty)
        #expect(!presentation.hasNoMatches)

        await model.setTypeFilter(.other)
        presentation = try #require(model.state.content)
        #expect(presentation.operators.isEmpty)
        #expect(presentation.hasNoMatches)

        await model.setTypeFilter(nil)
        presentation = try #require(model.state.content)
        #expect(presentation.operators.count == 4)
        #expect(presentation.typeFilter == nil)
    }

    @Test("The type filter survives a save and a delete")
    func filterSurvivesWrites() async throws {
        let store = InMemoryGoodDiveStore()
        try await store.saveOperator(
            Operator(id: makeID("A1"), createdAt: referenceDate, name: "Aqua Shop", type: .diveShop)
        )
        try await store.saveOperator(
            Operator(id: makeID("B2"), createdAt: referenceDate, name: "Blue Water", type: .resort)
        )
        let model = OperatorManagementViewModel(store: store)
        await model.reload()
        await model.setTypeFilter(.diveShop)

        let form = model.makeForm()
        form.name = "Second Shop"
        form.type = .diveShop
        #expect(await model.saveOperator(form))
        #expect(try #require(model.state.content).operators.map(\.name) == ["Aqua Shop", "Second Shop"])

        await model.deleteOperator(id: makeID("A1"))
        #expect(try #require(model.state.content).operators.map(\.name) == ["Second Shop"])
        #expect(try await store.allOperators().count == 2)
    }

    private var referenceDate: Date {
        Date(timeIntervalSince1970: 1_800_000_000)
    }

    private func makeID(_ suffix: String) -> UUID {
        UUID(uuidString: "00000000-0000-0000-0000-0000000000\(suffix)")!
    }
}
