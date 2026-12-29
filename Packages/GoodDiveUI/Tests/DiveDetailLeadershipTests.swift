import Foundation
import Testing
import GoodDiveDomain
@testable import GoodDiveUI

@Suite("Dive detail leadership and Own role editing")
@MainActor
struct DiveDetailLeadershipTests {
    private func makeModel(
        store: InMemoryGoodDiveStore,
        diveID: UUID
    ) -> DiveDetailViewModel {
        DiveDetailViewModel(
            store: store,
            editingService: DiveEditingService(store: store),
            diveID: diveID,
            calendar: diveUITestCalendar(),
            locale: diveUITestLocale()
        )
    }

    @Test("The logbook draft prefills leadership and Own role, saving persists them and detail shows them")
    func roundTripLeadershipAndOwnRole() async throws {
        let store = InMemoryGoodDiveStore()
        let guide = Person(createdAt: diveUITestReference, name: "Guide")
        let coach = Person(createdAt: diveUITestReference, name: "Coach")
        try await store.savePerson(guide)
        try await store.savePerson(coach)

        let diveID = UUID()
        try await store.saveDive(
            Dive(
                id: diveID,
                createdAt: diveUITestReference,
                startDateTime: LocalDateTime(storedWallClock: diveUITestReference),
                teammateIDs: [guide.id],
                leadership: DiveLeadership(role: .instructor, personID: coach.id),
                ownRole: .student,
                logbookRevision: 2
            ))

        let model = makeModel(store: store, diveID: diveID)
        await model.reload()

        var draft = model.logbookDraft
        #expect(draft.leadershipRole == .instructor)
        #expect(draft.leadershipPersonID == coach.id)
        #expect(draft.ownRole == .student)

        let logbook = try diveDetailContent(model).logbook
        #expect(logbook.leadershipLabel == "Instructor")
        #expect(logbook.leadershipText == "Instructor · Coach")
        #expect(logbook.ownRoleText == "Student")
        // The leader is a separate role from Teammates.
        #expect(logbook.teammates == ["Guide"])

        // Switching to Dive leader with another Person persists the single relationship.
        draft.leadershipRole = .diveLeader
        draft.leadershipPersonID = guide.id
        draft.ownRole = .diveLeader
        #expect(await model.saveLogbook(draft) == true)

        let persisted = try #require(try await store.dive(id: diveID))
        #expect(persisted.leadership == DiveLeadership(role: .diveLeader, personID: guide.id))
        #expect(persisted.ownRole == .diveLeader)
        #expect(persisted.teammateIDs == [guide.id])
        #expect(persisted.logbookRevision == 3)

        let updated = try diveDetailContent(model).logbook
        #expect(updated.leadershipLabel == "Dive leader")
        #expect(updated.leadershipText == "Dive leader · Guide")
        #expect(updated.ownRoleText == "Dive leader")
        // A Dive can be both a leader's dive and a Teammate without duplicating people.
        #expect(updated.teammates == ["Guide"])

        // Saving the unchanged draft does not bump the revision again.
        #expect(await model.saveLogbook(model.logbookDraft) == true)
        #expect(try await store.dive(id: diveID)?.logbookRevision == 3)
    }

    @Test("Clearing the leadership role and Own role removes both from the Dive")
    func clearingLeadershipAndOwnRole() async throws {
        let store = InMemoryGoodDiveStore()
        let guide = Person(createdAt: diveUITestReference, name: "Guide")
        try await store.savePerson(guide)
        let diveID = UUID()
        try await store.saveDive(
            Dive(
                id: diveID,
                createdAt: diveUITestReference,
                startDateTime: LocalDateTime(storedWallClock: diveUITestReference),
                leadership: DiveLeadership(role: .diveLeader, personID: guide.id),
                ownRole: .instructor
            ))

        let model = makeModel(store: store, diveID: diveID)
        await model.reload()

        var draft = model.logbookDraft
        #expect(draft.leadershipRole == .diveLeader)
        draft.leadershipRole = nil
        draft.leadershipPersonID = nil
        draft.ownRole = nil
        #expect(await model.saveLogbook(draft) == true)

        let persisted = try #require(try await store.dive(id: diveID))
        #expect(persisted.leadership == nil)
        #expect(persisted.ownRole == nil)
        #expect(persisted.logbookRevision == 1)

        let cleared = try diveDetailContent(model).logbook
        #expect(cleared.leadershipLabel == "Dive leader / Instructor")
        #expect(cleared.leadershipText == nil)
        #expect(cleared.ownRoleText == nil)
    }

    @Test("A chosen leadership role without a Person blocks saving with an inline message")
    func roleWithoutPersonIsRejected() async throws {
        let store = InMemoryGoodDiveStore()
        let diveID = UUID()
        try await store.saveDive(
            Dive(
                id: diveID,
                createdAt: diveUITestReference,
                startDateTime: LocalDateTime(storedWallClock: diveUITestReference)
            ))

        let model = makeModel(store: store, diveID: diveID)
        await model.reload()

        var draft = model.logbookDraft
        draft.leadershipRole = .diveLeader
        draft.leadershipPersonID = nil

        let form = DiveLogbookEditorFormModel(draft: draft)
        #expect(form.validationIssues == [.leadershipPersonRequired])
        #expect(form.leadershipPersonValidationMessage == "Choose a person for the Dive leader")
        #expect(!form.isValid)

        draft.leadershipRole = .instructor
        #expect(
            DiveLogbookEditorFormModel(draft: draft).leadershipPersonValidationMessage
                == "Choose a person for the Instructor"
        )

        // A role without a Person never reaches the store.
        #expect(await model.saveLogbook(draft) == false)
        #expect(model.errorMessage != nil)
        #expect(try await store.dive(id: diveID)?.leadership == nil)
        #expect(try await store.dive(id: diveID)?.logbookRevision == 0)
    }
}
