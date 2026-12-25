import Foundation
import Testing
import GoodDiveDomain
@testable import GoodDiveUI

@Suite("Tank volume display")
struct TankVolumeDisplayTests {
    @Test("imperial tank volume shows nominal gas volume in cubic feet, never converted water capacity")
    func imperialTankVolume() {
        let expectations: [(CylinderPreset, String)] = [
            (.al80, "80 ft³"),
            (.al100, "100 ft³"),
            (.hp100, "100 ft³"),
            (.lp85, "85 ft³"),
            (.lp104, "104 ft³"),
        ]
        for (preset, expected) in expectations {
            let cylinder = CylinderPresetCatalog.cylinder(for: preset)
            #expect(DiveDisplayFormat.tankVolume(cylinder, in: .imperial) == expected)
        }

        let al80 = CylinderPresetCatalog.cylinder(for: .al80)
        #expect(DiveDisplayFormat.tankVolume(al80, in: .imperial) != "0.39 ft³")
    }

    @Test("metric tank volume shows water capacity in litres")
    func metricTankVolume() {
        #expect(
            DiveDisplayFormat.tankVolume(
                CylinderPresetCatalog.cylinder(for: .al80),
                in: .metric
            ) == "11.1 L"
        )
        #expect(
            DiveDisplayFormat.tankVolume(
                CylinderPresetCatalog.cylinder(for: .twelveLitre),
                in: .metric
            ) == "12 L"
        )
    }

    @Test("custom cylinder without a stored nominal volume derives gas volume at rated pressure")
    func customTankVolume() {
        let custom = Cylinder(
            name: "Custom AL80",
            waterCapacity: Volume(millilitres: 11_100),
            ratedPressure: UnitConversion.pressure(Decimal(3_000), in: .psi),
            nominalGasVolume: nil,
            preset: .custom
        )
        #expect(DiveDisplayFormat.tankVolume(custom, in: .imperial) == "81 ft³")
        #expect(DiveDisplayFormat.tankVolume(custom, in: .metric) == "11.1 L")

        let empty = Cylinder(
            name: "Empty",
            waterCapacity: Volume(millilitres: 0),
            ratedPressure: Pressure(millibars: 0)
        )
        #expect(DiveDisplayFormat.tankVolume(empty, in: .imperial) == "—")
    }

    @Test("gas supply subtitle combines tank volume, rated pressure and count")
    func gasSupplySubtitle() {
        let al80 = CylinderPresetCatalog.cylinderSet(preset: .al80, count: .single)
        #expect(
            DiveDisplayFormat.gasSupplySubtitle(al80, in: .imperial)
                == "80 ft³ · 3000 psi · Single"
        )

        let d12 = CylinderPresetCatalog.cylinderSet(preset: .twelveLitre, count: .doubles)
        #expect(
            DiveDisplayFormat.gasSupplySubtitle(d12, in: .metric)
                == "24 L · 200 bar · Doubles"
        )

        let d80 = CylinderPresetCatalog.cylinderSet(preset: .al80, count: .doubles)
        #expect(
            DiveDisplayFormat.gasSupplySubtitle(d80, in: .imperial)
                == "160 ft³ · 3000 psi · Doubles"
        )
    }
}
