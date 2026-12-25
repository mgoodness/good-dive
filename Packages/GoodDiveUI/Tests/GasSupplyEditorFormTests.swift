import Foundation
import Testing
import GoodDiveDomain
@testable import GoodDiveUI

@Suite("Gas supply editor form")
@MainActor
struct GasSupplyEditorFormTests {
    @Test("Cylinder editor form prefills from a draft and produces it back when valid")
    func prefillsAndProducesDraft() {
        let id = UUID()
        let draft = DiveGasSupplyDraft(
            id: id,
            name: "AL80",
            preset: .al80,
            waterCapacityText: "11.1",
            ratedPressureText: "3000",
            count: .doubles
        )
        let form = GasSupplyEditorFormModel(draft: draft)
        #expect(form.isValid)
        #expect(form.canSave)
        #expect(form.waterCapacityValidationMessage == nil)
        #expect(form.ratedPressureValidationMessage == nil)
        #expect(form.makeDraft() == draft)
    }

    @Test("Cylinder editor form rejects blank, non-numeric and non-positive capacity and pressure")
    func rejectsInvalidNumbers() {
        let form = GasSupplyEditorFormModel(draft: validDraft())

        form.waterCapacityText = "   "
        #expect(!form.isValid)
        #expect(!form.canSave)
        #expect(form.waterCapacityValidationMessage == "Water capacity is required.")
        #expect(form.ratedPressureValidationMessage == nil)
        #expect(form.makeDraft() == nil)

        form.waterCapacityText = "12abc"
        #expect(form.waterCapacityValidationMessage == "Water capacity must be a number.")
        #expect(!form.canSave)
        #expect(form.makeDraft() == nil)

        form.waterCapacityText = "1.2.3"
        #expect(form.waterCapacityValidationMessage == "Water capacity must be a number.")

        form.waterCapacityText = "0"
        #expect(form.waterCapacityValidationMessage == "Water capacity must be greater than zero.")
        #expect(form.makeDraft() == nil)

        form.waterCapacityText = "-12"
        #expect(form.waterCapacityValidationMessage == "Water capacity must be greater than zero.")
        #expect(form.makeDraft() == nil)

        form.waterCapacityText = "12"
        #expect(form.waterCapacityValidationMessage == nil)

        form.ratedPressureText = ""
        #expect(form.ratedPressureValidationMessage == "Rated pressure is required.")
        #expect(!form.canSave)
        #expect(form.makeDraft() == nil)

        form.ratedPressureText = "200bar"
        #expect(form.ratedPressureValidationMessage == "Rated pressure must be a number.")

        form.ratedPressureText = "0"
        #expect(form.ratedPressureValidationMessage == "Rated pressure must be greater than zero.")
        #expect(!form.isValid)
        #expect(!form.canSave)
        #expect(form.makeDraft() == nil)
    }

    @Test("Cylinder editor form accepts comma decimals and trimming for valid input")
    func acceptsCommaDecimalsAndTrims() {
        let id = UUID()
        let form = GasSupplyEditorFormModel(draft: DiveGasSupplyDraft(
            id: id,
            name: "  AL80  ",
            preset: .al80,
            waterCapacityText: " 11,1 ",
            ratedPressureText: " 3000 ",
            count: .single
        ))
        #expect(form.isValid)
        #expect(form.makeDraft() == DiveGasSupplyDraft(
            id: id,
            name: "AL80",
            preset: .al80,
            waterCapacityText: "11,1",
            ratedPressureText: "3000",
            count: .single
        ))
    }

    private func validDraft() -> DiveGasSupplyDraft {
        DiveGasSupplyDraft(
            id: UUID(),
            name: "12 L",
            preset: .twelveLitre,
            waterCapacityText: "12",
            ratedPressureText: "200",
            count: .single
        )
    }
}
