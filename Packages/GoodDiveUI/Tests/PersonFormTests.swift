import Foundation
import Testing
import GoodDiveDomain
@testable import GoodDiveUI

@Suite("Person editor form validation")
@MainActor
struct PersonFormTests {
    @Test("A blank or whitespace-only name is invalid and reports the required message")
    func blankNameIsInvalid() {
        let blank = PersonFormModel()
        #expect(blank.nameValidationMessage == "Person name is required.")
        #expect(blank.validationIssues == [.missingName])
        #expect(!blank.isValid)
        #expect(blank.makeDraft() == nil)

        let whitespace = PersonFormModel()
        whitespace.name = "   "
        #expect(whitespace.nameValidationMessage == "Person name is required.")
        #expect(whitespace.makeDraft() == nil)
    }

    @Test("A valid name is trimmed and blank notes normalise to nil")
    func validNameTrims() {
        let form = PersonFormModel()
        form.name = "  Sam Lee  "
        form.notes = "   "
        #expect(form.nameValidationMessage == nil)
        #expect(form.isValid)
        #expect(form.makeDraft() == PersonDraft(name: "Sam Lee", notes: nil))
    }

    @Test("Notes are trimmed and kept when they carry text")
    func keepsTrimmedNotes() {
        let form = PersonFormModel()
        form.name = "Sam Lee"
        form.notes = "  GUE-F, drysuit  \n"
        #expect(form.makeDraft() == PersonDraft(name: "Sam Lee", notes: "GUE-F, drysuit"))
    }

    @Test("Editing prefills the name and notes and keeps the record identity")
    func editingPrefills() {
        let person = Person(
            id: makeID("A1"),
            createdAt: referenceDate,
            name: "Ada",
            notes: "Instructor"
        )
        let form = PersonFormModel(person: person)

        #expect(form.name == "Ada")
        #expect(form.notes == "Instructor")
        #expect(form.editingID == person.id)
        #expect(form.editingCreatedAt == person.createdAt)
        #expect(form.makeDraft() == PersonDraft(name: "Ada", notes: "Instructor"))
    }

    @Test("Field edits bump the revision so a stale save failure can be cleared")
    func editsBumpRevision() {
        let form = PersonFormModel()
        let initial = form.revision
        form.name = "Ada"
        form.notes = "Teams with me"
        #expect(form.revision == initial + 2)
    }

    private var referenceDate: Date {
        Date(timeIntervalSince1970: 1_800_000_000)
    }

    private func makeID(_ suffix: String) -> UUID {
        UUID(uuidString: "00000000-0000-0000-0000-0000000000\(suffix)")!
    }
}
