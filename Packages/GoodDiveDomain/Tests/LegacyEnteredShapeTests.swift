import Foundation
import Testing
import GoodDiveDomain

@Suite("Canonical-only user-entered values (ADR-0009)")
struct LegacyEnteredShapeTests {
    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try JSONDecoder().decode(type, from: Data(json.utf8))
    }

    @Test("body mass encodes canonical only and round-trips")
    func bodyMassRoundTrips() throws {
        let settings = AppSettings(bodyMass: Mass(grams: 81_647))
        let data = try JSONEncoder().encode(settings)
        let json = try #require(String(data: data, encoding: .utf8))
        #expect(!json.contains("\"unit\""))
        #expect(try JSONDecoder().decode(AppSettings.self, from: data) == settings)
    }

    @Test("old-shape body mass (entered unit + canonical) decodes to the same canonical value")
    func legacyBodyMassDecodes() throws {
        let settings = try decode(
            AppSettings.self,
            """
            {"bodyMass":{"value":180,"unit":"pounds","canonical":{"grams":81647}}}
            """)
        #expect(settings.bodyMass == Mass(grams: 81_647))
    }

    @Test("old-shape air temperature decodes to the same canonical value")
    func legacyAirTemperatureDecodes() throws {
        let conditions = try decode(
            DiveConditions.self,
            """
            {"airTemperature":{"value":68,"unit":"fahrenheit","canonical":{"centidegreesCelsius":2000}}}
            """)
        #expect(conditions.airTemperature == Temperature(centidegreesCelsius: 2_000))
    }

    @Test("air temperature round-trips canonical only")
    func airTemperatureRoundTrips() throws {
        let conditions = DiveConditions(airTemperature: Temperature(centidegreesCelsius: 1_850))
        let data = try JSONEncoder().encode(conditions)
        #expect(try JSONDecoder().decode(DiveConditions.self, from: data) == conditions)
    }

    @Test("visibility round-trips as canonical millimetres")
    func visibilityRoundTrips() throws {
        let conditions = DiveConditions(visibility: UnitConversion.depth(50, in: .feet))
        let data = try JSONEncoder().encode(conditions)
        let decoded = try JSONDecoder().decode(DiveConditions.self, from: data)
        #expect(decoded == conditions)
        #expect(decoded.visibility == Depth(millimetres: 15_240))
    }

    @Test("a legacy free-text visibility string is ignored without failing the decode")
    func legacyVisibilityStringIgnored() throws {
        let conditions = try decode(
            DiveConditions.self,
            """
            {"weather":"Sunny","visibility":"15 m","airTemperature":{"centidegreesCelsius":2000}}
            """)
        #expect(conditions.visibility == nil)
        #expect(conditions.weather == "Sunny")
        #expect(conditions.airTemperature == Temperature(centidegreesCelsius: 2_000))
    }

    @Test("a malformed visibility object still fails the decode")
    func malformedVisibilityThrows() {
        #expect(throws: DecodingError.self) {
            try decode(DiveConditions.self, #"{"visibility":{"millimetres":"x"}}"#)
        }
    }
}
