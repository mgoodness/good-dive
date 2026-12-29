import Foundation
import Testing
import GoodDiveDomain

@Suite("Cylinder presets and GUE tank factors")
struct CylinderPresetTests {
    @Test("the eight published cylinder presets carry canonical capacity, rated fill and nominal volume")
    func presetCatalog() {
        #expect(
            CylinderPresetCatalog.presetOrder == [
                .al80, .al100, .hp100, .lp85, .lp104, .elevenLitre, .twelveLitre, .fifteenLitre,
            ]
        )
        for preset in CylinderPresetCatalog.presetOrder {
            let cylinder = CylinderPresetCatalog.cylinder(for: preset)
            #expect(cylinder.preset == preset)
            #expect(cylinder.waterCapacity.millilitres > 0)
            #expect(cylinder.ratedPressure.millibars > 0)
            #expect(cylinder.nominalGasVolume != nil)
            #expect(cylinder.nominalGasVolume?.millilitres ?? 0 > 0)
        }

        #expect(
            CylinderPresetCatalog.cylinder(for: .twelveLitre).waterCapacity
                == Volume(millilitres: 12_000)
        )
        #expect(
            CylinderPresetCatalog.cylinder(for: .twelveLitre).ratedPressure
                == Pressure(millibars: 200_000)
        )
        #expect(
            CylinderPresetCatalog.cylinder(for: .al80).ratedPressure
                == UnitConversion.pressure(Decimal(3_000), in: .psi)
        )
        #expect(
            CylinderPresetCatalog.cylinder(for: .hp100).ratedPressure
                == UnitConversion.pressure(Decimal(3_442), in: .psi)
        )
        #expect(
            CylinderPresetCatalog.cylinder(for: .lp85).ratedPressure
                == UnitConversion.pressure(Decimal(2_640), in: .psi)
        )

        let custom = CylinderPresetCatalog.cylinder(for: .custom)
        #expect(custom.preset == .custom)
        #expect(custom.gueTankFactor == nil)
    }

    @Test("every published preset matches its audited manufacturer values and GUE tank factor")
    func presetAudit() {
        let psi: (Int) -> Pressure = { UnitConversion.pressure(Decimal($0), in: .psi) }
        let bar: (Int) -> Pressure = { UnitConversion.pressure(Decimal($0), in: .bar) }
        let cubicFeet: (Int) -> Volume = { UnitConversion.volume(Decimal($0), in: .cubicFeet) }
        let litres: (Int64) -> Volume = { Volume(millilitres: $0 * 1_000) }

        let expected: [(CylinderPreset, Int64, Pressure, Volume, GUETankFactor?)] = [
            (.al80, 11_100, psi(3_000), cubicFeet(80), GUETankFactor(hundredths: 250)),
            (.al100, 13_200, psi(3_300), cubicFeet(100), nil),
            (.hp100, 12_900, psi(3_442), cubicFeet(100), GUETankFactor(hundredths: 300)),
            (.lp85, 13_200, psi(2_640), cubicFeet(85), nil),
            (.lp104, 14_600, psi(2_640), cubicFeet(104), GUETankFactor(hundredths: 400)),
            (.elevenLitre, 11_000, bar(200), litres(2_200), nil),
            (.twelveLitre, 12_000, bar(200), litres(2_400), nil),
            (.fifteenLitre, 15_000, bar(200), litres(3_000), nil),
        ]

        for (preset, waterMillilitres, ratedPressure, nominalVolume, storedFactor) in expected {
            let cylinder = CylinderPresetCatalog.cylinder(for: preset)
            #expect(cylinder.waterCapacity.millilitres == waterMillilitres)
            #expect(cylinder.ratedPressure == ratedPressure)
            #expect(cylinder.nominalGasVolume == nominalVolume)
            #expect(cylinder.gueTankFactor == storedFactor)
        }

        #expect(
            CylinderPresetCatalog.gueTankFactor(for: CylinderPresetCatalog.cylinder(for: .al80))
                == GUETankFactor(hundredths: 250))
        #expect(
            CylinderPresetCatalog.gueTankFactor(for: CylinderPresetCatalog.cylinder(for: .al100))
                == GUETankFactor(hundredths: 303))
        #expect(
            CylinderPresetCatalog.gueTankFactor(for: CylinderPresetCatalog.cylinder(for: .hp100))
                == GUETankFactor(hundredths: 300))
        #expect(
            CylinderPresetCatalog.gueTankFactor(for: CylinderPresetCatalog.cylinder(for: .lp85))
                == GUETankFactor(hundredths: 322))
        #expect(
            CylinderPresetCatalog.gueTankFactor(for: CylinderPresetCatalog.cylinder(for: .lp104))
                == GUETankFactor(hundredths: 400))

        #expect(
            CylinderPresetCatalog.tankFactor(for: CylinderPresetCatalog.cylinderSet(preset: .al80, count: .single))
                .hundredths == 250)
        #expect(
            CylinderPresetCatalog.tankFactor(for: CylinderPresetCatalog.cylinderSet(preset: .al80, count: .doubles))
                .hundredths == 500)
        #expect(
            CylinderPresetCatalog.tankFactor(for: CylinderPresetCatalog.cylinderSet(preset: .hp100, count: .single))
                .hundredths == 300)
        #expect(
            CylinderPresetCatalog.tankFactor(for: CylinderPresetCatalog.cylinderSet(preset: .hp100, count: .doubles))
                .hundredths == 600)
        #expect(
            CylinderPresetCatalog.tankFactor(for: CylinderPresetCatalog.cylinderSet(preset: .lp104, count: .single))
                .hundredths == 400)
        #expect(
            CylinderPresetCatalog.tankFactor(for: CylinderPresetCatalog.cylinderSet(preset: .lp104, count: .doubles))
                .hundredths == 800)
    }

    @Test("nominal gas volume resolves stored preset values and derives custom cylinders at rated pressure")
    func resolvedNominalGasVolume() {
        for preset in CylinderPresetCatalog.presetOrder {
            let cylinder = CylinderPresetCatalog.cylinder(for: preset)
            #expect(
                CylinderPresetCatalog.resolvedNominalGasVolume(for: cylinder)
                    == cylinder.nominalGasVolume
            )
        }

        let custom = Cylinder(
            name: "Custom AL80",
            waterCapacity: Volume(millilitres: 11_100),
            ratedPressure: UnitConversion.pressure(Decimal(3_000), in: .psi),
            nominalGasVolume: nil,
            preset: .custom
        )
        let resolved = CylinderPresetCatalog.resolvedNominalGasVolume(for: custom)
        #expect(resolved != nil)
        if let resolved {
            #expect(
                UnitConversion.displayVolume(
                    resolved,
                    in: .cubicFeet,
                    roundingIncrement: Decimal(1)
                ) == Decimal(81)
            )
        }

        let emptyWater = Cylinder(
            name: "Empty",
            waterCapacity: Volume(millilitres: 0),
            ratedPressure: UnitConversion.pressure(Decimal(200), in: .bar)
        )
        #expect(CylinderPresetCatalog.resolvedNominalGasVolume(for: emptyWater) == nil)

        let emptyPressure = Cylinder(
            name: "No pressure",
            waterCapacity: Volume(millilitres: 12_000),
            ratedPressure: Pressure(millibars: 0)
        )
        #expect(CylinderPresetCatalog.resolvedNominalGasVolume(for: emptyPressure) == nil)
    }

    @Test("imperial tank gas volume text shares rounding and missing-value handling across labels and displays")
    func imperialTankGasVolumeText() {
        let al80 = CylinderPresetCatalog.cylinder(for: .al80)
        #expect(CylinderPresetCatalog.tankGasVolumeText(for: al80) == "80 ft³")
        #expect(CylinderPresetCatalog.tankGasVolumeText(for: al80, count: .doubles) == "160 ft³")

        let custom = Cylinder(
            name: "Custom AL80",
            waterCapacity: Volume(millilitres: 11_100),
            ratedPressure: UnitConversion.pressure(Decimal(3_000), in: .psi),
            nominalGasVolume: nil,
            preset: .custom
        )
        #expect(CylinderPresetCatalog.tankGasVolumeText(for: custom) == "81 ft³")

        let empty = Cylinder(
            name: "Empty",
            waterCapacity: Volume(millilitres: 0),
            ratedPressure: Pressure(millibars: 0)
        )
        #expect(CylinderPresetCatalog.tankGasVolumeText(for: empty) == "—")

        let tinyNegative = Cylinder(
            name: "Tiny negative",
            waterCapacity: Volume(millilitres: 12_000),
            ratedPressure: Pressure(millibars: 200_000),
            nominalGasVolume: Volume(millilitres: -1)
        )
        #expect(CylinderPresetCatalog.tankGasVolumeText(for: tinyNegative) == "0 ft³")
    }

    @Test("GUE published tank factors are stored rounded; others derive from rated ft³ ÷ rated psi × 100")
    func tankFactors() {
        let al80 = CylinderPresetCatalog.cylinder(for: .al80)
        let hp100 = CylinderPresetCatalog.cylinder(for: .hp100)
        let lp104 = CylinderPresetCatalog.cylinder(for: .lp104)
        let lp85 = CylinderPresetCatalog.cylinder(for: .lp85)
        let al100 = CylinderPresetCatalog.cylinder(for: .al100)

        #expect(al80.gueTankFactor == GUETankFactor(hundredths: 250))
        #expect(hp100.gueTankFactor == GUETankFactor(hundredths: 300))
        #expect(lp104.gueTankFactor == GUETankFactor(hundredths: 400))
        #expect(lp85.gueTankFactor == nil)
        #expect(al100.gueTankFactor == nil)

        #expect(CylinderPresetCatalog.gueTankFactor(for: al80) == GUETankFactor(hundredths: 250))
        #expect(CylinderPresetCatalog.gueTankFactor(for: hp100) == GUETankFactor(hundredths: 300))
        #expect(CylinderPresetCatalog.gueTankFactor(for: lp104) == GUETankFactor(hundredths: 400))
        // 85 / 2640 x 100 = 3.2196... -> 3.22 on the hundredths grid.
        #expect(CylinderPresetCatalog.gueTankFactor(for: lp85) == GUETankFactor(hundredths: 322))
        // 100 / 3300 x 100 = 3.0303... -> 3.03.
        #expect(CylinderPresetCatalog.gueTankFactor(for: al100) == GUETankFactor(hundredths: 303))

        let exactLP85 = CylinderPresetCatalog.exactTankFactor(for: lp85)
        #expect(exactLP85 > Decimal(string: "3.2196")!)
        #expect(exactLP85 < Decimal(string: "3.2197")!)

        let derivedCustom = Cylinder(
            name: "80/3000",
            waterCapacity: Volume(millilitres: 11_100),
            ratedPressure: UnitConversion.pressure(Decimal(3_000), in: .psi),
            nominalGasVolume: UnitConversion.volume(Decimal(80), in: .cubicFeet),
            preset: .custom,
            gueTankFactor: nil
        )
        // 80 / 3000 x 100 = 2.666... -> 2.67.
        #expect(CylinderPresetCatalog.gueTankFactor(for: derivedCustom) == GUETankFactor(hundredths: 267))
    }

    @Test("doubles double the GUE tank factor and water capacity, and rated-pressure fill is used")
    func doublesDoubleFactorAndFillIsRated() {
        for preset in [CylinderPreset.al80, .hp100, .lp104] {
            let single = CylinderPresetCatalog.cylinderSet(preset: preset, count: .single)
            let doubles = CylinderPresetCatalog.cylinderSet(preset: preset, count: .doubles)
            let singleFactor = CylinderPresetCatalog.tankFactor(for: single)
            let doubleFactor = CylinderPresetCatalog.tankFactor(for: doubles)
            #expect(doubleFactor.hundredths == singleFactor.hundredths * 2)
            #expect(
                CylinderGasConversion.fillPressureNative(cylinderSet: single, unitSystem: .imperial)
                    == CylinderGasConversion.fillPressureNative(cylinderSet: doubles, unitSystem: .imperial)
            )
            #expect(CylinderPresetCatalog.fillPressure(for: doubles) == doubles.cylinder.ratedPressure)
        }

        let d12 = CylinderPresetCatalog.cylinderSet(preset: .twelveLitre, count: .doubles)
        let volume = CylinderGasConversion.volume(
            forPressure: CylinderPresetCatalog.fillPressure(for: d12),
            cylinderSet: d12,
            unitSystem: .metric
        )
        #expect(volume == Volume(millilitres: 4_800_000))
    }

    @Test("base names omit the volume suffix used in full display labels")
    func presetBaseNames() {
        #expect(CylinderPresetCatalog.baseName(preset: .twelveLitre, count: .single) == "12 L")
        #expect(CylinderPresetCatalog.baseName(preset: .twelveLitre, count: .doubles) == "D12")
        #expect(CylinderPresetCatalog.baseName(preset: .elevenLitre, count: .doubles) == "D11")
        #expect(CylinderPresetCatalog.baseName(preset: .fifteenLitre, count: .doubles) == "D15")
        #expect(CylinderPresetCatalog.baseName(preset: .al80, count: .single) == "AL80")
        #expect(CylinderPresetCatalog.baseName(preset: .al80, count: .doubles) == "D80")
        #expect(CylinderPresetCatalog.baseName(preset: .hp100, count: .single) == "HP100")
        #expect(CylinderPresetCatalog.baseName(preset: .hp100, count: .doubles) == "DHP100")
        #expect(CylinderPresetCatalog.baseName(preset: .lp85, count: .doubles) == "DLP85")
        #expect(CylinderPresetCatalog.label(preset: .al80, count: .single, unitSystem: .imperial) == "AL80 (80 ft³)")
    }

    @Test("preset display labels combine preset names, counts and unit suffixes from one table")
    func presetDisplayLabels() {
        #expect(CylinderPresetCatalog.label(preset: .twelveLitre, count: .single, unitSystem: .metric) == "12 L")
        #expect(CylinderPresetCatalog.label(preset: .twelveLitre, count: .doubles, unitSystem: .metric) == "D12 (24 L)")
        #expect(CylinderPresetCatalog.label(preset: .al80, count: .single, unitSystem: .imperial) == "AL80 (80 ft³)")
        #expect(
            CylinderPresetCatalog.label(preset: .hp100, count: .doubles, unitSystem: .imperial) == "DHP100 (200 ft³)")
        #expect(CylinderPresetCatalog.label(preset: .hp100, count: .single, unitSystem: .imperial) == "HP100 (100 ft³)")
        #expect(CylinderPresetCatalog.label(preset: .lp85, count: .single, unitSystem: .imperial) == "LP85 (85 ft³)")
        #expect(CylinderPresetCatalog.label(preset: .lp104, count: .single, unitSystem: .imperial) == "LP104 (104 ft³)")
        #expect(CylinderPresetCatalog.label(preset: .al100, count: .single, unitSystem: .imperial) == "AL100 (100 ft³)")
        #expect(CylinderPresetCatalog.label(preset: .al80, count: .single, unitSystem: .metric) == "AL80 (11.1 L)")
        #expect(CylinderPresetCatalog.label(preset: .hp100, count: .doubles, unitSystem: .metric) == "DHP100 (25.8 L)")
        #expect(
            CylinderPresetCatalog.label(preset: .elevenLitre, count: .doubles, unitSystem: .imperial) == "D11 (22 L)")
        #expect(CylinderPresetCatalog.label(preset: .custom, count: .single, unitSystem: .metric) == "Custom")
        #expect(CylinderPresetCatalog.label(preset: .custom, count: .doubles, unitSystem: .metric) == "2× Custom")
        #expect(CylinderPresetCatalog.presetTitle(.al80) == "AL80")
        #expect(CylinderPresetCatalog.presetTitle(.twelveLitre) == "12 L")
        #expect(CylinderPresetCatalog.presetTitle(.hp100) == "HP100")
        #expect(CylinderPresetCatalog.presetTitle(.custom) == "Custom")
    }

    @Test("tank labels resolve to published presets only when identifiable")
    func presetMatchingNames() {
        #expect(CylinderPresetCatalog.preset(matchingName: "AL80") == .al80)
        #expect(CylinderPresetCatalog.preset(matchingName: "80") == .al80)
        #expect(CylinderPresetCatalog.preset(matchingName: "12") == .twelveLitre)
        #expect(CylinderPresetCatalog.preset(matchingName: "12 L") == .twelveLitre)
        #expect(CylinderPresetCatalog.preset(matchingName: "15L") == .fifteenLitre)
        #expect(CylinderPresetCatalog.preset(matchingName: "T1") == nil)
        #expect(CylinderPresetCatalog.preset(matchingName: nil) == nil)
        #expect(CylinderPresetCatalog.preset(matchingName: "  ") == nil)
    }
}
