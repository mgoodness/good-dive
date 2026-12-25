#if canImport(SwiftData)
import Foundation
import SwiftData
import Testing
import GoodDiveDomain
@testable import GoodDivePersistence

@Suite("Default cylinder settings persistence")
struct DefaultCylinderSettingsTests {
    @Test("SwiftData settings round-trip a configured default cylinder")
    func swiftDataRoundTrip() async throws {
        let store = try SwiftDataGoodDiveStore.inMemory()
        let settings = AppSettings(
            displayUnitSystem: .imperial,
            bodyMass: EnteredMass(value: Decimal(180), unit: .pounds),
            teamSize: 2,
            defaultCylinder: DefaultCylinder(preset: .hp100, count: .doubles),
            hasExplicitDefaultCylinder: true
        )
        try await store.saveSettings(settings)
        #expect(try await store.settings() == settings)

        var updated = settings
        updated.defaultCylinder = DefaultCylinder(preset: .al80, count: .single)
        updated.hasExplicitDefaultCylinder = false
        try await store.saveSettings(updated)
        #expect(try await store.settings() == updated)
    }

    @Test("existing settings rows without the new fields fall back to 12 L single")
    func existingRowDefaults() {
        let entity = AppSettingsEntity()
        let settings = entity.toDomain()
        #expect(settings.defaultCylinder == DefaultCylinder(preset: .twelveLitre, count: .single))
        #expect(settings.defaultCylinder == .fallback)
        #expect(settings.hasExplicitDefaultCylinder == false)
    }
}
#endif
