import Foundation
import Testing
import GoodDiveDomain
@testable import GoodDiveUI

@Suite("Dive logbook editor form validation")
@MainActor
struct DiveLogbookEditorFormTests {
    @Test("Blank optional numeric fields are valid and return the draft")
    func blankOptionalFieldsValid() {
        var draft = DiveLogbookDraft()
        draft.name = "Blue Hole"
        let form = DiveLogbookEditorFormModel(draft: draft)
        #expect(form.validationIssues.isEmpty)
        #expect(form.isValid)
        #expect(form.makeDraft() == draft)
        #expect(form.startPressureValidationMessage == nil)
        #expect(form.endPressureValidationMessage == nil)
        #expect(form.durationValidationMessage == nil)
        #expect(form.averageDepthValidationMessage == nil)
        #expect(form.scrOverrideValidationMessage == nil)
    }

    @Test("Invalid numeric fields produce inline messages and block saving")
    func invalidNumericFields() {
        var draft = DiveLogbookDraft()
        draft.diveNumber = "not a number"
        draft.airTemperature = "hot"
        draft.startPressureText = "abc"
        draft.endPressureText = "0"
        draft.durationText = "soon"
        draft.averageDepthText = "-3"
        draft.scrOverrideText = "fast"
        let form = DiveLogbookEditorFormModel(draft: draft)

        #expect(
            form.validationIssues == [
                .invalidDiveNumber,
                .invalidAirTemperature,
                .invalidStartPressure,
                .invalidEndPressure,
                .invalidDuration,
                .invalidAverageDepth,
                .invalidSCR,
            ])
        #expect(form.diveNumberValidationMessage == "Dive number must be a whole number")
        #expect(form.airTemperatureValidationMessage == "Air temperature must be a number")
        #expect(form.startPressureValidationMessage == "Start pressure must be a positive number")
        #expect(form.endPressureValidationMessage == "End pressure must be a positive number")
        #expect(form.durationValidationMessage == "Duration must be mm:ss or seconds")
        #expect(form.averageDepthValidationMessage == "Average depth must be a positive number")
        #expect(form.scrOverrideValidationMessage == "SCR must be a positive number")
        #expect(!form.isValid)
        #expect(form.makeDraft() == nil)
    }

    @Test("Valid numeric inputs accept decimals, comma decimals, mm:ss and seconds")
    func validNumericInputs() {
        var draft = DiveLogbookDraft()
        draft.diveNumber = " 7 "
        draft.airTemperature = " 22.5 "
        draft.startPressureText = "200"
        draft.endPressureText = "50,5"
        draft.durationText = "42:15"
        draft.averageDepthText = "18.4"
        draft.scrOverrideText = "0.8"
        let form = DiveLogbookEditorFormModel(draft: draft)

        #expect(form.isValid)
        #expect(form.makeDraft() == draft)

        draft.durationText = "754"
        #expect(DiveLogbookEditorFormModel(draft: draft).isValid)
    }

    @Test("Partial numeric parses are rejected instead of silently truncated")
    func partialNumericParsesRejected() {
        var draft = DiveLogbookDraft()
        draft.diveNumber = "12abc"
        draft.airTemperature = "25C"
        draft.startPressureText = "200bar"
        draft.averageDepthText = "18.4m"
        let form = DiveLogbookEditorFormModel(draft: draft)

        #expect(
            form.validationIssues == [
                .invalidDiveNumber,
                .invalidAirTemperature,
                .invalidStartPressure,
                .invalidAverageDepth,
            ])
    }

    @Test("Form preserves every logbook and override field in its draft")
    func preservesAllFields() {
        let siteID = UUID()
        let teammateID = UUID()
        let labelID = UUID()
        let equipmentID = UUID()
        let weightCheckID = UUID()
        var draft = DiveLogbookDraft()
        draft.name = "Name"
        draft.diveNumber = "3"
        draft.diveSiteID = siteID
        draft.teammateIDs = [teammateID]
        draft.labelIDs = [labelID]
        draft.notes = "Notes"
        draft.weather = "Sunny"
        draft.visibility = "20"
        draft.airTemperature = "24"
        draft.entry = .boat
        draft.equipmentConfigurationID = equipmentID
        draft.weightCheckID = weightCheckID
        draft.startPressureText = "200"
        draft.endPressureText = "60"
        draft.durationText = "45:00"
        draft.averageDepthText = "20"
        draft.scrOverrideText = "0.9"

        let form = DiveLogbookEditorFormModel(draft: draft)
        form.draft.name = "Edited"
        let result = form.makeDraft()
        draft.name = "Edited"
        #expect(result == draft)
    }

    @Test("Air temperature unit label follows the draft's Display unit")
    func temperatureUnitSymbolFollowsDisplayUnit() {
        var draft = DiveLogbookDraft()
        draft.inputUnitSystem = .metric
        #expect(DiveLogbookEditorFormModel(draft: draft).temperatureUnitSymbol == "°C")
        draft.inputUnitSystem = .imperial
        #expect(DiveLogbookEditorFormModel(draft: draft).temperatureUnitSymbol == "°F")
    }

    @Test("Visibility unit symbol and placeholders follow the draft's Display unit")
    func placeholdersFollowDisplayUnit() {
        var draft = DiveLogbookDraft()
        draft.inputUnitSystem = .metric
        var form = DiveLogbookEditorFormModel(draft: draft)
        #expect(form.visibilityUnitSymbol == "m")
        #expect(form.visibilityPlaceholder == "15")
        #expect(form.airTemperaturePlaceholder == "22")
        #expect(form.startPressurePlaceholder == "200")
        #expect(form.endPressurePlaceholder == "50")
        #expect(form.averageDepthPlaceholder == "18")
        draft.inputUnitSystem = .imperial
        form = DiveLogbookEditorFormModel(draft: draft)
        #expect(form.visibilityUnitSymbol == "ft")
        #expect(form.visibilityPlaceholder == "50")
        #expect(form.airTemperaturePlaceholder == "72")
        #expect(form.startPressurePlaceholder == "3000")
        #expect(form.endPressurePlaceholder == "750")
        #expect(form.averageDepthPlaceholder == "60")
    }

    @Test("Non-numeric visibility is a validation issue")
    func visibilityValidation() {
        var draft = DiveLogbookDraft()
        draft.visibility = "clear"
        #expect(DiveLogbookEditorFormModel(draft: draft).visibilityValidationMessage != nil)
        draft.visibility = "15"
        #expect(DiveLogbookEditorFormModel(draft: draft).visibilityValidationMessage == nil)
    }
}
