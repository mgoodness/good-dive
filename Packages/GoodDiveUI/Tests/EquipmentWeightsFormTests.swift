import Foundation
import Testing
import GoodDiveDomain
@testable import GoodDiveUI

@Suite("Equipment configuration form")
@MainActor
struct EquipmentConfigurationFormTests {
    @Test("Builds and saves a full configuration with cylinder set, suit, rig and accessories")
    func savesFullConfiguration() async throws {
        let store = InMemoryGoodDiveStore()
        let form = EquipmentConfigurationFormModel()
        form.name = "D12 · Drysuit · Steel plate"
        form.includesCylinderSet = true
        form.cylinderName = "12 L"
        form.cylinderCount = .doubles
        form.waterCapacityText = "12"
        form.ratedPressureText = "200"
        form.valveConnection = .din
        form.hasIsolationManifold = true
        form.includesExposureSuit = true
        form.suitKind = .drysuit
        form.undergarmentName = "Thermal"
        form.undergarmentThicknessText = "400"
        form.includesRig = true
        form.rigName = "Halcyon DIR"
        form.backplateMaterial = .stainlessSteel
        form.wingName = "Eclipse 30"
        form.harnessName = "DIR harness"
        form.addAccessory(name: "Halcyon Explorer 9", category: .canisterLight)
        form.addAccessory(name: "Nauticam", category: .camera)

        #expect(form.validationIssues.isEmpty)
        let saved = try await form.save(using: store)

        #expect(saved.name == "D12 · Drysuit · Steel plate")
        let cylinderSet = try #require(saved.cylinderSet)
        #expect(cylinderSet.cylinder.name == "12 L")
        #expect(cylinderSet.cylinder.waterCapacity.millilitres == 12_000)
        #expect(cylinderSet.cylinder.ratedPressure.millibars == 200_000)
        #expect(cylinderSet.count == .doubles)
        #expect(
            cylinderSet.valveConfiguration
                == ValveConfiguration(
                    connection: .din,
                    hasIsolationManifold: true
                ))

        let suit = try #require(saved.exposureSuit)
        #expect(suit.kind == .drysuit)
        #expect(suit.thicknessMillimetres == nil)
        #expect(suit.undergarment == Undergarment(name: "Thermal", thicknessMillimetres: 400))

        let rig = try #require(saved.rig)
        #expect(rig.name == "Halcyon DIR")
        #expect(rig.backplateMaterial == .stainlessSteel)
        #expect(rig.wing == "Eclipse 30")
        #expect(rig.harness == "DIR harness")

        #expect(saved.accessories.map(\.name) == ["Halcyon Explorer 9", "Nauticam"])
        #expect(saved.accessories.map(\.category) == [.canisterLight, .camera])
        #expect(try await store.equipmentConfiguration(id: saved.id) == saved)
    }

    @Test("Requires a name and valid cylinder / wetsuit values")
    func validationIssues() {
        let form = EquipmentConfigurationFormModel()
        form.name = "   "
        form.includesCylinderSet = true
        form.cylinderName = ""
        form.waterCapacityText = "abc"
        form.ratedPressureText = "0"
        form.includesExposureSuit = true
        form.suitKind = .wetsuit
        form.wetsuitThicknessText = ""

        #expect(form.validationIssues.contains(.missingName))
        #expect(form.validationIssues.contains(.missingCylinderName))
        #expect(form.validationIssues.contains(.invalidCylinderCapacity))
        #expect(form.validationIssues.contains(.invalidCylinderPressure))
        #expect(form.validationIssues.contains(.missingWetsuitThickness))
    }

    @Test("Validation issues map to inline field messages")
    func validationMessagesMapToFields() {
        let form = EquipmentConfigurationFormModel()
        form.name = "   "
        form.includesCylinderSet = true
        form.cylinderName = ""
        form.waterCapacityText = "abc"
        form.ratedPressureText = "0"

        #expect(form.nameValidationMessage == "Configuration name is required.")
        #expect(form.cylinderNameValidationMessage == "Cylinder name is required.")
        #expect(form.waterCapacityValidationMessage == "Enter a positive water capacity.")
        #expect(form.ratedPressureValidationMessage == "Enter a positive rated pressure.")
        #expect(form.wetsuitThicknessValidationMessage == nil)
        #expect(form.undergarmentThicknessValidationMessage == nil)

        form.includesExposureSuit = true
        form.suitKind = .wetsuit
        form.wetsuitThicknessText = ""
        #expect(form.wetsuitThicknessValidationMessage == "Enter a wetsuit thickness in millimetres.")
        #expect(form.undergarmentThicknessValidationMessage == nil)

        form.suitKind = .drysuit
        form.undergarmentThicknessText = "abc"
        #expect(form.wetsuitThicknessValidationMessage == nil)
        #expect(
            form.undergarmentThicknessValidationMessage
                == "Enter a positive undergarment thickness or leave it blank."
        )

        form.undergarmentThicknessText = "  "
        #expect(form.undergarmentThicknessValidationMessage == nil)

        form.includesExposureSuit = false
        #expect(form.wetsuitThicknessValidationMessage == nil)
        #expect(form.undergarmentThicknessValidationMessage == nil)

        form.includesCylinderSet = false
        #expect(form.cylinderNameValidationMessage == nil)
        #expect(form.waterCapacityValidationMessage == nil)
        #expect(form.ratedPressureValidationMessage == nil)

        form.name = "D12"
        #expect(form.nameValidationMessage == nil)
        #expect(form.isValid)
    }

    @Test("Imperial cylinder fields edit water capacity in litres and preserve the canonical HP100 preset on save")
    func imperialCylinderPreservesCanonical() throws {
        let descriptor = CylinderPresetCatalog.cylinder(for: .hp100)
        let existing = EquipmentConfiguration(
            id: UUID(),
            createdAt: Date(timeIntervalSince1970: 1_000),
            name: "HP100 kit",
            cylinderSet: CylinderPresetCatalog.cylinderSet(preset: .hp100, count: .single)
        )
        let form = EquipmentConfigurationFormModel(
            configuration: existing,
            unitSystem: .imperial
        )
        #expect(form.waterCapacityText == "12.9")
        #expect(form.ratedPressureText == "3442")
        #expect(form.waterCapacityUnitSymbol == "L")
        form.name = "HP100 kit edited"
        let saved = try #require(form.makeConfiguration())
        let cylinder = try #require(saved.cylinderSet?.cylinder)
        #expect(cylinder.waterCapacity == descriptor.waterCapacity)
        #expect(cylinder.ratedPressure == descriptor.ratedPressure)
        #expect(cylinder.preset == .hp100)
        #expect(cylinder.gueTankFactor == descriptor.gueTankFactor)

        let newForm = EquipmentConfigurationFormModel(unitSystem: .imperial)
        newForm.name = "New HP100"
        newForm.applyCylinderPreset(.hp100)
        #expect(newForm.waterCapacityText == "12.9")
        #expect(newForm.ratedPressureText == "3442")
        let newSaved = try #require(newForm.makeConfiguration())
        #expect(newSaved.cylinderSet?.cylinder.waterCapacity == descriptor.waterCapacity)
        #expect(newSaved.cylinderSet?.cylinder.preset == .hp100)

        newForm.waterCapacityText = "14"
        newForm.ratedPressureText = "3000"
        let edited = try #require(newForm.makeConfiguration())
        let editedCylinder = try #require(edited.cylinderSet?.cylinder)
        #expect(editedCylinder.waterCapacity == Volume(millilitres: 14_000))
        #expect(editedCylinder.ratedPressure == UnitConversion.pressure(Decimal(3_000), in: .psi))
        #expect(editedCylinder.preset == .custom)
        #expect(editedCylinder.nominalGasVolume == nil)
    }

    @Test("Editing an existing configuration keeps its identity")
    func editingPreservesIdentity() async throws {
        let store = InMemoryGoodDiveStore()
        let existing = EquipmentConfiguration(
            id: UUID(),
            createdAt: Date(timeIntervalSince1970: 1_000),
            name: "Old name"
        )
        try await store.saveEquipmentConfiguration(existing)

        let form = EquipmentConfigurationFormModel(configuration: existing)
        form.name = "New name"
        form.includesCylinderSet = false
        let saved = try await form.save(using: store)

        #expect(saved.id == existing.id)
        #expect(saved.createdAt == existing.createdAt)
        #expect(saved.name == "New name")
        #expect(saved.cylinderSet == nil)
    }
}
