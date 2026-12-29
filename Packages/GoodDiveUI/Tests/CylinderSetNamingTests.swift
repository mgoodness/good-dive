import Testing
import GoodDiveDomain
@testable import GoodDiveUI

@Suite("Cylinder set display naming")
struct CylinderSetNamingTests {
    @Test("labels cylinder presets consistently across units and counts")
    func labels() {
        #expect(CylinderPresetCatalog.label(preset: .twelveLitre, count: .single, unitSystem: .metric) == "12 L")
        #expect(CylinderPresetCatalog.label(preset: .twelveLitre, count: .doubles, unitSystem: .metric) == "D12 (24 L)")
        #expect(CylinderPresetCatalog.label(preset: .al80, count: .single, unitSystem: .imperial) == "AL80 (80 ft³)")
        #expect(
            CylinderPresetCatalog.label(preset: .hp100, count: .doubles, unitSystem: .imperial) == "DHP100 (200 ft³)")
        #expect(CylinderPresetCatalog.label(preset: .al80, count: .single, unitSystem: .metric) == "AL80 (11.1 L)")
        #expect(CylinderPresetCatalog.label(preset: .hp100, count: .doubles, unitSystem: .metric) == "DHP100 (25.8 L)")
        #expect(
            CylinderPresetCatalog.label(preset: .elevenLitre, count: .doubles, unitSystem: .imperial) == "D11 (22 L)")
        #expect(CylinderPresetCatalog.label(preset: .al100, count: .doubles, unitSystem: .metric) == "DAL100 (26.4 L)")
        #expect(CylinderPresetCatalog.label(preset: .lp85, count: .single, unitSystem: .imperial) == "LP85 (85 ft³)")
        #expect(CylinderPresetCatalog.presetTitle(.al80) == "AL80")
        #expect(CylinderPresetCatalog.presetTitle(.twelveLitre) == "12 L")
        #expect(CylinderPresetCatalog.presetTitle(.hp100) == "HP100")
        #expect(CylinderPresetCatalog.presetTitle(.custom) == "Custom")
    }
}
