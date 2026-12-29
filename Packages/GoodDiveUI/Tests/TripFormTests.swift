import Foundation
import Testing
import GoodDiveDomain
@testable import GoodDiveUI

@Suite("Trip form validation")
@MainActor
struct TripFormTests {
    @Test("a trip requires a name and normalises optional location and notes")
    func nameRequired() {
        let form = TripFormModel()
        #expect(form.validationIssues == [.missingName])
        #expect(form.nameValidationMessage == "Trip name is required.")
        #expect(form.makeDraft() == nil)

        form.name = "  Baja 2026 "
        form.location = "  Sea of Cortez "
        form.notes = "  Liveaboard week "
        let draft = form.makeDraft()
        #expect(draft?.name == "Baja 2026")
        #expect(draft?.location == "Sea of Cortez")
        #expect(draft?.notes == "Liveaboard week")
        #expect(draft?.startDay == nil)
        #expect(draft?.endDay == nil)
        #expect(draft?.operatorID == nil)
    }

    @Test("a trip's end day may not be before its start day")
    func dateOrder() {
        let form = TripFormModel()
        form.name = "Baja"
        form.startDay = LocalDate(year: 2026, month: 1, day: 22)
        form.endDay = LocalDate(year: 2026, month: 1, day: 15)
        #expect(form.validationIssues == [.endBeforeStart])
        #expect(form.endDayValidationMessage == "End date must not be before the start date.")
        #expect(!form.isValid)
        #expect(form.makeDraft() == nil)

        // Either day alone is valid, and equal days are a one-day trip.
        form.endDay = nil
        #expect(form.isValid)
        form.endDay = LocalDate(year: 2026, month: 1, day: 22)
        #expect(form.isValid)
        form.endDay = LocalDate(year: 2026, month: 1, day: 25)
        #expect(form.makeDraft()?.endDay == LocalDate(year: 2026, month: 1, day: 25))
    }

    @Test("editing prefills every field and preserves identity and creation date")
    func editingPrefill() {
        let start = LocalDate(year: 2026, month: 1, day: 15)
        let end = LocalDate(year: 2026, month: 1, day: 22)
        let operatorID = UUID()
        let trip = Trip(
            id: UUID(),
            createdAt: Date(timeIntervalSince1970: 1_800_000_000),
            name: "Baja 2026",
            startDay: start,
            endDay: end,
            operatorID: operatorID,
            location: "Sea of Cortez",
            notes: "Liveaboard week"
        )
        let form = TripFormModel(trip: trip)
        #expect(form.editingID == trip.id)
        #expect(form.editingCreatedAt == trip.createdAt)
        #expect(form.name == "Baja 2026")
        #expect(form.startDay == start)
        #expect(form.endDay == end)
        #expect(form.operatorID == operatorID)
        #expect(form.location == "Sea of Cortez")
        #expect(form.notes == "Liveaboard week")

        let draft = form.makeDraft()
        #expect(draft?.operatorID == operatorID)
        #expect(draft?.createdAt == trip.createdAt)
    }
}
