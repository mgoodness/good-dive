import Foundation
import Testing
import GoodDiveDomain
@testable import GoodDiveUI

@Suite("Metadata editor forms")
@MainActor
struct MetadataEditorFormTests {
    // MARK: Dive site form

    @Test("Site form requires a non-blank name")
    func siteFormRequiresName() {
        let form = SiteEditorFormModel()
        #expect(form.validationIssues.contains(.missingName))
        #expect(!form.isValid)
        #expect(!form.canSave)
        #expect(form.makeValues() == nil)

        form.name = "   Breakwater  "
        #expect(form.isValid)
        #expect(form.canSave)
        #expect(form.makeValues() == SiteEditorValues(name: "Breakwater", location: nil, coordinates: nil))
    }

    @Test("Site form accepts no coordinates or a complete valid pair")
    func siteFormCoordinates() throws {
        let form = SiteEditorFormModel()
        form.name = "Breakwater"
        #expect(form.makeValues() == SiteEditorValues(name: "Breakwater", location: nil, coordinates: nil))

        form.location = "  Monterey  "
        form.latitudeText = "36.6094"
        form.longitudeText = "-121.8830"
        #expect(form.isValid)
        let values = try #require(form.makeValues())
        #expect(values.location == "Monterey")
        #expect(values.coordinates == GeoCoordinates(
            latitude: Decimal(string: "36.6094")!,
            longitude: Decimal(string: "-121.8830")!
        ))
    }

    @Test("Site form rejects half-entered coordinates instead of dropping them")
    func siteFormHalfCoordinates() {
        let form = SiteEditorFormModel()
        form.name = "Breakwater"
        form.latitudeText = "36.6094"
        #expect(form.validationIssues == [.incompleteCoordinates])
        #expect(form.coordinatesValidationMessage == "Enter both latitude and longitude, or leave both blank.")
        #expect(!form.canSave)
        #expect(form.makeValues() == nil)

        form.latitudeText = ""
        form.longitudeText = "-121.8830"
        #expect(form.validationIssues == [.incompleteCoordinates])
        #expect(!form.canSave)
        #expect(form.makeValues() == nil)
    }

    @Test("Site form rejects non-numeric and partial coordinate input")
    func siteFormNumericCoordinates() {
        let form = SiteEditorFormModel()
        form.name = "Breakwater"
        form.latitudeText = "36.6abc"
        form.longitudeText = "12.3.4"
        #expect(form.validationIssues == [.invalidLatitude, .invalidLongitude])
        #expect(form.latitudeValidationMessage == "Latitude must be a number.")
        #expect(form.longitudeValidationMessage == "Longitude must be a number.")
        #expect(!form.canSave)
        #expect(form.makeValues() == nil)
    }

    @Test("Site form rejects out-of-range coordinates")
    func siteFormCoordinateRanges() {
        let form = SiteEditorFormModel()
        form.name = "Breakwater"
        form.latitudeText = "91"
        form.longitudeText = "181"
        #expect(form.validationIssues == [.latitudeOutOfRange, .longitudeOutOfRange])
        #expect(form.latitudeValidationMessage == "Latitude must be between -90 and 90.")
        #expect(form.longitudeValidationMessage == "Longitude must be between -180 and 180.")
        #expect(!form.canSave)

        form.latitudeText = "-90"
        form.longitudeText = "-180"
        #expect(form.isValid)
        #expect(form.makeValues()?.coordinates == GeoCoordinates(
            latitude: Decimal(string: "-90")!,
            longitude: Decimal(string: "-180")!
        ))
    }

    @Test("Site form prefills an existing site for editing")
    func siteFormPrefill() throws {
        let coordinates = GeoCoordinates(
            latitude: Decimal(string: "36.6094")!,
            longitude: Decimal(string: "-121.8830")!
        )
        let site = DiveSite(
            createdAt: diveUITestReference,
            name: "Breakwater",
            location: "Monterey",
            coordinates: coordinates
        )
        let form = SiteEditorFormModel(site: site)
        #expect(form.name == "Breakwater")
        #expect(form.location == "Monterey")
        #expect(form.latitudeText == "36.6094")
        #expect(form.longitudeText == "-121.883")
        #expect(form.isValid)
        let values = try #require(form.makeValues())
        #expect(values == SiteEditorValues(name: "Breakwater", location: "Monterey", coordinates: coordinates))
    }

    // MARK: Teammate form

    @Test("Teammate form requires a name, folds blank notes to nil and prefills edits")
    func teammateForm() {
        let form = TeammateEditorFormModel()
        #expect(form.validationIssues == [.missingName])
        #expect(form.nameValidationMessage == "Name is required.")
        #expect(!form.canSave)
        #expect(form.makeValues() == nil)

        form.name = "  Sam  "
        form.notes = "  GUE-F  "
        #expect(form.isValid)
        #expect(form.canSave)
        #expect(form.nameValidationMessage == nil)
        #expect(form.makeValues() == TeammateEditorValues(name: "Sam", notes: "GUE-F"))

        form.notes = "   "
        #expect(form.makeValues() == TeammateEditorValues(name: "Sam", notes: nil))

        let teammate = Teammate(
            createdAt: diveUITestReference,
            name: "Sam",
            notes: "GUE-F"
        )
        let editing = TeammateEditorFormModel(teammate: teammate)
        #expect(editing.name == "Sam")
        #expect(editing.notes == "GUE-F")
        #expect(editing.makeValues() == TeammateEditorValues(name: "Sam", notes: "GUE-F"))
    }

    // MARK: Label form

    @Test("Label form requires a name and prefills renames")
    func labelForm() {
        let form = LabelEditorFormModel()
        #expect(form.validationIssues == [.missingName])
        #expect(!form.canSave)
        #expect(form.makeValues() == nil)

        form.name = "  Deep  "
        #expect(form.isValid)
        #expect(form.canSave)
        #expect(form.makeValues() == LabelEditorValues(name: "Deep"))

        let label = Label(createdAt: diveUITestReference, name: "Deep")
        let editing = LabelEditorFormModel(label: label)
        #expect(editing.name == "Deep")
        #expect(editing.makeValues() == LabelEditorValues(name: "Deep"))

        editing.name = "   "
        #expect(editing.validationIssues == [.missingName])
        #expect(editing.nameValidationMessage == "Name is required.")
        #expect(!editing.canSave)
        #expect(editing.makeValues() == nil)
    }
}
