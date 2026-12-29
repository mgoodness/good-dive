import Foundation
import Testing
import GoodDiveDomain
@testable import GoodDiveUI

@Suite("Operator editor form validation")
@MainActor
struct OperatorFormTests {
    @Test("A blank or whitespace-only name is invalid and reports the required message")
    func blankNameIsInvalid() {
        let blank = OperatorFormModel()
        #expect(blank.nameValidationMessage == "Operator name is required.")
        #expect(blank.validationIssues == [.missingName])
        #expect(!blank.isValid)
        #expect(blank.makeDraft() == nil)

        let whitespace = OperatorFormModel()
        whitespace.name = " \n "
        #expect(whitespace.nameValidationMessage == "Operator name is required.")
        #expect(whitespace.makeDraft() == nil)
    }

    @Test("A valid name is trimmed, optional text normalises to nil and no type is stored by default")
    func validNameTrims() {
        let form = OperatorFormModel()
        form.name = "  Monterey Dive Shop  "
        form.location = "   "
        form.notes = "\n"
        #expect(form.nameValidationMessage == nil)
        #expect(form.isValid)
        #expect(
            form.makeDraft()
                == OperatorDraft(name: "Monterey Dive Shop", type: nil, location: nil, notes: nil)
        )
    }

    @Test("Type, location and notes are kept when they carry a value")
    func keepsOptionalValues() {
        let form = OperatorFormModel()
        form.name = "Coral Queen"
        form.type = .liveaboard
        form.location = "  Raja Ampat  "
        form.notes = "  Eight nights  \n"
        #expect(
            form.makeDraft()
                == OperatorDraft(
                    name: "Coral Queen",
                    type: .liveaboard,
                    location: "Raja Ampat",
                    notes: "Eight nights"
                )
        )
    }

    @Test("Editing prefills every field and preserves identity and creation date")
    func prefillsFromExistingOperator() {
        let createdAt = Date(timeIntervalSince1970: 1_700_000_000)
        let existing = Operator(
            id: UUID(uuidString: "00000000-0000-0000-0000-0000000000A1")!,
            createdAt: createdAt,
            name: "Aqua Shop",
            type: .diveShop,
            location: "Monterey, CA",
            notes: "Fills Nitrox"
        )
        let form = OperatorFormModel(operatorRecord: existing)
        #expect(form.editingID == existing.id)
        #expect(form.editingCreatedAt == createdAt)
        #expect(form.name == "Aqua Shop")
        #expect(form.type == .diveShop)
        #expect(form.location == "Monterey, CA")
        #expect(form.notes == "Fills Nitrox")

        let draft = form.makeDraft()
        #expect(
            draft
                == OperatorDraft(
                    name: "Aqua Shop",
                    type: .diveShop,
                    location: "Monterey, CA",
                    notes: "Fills Nitrox"
                )
        )
    }

    @Test("Every edit advances the revision so a stale save failure clears")
    func editsAdvanceRevision() {
        let form = OperatorFormModel()
        let initial = form.revision
        form.name = "Aqua Shop"
        form.type = .resort
        form.location = "Bonaire"
        form.notes = "Shore diving"
        form.type = nil
        #expect(form.revision > initial + 4)
    }

    @Test("The form offers every Operator type with a user-facing name")
    func offersEveryType() {
        #expect(OperatorType.allCases.map(\.displayName) == ["Dive shop", "Resort", "Liveaboard", "Other"])
    }
}
