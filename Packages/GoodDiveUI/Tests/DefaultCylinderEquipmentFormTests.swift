import Foundation
import Testing
import GoodDiveDomain
@testable import GoodDiveUI

@Suite("Equipment configuration default cylinder")
@MainActor
struct DefaultCylinderEquipmentFormTests {
    @Test("new configurations start from the configured default cylinder preset and count")
    func startsFromConfiguredDefault() async throws {
        let store = InMemoryGoodDiveStore()
        try await store.saveSettings(
            AppSettings(
                defaultCylinder: DefaultCylinder(preset: .fifteenLitre, count: .doubles)
            )
        )
        let model = EquipmentWeightsViewModel(store: store)
        await model.load()

        let form = model.makeConfigurationForm()
        #expect(form.cylinderPreset == .fifteenLitre)
        #expect(form.cylinderCount == .doubles)
        #expect(form.cylinderName == "15 L")

        form.name = "Default doubles kit"
        let saved = try #require(try await model.saveConfiguration(form))
        #expect(saved.cylinderSet?.cylinder.preset == .fifteenLitre)
        #expect(saved.cylinderSet?.count == .doubles)
        #expect(saved.cylinderSet?.cylinder.waterCapacity.millilitres == 15_000)
        #expect(saved.cylinderSet?.cylinder.ratedPressure.millibars == 200_000)
    }

    @Test("direct form init applies the default cylinder, while editing keeps the existing cylinder")
    func directInitAndEditing() throws {
        let defaultCylinder = DefaultCylinder(preset: .al80, count: .doubles)
        let newForm = EquipmentConfigurationFormModel(
            unitSystem: .metric,
            defaultCylinder: defaultCylinder
        )
        #expect(newForm.cylinderPreset == .al80)
        #expect(newForm.cylinderCount == .doubles)
        #expect(newForm.cylinderName == "AL80")
        newForm.name = "AL80 doubles kit"
        let newConfiguration = try #require(newForm.makeConfiguration())
        let descriptor = CylinderPresetCatalog.cylinder(for: .al80)
        #expect(newConfiguration.cylinderSet?.cylinder.preset == .al80)
        #expect(newConfiguration.cylinderSet?.cylinder.waterCapacity == descriptor.waterCapacity)
        #expect(newConfiguration.cylinderSet?.cylinder.ratedPressure == descriptor.ratedPressure)
        #expect(newConfiguration.cylinderSet?.count == .doubles)

        let existing = EquipmentConfiguration(
            id: UUID(),
            createdAt: Date(timeIntervalSince1970: 1_000),
            name: "Existing kit",
            cylinderSet: CylinderPresetCatalog.cylinderSet(
                preset: .twelveLitre,
                count: .single
            )
        )
        let editForm = EquipmentConfigurationFormModel(
            configuration: existing,
            unitSystem: .metric,
            defaultCylinder: defaultCylinder
        )
        #expect(editForm.cylinderPreset == .twelveLitre)
        #expect(editForm.cylinderCount == .single)
    }
}
