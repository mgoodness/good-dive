import Foundation
import Testing
import GoodDiveDomain
@testable import GoodDiveUI

@Suite("Person management view model")
@MainActor
struct PersonManagementViewModelTests {
    @Test("Lists every Person by name, case-insensitively")
    func listsPeopleByName() async throws {
        let store = InMemoryGoodDiveStore()
        try await store.savePerson(
            Person(id: makeID("B2"), createdAt: referenceDate, name: "bo", notes: "Buddy")
        )
        try await store.savePerson(
            Person(id: makeID("A1"), createdAt: referenceDate, name: "Ada")
        )
        try await store.savePerson(
            Person(id: makeID("C3"), createdAt: referenceDate, name: "Cy")
        )

        let model = PersonManagementViewModel(store: store)
        await model.reload()

        let presentation = try #require(model.state.content)
        #expect(presentation.people.map(\.name) == ["Ada", "bo", "Cy"])
        #expect(presentation.people.first?.notes == nil)
        #expect(presentation.people[1].notes == "Buddy")
        #expect(model.reloadErrorMessage == nil)
        #expect(model.errorMessage == nil)
    }

    @Test("An empty store lists no people and offers no rows")
    func emptyStore() async throws {
        let model = PersonManagementViewModel(store: InMemoryGoodDiveStore())
        await model.reload()

        let presentation = try #require(model.state.content)
        #expect(presentation.people.isEmpty)
        #expect(presentation.isEmpty)
    }

    @Test("Creating a person trims the name, normalises blank notes and reloads the list")
    func createPerson() async throws {
        let store = InMemoryGoodDiveStore()
        let model = PersonManagementViewModel(store: store)
        await model.reload()

        let form = model.makeForm()
        form.name = "  Sam Lee  "
        form.notes = "   "

        #expect(await model.savePerson(form))

        let stored = try await store.allPeople()
        #expect(stored.map(\.name) == ["Sam Lee"])
        #expect(stored.first?.notes == nil)
        #expect(try #require(model.state.content).people.map(\.name) == ["Sam Lee"])
        #expect(model.errorMessage == nil)
    }

    @Test("Creating with a blank name writes nothing and reports the required name")
    func createRequiresName() async throws {
        let store = InMemoryGoodDiveStore()
        let model = PersonManagementViewModel(store: store)
        await model.reload()

        let form = model.makeForm()
        form.name = "   "
        form.notes = "Notes"

        #expect(!(await model.savePerson(form)))
        #expect(try await store.allPeople().isEmpty)
        #expect(model.errorMessage == "Person name is required.")
    }

    @Test("Creating keeps notes when they carry text")
    func createKeepsNotes() async throws {
        let store = InMemoryGoodDiveStore()
        let model = PersonManagementViewModel(store: store)
        await model.reload()

        let form = model.makeForm()
        form.name = "Ada"
        form.notes = "  Instructor, drysuit  "

        #expect(await model.savePerson(form))
        #expect(try await store.allPeople().first?.notes == "Instructor, drysuit")
    }

    @Test("Editing renames the person and rewrites notes without changing identity or dives")
    func editRenamesAndRewritesNotes() async throws {
        let store = InMemoryGoodDiveStore()
        let person = Person(
            id: makeID("A1"),
            createdAt: referenceDate,
            name: "Ada",
            notes: "Instructor"
        )
        try await store.savePerson(person)
        let dive = Dive(
            id: makeID("D1"),
            createdAt: referenceDate,
            teammateIDs: [person.id],
            logbookRevision: 4
        )
        try await store.saveDive(dive)

        let model = PersonManagementViewModel(store: store)
        await model.reload()
        let form = model.makeForm(editing: person)
        #expect(form.name == "Ada")
        #expect(form.notes == "Instructor")

        form.name = "  Ada Lovelace  "
        form.notes = "  Course director  "
        #expect(await model.savePerson(form))

        let stored = try #require(try await store.person(id: person.id))
        #expect(stored.name == "Ada Lovelace")
        #expect(stored.notes == "Course director")
        #expect(stored.id == person.id)
        #expect(stored.createdAt == person.createdAt)
        #expect(try #require(model.state.content).people.map(\.name) == ["Ada Lovelace"])
        #expect(model.errorMessage == nil)
        // Renaming a Person changes no Dive metadata, so no revision bump.
        let untouchedDive = try #require(try await store.dive(id: dive.id))
        #expect(untouchedDive.teammateIDs == [person.id])
        #expect(untouchedDive.logbookRevision == 4)
    }

    @Test("Editing a person that no longer exists reports the failure and writes nothing")
    func editMissingPersonFails() async throws {
        let store = InMemoryGoodDiveStore()
        let person = Person(
            id: makeID("A1"),
            createdAt: referenceDate,
            name: "Ada"
        )
        let model = PersonManagementViewModel(store: store)
        await model.reload()
        let form = model.makeForm(editing: person)
        form.name = "Ghost"

        #expect(!(await model.savePerson(form)))
        #expect(model.errorMessage?.hasPrefix("Could not save person:") == true)
        #expect(try await store.allPeople().isEmpty)
    }

    @Test("Deleting a person unlinks them from every dive and bumps only the affected revisions")
    func deleteUnlinksFromDives() async throws {
        let store = InMemoryGoodDiveStore()
        let ada = Person(id: makeID("A1"), createdAt: referenceDate, name: "Ada")
        let bo = Person(id: makeID("B2"), createdAt: referenceDate, name: "Bo")
        try await store.savePerson(ada)
        try await store.savePerson(bo)
        let unlinkingDiveID = makeID("D1")
        let untouchedDiveID = makeID("D2")
        try await store.saveDive(
            Dive(
                id: unlinkingDiveID,
                createdAt: referenceDate,
                name: "Dive with both",
                teammateIDs: [ada.id, bo.id],
                logbookRevision: 2
            )
        )
        try await store.saveDive(
            Dive(
                id: untouchedDiveID,
                createdAt: referenceDate,
                name: "Dive with Bo",
                teammateIDs: [bo.id],
                logbookRevision: 5
            )
        )

        let model = PersonManagementViewModel(store: store)
        await model.reload()

        await model.deletePerson(id: ada.id)

        #expect(try await store.person(id: ada.id) == nil)
        #expect(try #require(model.state.content).people.map(\.name) == ["Bo"])
        #expect(model.errorMessage == nil)

        let unlinking = try #require(try await store.dive(id: unlinkingDiveID))
        #expect(unlinking.teammateIDs == [bo.id])
        #expect(unlinking.logbookRevision == 3)

        let untouched = try #require(try await store.dive(id: untouchedDiveID))
        #expect(untouched.teammateIDs == [bo.id])
        #expect(untouched.logbookRevision == 5)

        // Unlinking never deletes dives.
        #expect(try await store.allDives().count == 2)
    }

    @Test("Deleting a person that does not exist is a no-op")
    func deleteMissingPersonIsNoOp() async throws {
        let store = InMemoryGoodDiveStore()
        let ada = Person(id: makeID("A1"), createdAt: referenceDate, name: "Ada")
        try await store.savePerson(ada)
        let model = PersonManagementViewModel(store: store)
        await model.reload()

        await model.deletePerson(id: makeID("FF"))

        #expect(try await store.allPeople() == [ada])
        #expect(try #require(model.state.content).people.map(\.name) == ["Ada"])
        #expect(model.errorMessage == nil)
    }

    private var referenceDate: Date {
        Date(timeIntervalSince1970: 1_800_000_000)
    }

    private func makeID(_ suffix: String) -> UUID {
        UUID(uuidString: "00000000-0000-0000-0000-0000000000\(suffix)")!
    }
}
