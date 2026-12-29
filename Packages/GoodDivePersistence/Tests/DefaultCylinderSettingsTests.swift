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
                bodyMass: UnitConversion.mass(Decimal(180), in: .pounds),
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

        @Test("rows written in the old entered-unit shape still load their canonical value")
        func legacyEnteredShapeRows() {
            let settingsRow = AppSettingsEntity()
            settingsRow.bodyMassData = Data(
                #"{"value":180,"unit":"pounds","canonical":{"grams":81647}}"#.utf8
            )
            #expect(settingsRow.toDomain().bodyMass == Mass(grams: 81_647))
        }

        @Test("dive rows written in the old entered-unit shape still load their air temperature")
        func legacyAirTemperatureRow() {
            let diveRow = DiveRecord()
            diveRow.conditionsAirTemperatureData = Data(
                #"{"value":68,"unit":"fahrenheit","canonical":{"centidegreesCelsius":2000}}"#.utf8
            )
            #expect(diveRow.toDomain().conditions.airTemperature == Temperature(centidegreesCelsius: 2_000))
        }

        @Test("dive rows carrying a legacy free-text visibility load without it")
        func legacyVisibilityRow() {
            let diveRow = DiveRecord()
            diveRow.conditionsVisibility = "15 m"
            #expect(diveRow.toDomain().conditions.visibility == nil)

            diveRow.conditionsVisibilityData = try? JSONEncoder().encode(Depth(millimetres: 15_000))
            #expect(diveRow.toDomain().conditions.visibility == Depth(millimetres: 15_000))
        }
    }
#endif
