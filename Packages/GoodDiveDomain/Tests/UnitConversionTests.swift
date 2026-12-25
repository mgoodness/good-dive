import Foundation
import Testing
import GoodDiveDomain

private func decimal(_ literal: String) -> Decimal {
    Decimal(string: literal)!
}

@Suite("UnitConversion")
struct UnitConversionTests {
    @Test("canonical quantities store fixed-point integers in SI units")
    func canonicalFixedPointStorage() {
        #expect(Depth(millimetres: 30_500).millimetres == 30_500)
        #expect(Pressure(millibars: 200_000).millibars == 200_000)
        #expect(Temperature(centidegreesCelsius: -4_050).centidegreesCelsius == -4_050)
        #expect(Volume(millilitres: 12_000).millilitres == 12_000)
        #expect(Mass(grams: 12_000).grams == 12_000)
    }

    @Test("depth converts with the exact 1 ft = 0.3048 m factor")
    func depthConversionUsesExactFactor() {
        #expect(UnitConversion.depth(decimal("30.5"), in: .metres) == Depth(millimetres: 30_500))
        #expect(UnitConversion.depth(Decimal(1), in: .feet) == Depth(millimetres: 305))
        #expect(UnitConversion.depth(Decimal(5), in: .feet) == Depth(millimetres: 1_524))
        #expect(UnitConversion.depth(Decimal(1_000_000), in: .feet) == Depth(millimetres: 304_800_000))
    }

    @Test("pressure converts with the exact 1 psi = 0.0689475729 bar factor")
    func pressureConversionUsesExactFactor() {
        #expect(UnitConversion.pressure(decimal("200.5"), in: .bar) == Pressure(millibars: 200_500))
        #expect(UnitConversion.pressure(Decimal(1), in: .psi) == Pressure(millibars: 69))
        #expect(UnitConversion.pressure(Decimal(100), in: .psi) == Pressure(millibars: 6_895))
        #expect(UnitConversion.pressure(Decimal(3_000), in: .psi) == Pressure(millibars: 206_843))
        #expect(UnitConversion.pressure(Decimal(10_000_000), in: .psi) == Pressure(millibars: 689_475_729))
    }

    @Test("temperature converts with the exact linear °F ↔ °C relation")
    func temperatureConversionIsLinear() {
        #expect(UnitConversion.temperature(decimal("-40.5"), in: .celsius) == Temperature(centidegreesCelsius: -4_050))
        #expect(UnitConversion.temperature(Decimal(0), in: .celsius) == Temperature(centidegreesCelsius: 0))
        #expect(UnitConversion.temperature(Decimal(32), in: .fahrenheit) == Temperature(centidegreesCelsius: 0))
        #expect(UnitConversion.temperature(Decimal(68), in: .fahrenheit) == Temperature(centidegreesCelsius: 2_000))
        #expect(UnitConversion.temperature(Decimal(212), in: .fahrenheit) == Temperature(centidegreesCelsius: 10_000))
        #expect(UnitConversion.temperature(decimal("98.6"), in: .fahrenheit) == Temperature(centidegreesCelsius: 3_700))
        #expect(UnitConversion.temperature(Decimal(-40), in: .fahrenheit) == Temperature(centidegreesCelsius: -4_000))
        #expect(UnitConversion.temperature(Decimal(70), in: .fahrenheit) == Temperature(centidegreesCelsius: 2_111))
    }

    @Test("volume converts with the exact 1 ft = 0.3048 m derived cubic-foot factor")
    func volumeConversionUsesExactFactor() {
        #expect(UnitConversion.volume(decimal("12.5"), in: .litres) == Volume(millilitres: 12_500))
        #expect(UnitConversion.volume(Decimal(1), in: .cubicFeet) == Volume(millilitres: 28_317))
        #expect(UnitConversion.volume(decimal("2.5"), in: .cubicFeet) == Volume(millilitres: 70_792))
        #expect(UnitConversion.volume(Decimal(1_000_000), in: .cubicFeet) == Volume(millilitres: 28_316_846_592))
    }

    @Test("mass converts with the exact 1 lb = 0.45359237 kg factor")
    func massConversionUsesExactFactor() {
        #expect(UnitConversion.mass(decimal("12.5"), in: .kilograms) == Mass(grams: 12_500))
        #expect(UnitConversion.mass(Decimal(1), in: .pounds) == Mass(grams: 454))
        #expect(UnitConversion.mass(Decimal(10), in: .pounds) == Mass(grams: 4_536))
        #expect(UnitConversion.mass(Decimal(20), in: .pounds) == Mass(grams: 9_072))
        #expect(UnitConversion.mass(Decimal(100_000), in: .pounds) == Mass(grams: 45_359_237))
    }

    @Test("depth round-trips through canonical fixed point and rounds for display only")
    func depthRoundTripsAndRoundsForDisplay() {
        let imperial = UnitConversion.depth(Decimal(100), in: .feet)
        #expect(UnitConversion.value(of: imperial, in: .feet) == Decimal(100))
        #expect(UnitConversion.displayDepth(imperial, in: .feet, roundingIncrement: Decimal(1)) == Decimal(100))

        // 30.48 m displayed to 0.1 m rounds to 30.5 m without changing the canonical value.
        #expect(UnitConversion.displayDepth(imperial, in: .metres, roundingIncrement: decimal("0.1")) == decimal("30.5"))
        #expect(UnitConversion.displayDepth(imperial, in: .metres, roundingIncrement: Decimal(1)) == Decimal(30))
        #expect(imperial == Depth(millimetres: 30_480))

        let metric = UnitConversion.depth(decimal("30.5"), in: .metres)
        #expect(UnitConversion.displayDepth(metric, in: .metres, roundingIncrement: decimal("0.1")) == decimal("30.5"))
        #expect(UnitConversion.displayDepth(metric, in: .feet, roundingIncrement: Decimal(1)) == Decimal(100))
    }

    @Test("pressure round-trips through canonical fixed point and rounds for display only")
    func pressureRoundTripsAndRoundsForDisplay() {
        let psi = UnitConversion.pressure(Decimal(3_000), in: .psi)
        #expect(UnitConversion.displayPressure(psi, in: .psi, roundingIncrement: Decimal(1)) == Decimal(3_000))
        #expect(UnitConversion.displayPressure(psi, in: .bar, roundingIncrement: decimal("0.1")) == decimal("206.8"))
        #expect(psi == Pressure(millibars: 206_843))

        let bar = Pressure(millibars: 200_000)
        #expect(UnitConversion.value(of: bar, in: .bar) == Decimal(200))
        #expect(UnitConversion.displayPressure(bar, in: .psi, roundingIncrement: Decimal(1)) == Decimal(2_901))
        #expect(UnitConversion.displayPressure(bar, in: .psi, roundingIncrement: decimal("0.1")) == decimal("2900.8"))

        let exactFactor = Pressure(millibars: 689_475_729)
        #expect(UnitConversion.displayPressure(exactFactor, in: .psi, roundingIncrement: Decimal(1)) == Decimal(10_000_000))
    }

    @Test("temperature round-trips through canonical fixed point and rounds for display only")
    func temperatureRoundTripsAndRoundsForDisplay() {
        let bodyTemp = UnitConversion.temperature(decimal("37"), in: .celsius)
        #expect(UnitConversion.value(of: bodyTemp, in: .celsius) == Decimal(37))
        #expect(UnitConversion.displayTemperature(bodyTemp, in: .fahrenheit, roundingIncrement: decimal("0.1")) == decimal("98.6"))
        #expect(bodyTemp == Temperature(centidegreesCelsius: 3_700))

        let freezing = Temperature(centidegreesCelsius: 0)
        #expect(UnitConversion.value(of: freezing, in: .fahrenheit) == Decimal(32))
        #expect(UnitConversion.displayTemperature(freezing, in: .celsius, roundingIncrement: Decimal(1)) == Decimal(0))

        let belowZero = Temperature(centidegreesCelsius: -4_050)
        #expect(UnitConversion.displayTemperature(belowZero, in: .celsius, roundingIncrement: decimal("0.1")) == decimal("-40.5"))
        #expect(UnitConversion.displayTemperature(belowZero, in: .fahrenheit, roundingIncrement: decimal("0.1")) == decimal("-40.9"))

        let rounded = Temperature(centidegreesCelsius: 2_111)
        #expect(UnitConversion.displayTemperature(rounded, in: .fahrenheit, roundingIncrement: Decimal(1)) == Decimal(70))
    }

    @Test("volume round-trips through canonical fixed point and rounds for display only")
    func volumeRoundTripsAndRoundsForDisplay() {
        let cylinder = UnitConversion.volume(Decimal(12), in: .litres)
        #expect(UnitConversion.value(of: cylinder, in: .litres) == Decimal(12))
        #expect(UnitConversion.displayVolume(cylinder, in: .litres, roundingIncrement: decimal("0.1")) == Decimal(12))
        #expect(UnitConversion.displayVolume(cylinder, in: .cubicFeet, roundingIncrement: decimal("0.01")) == decimal("0.42"))
        #expect(cylinder == Volume(millilitres: 12_000))

        let cubicFoot = UnitConversion.volume(Decimal(1), in: .cubicFeet)
        #expect(UnitConversion.displayVolume(cubicFoot, in: .cubicFeet, roundingIncrement: Decimal(1)) == Decimal(1))
        #expect(UnitConversion.displayVolume(cubicFoot, in: .litres, roundingIncrement: decimal("0.01")) == decimal("28.32"))

        let exactFactor = Volume(millilitres: 28_316_846_592)
        #expect(UnitConversion.displayVolume(exactFactor, in: .cubicFeet, roundingIncrement: Decimal(1)) == Decimal(1_000_000))
    }

    @Test("mass round-trips through canonical fixed point and rounds for display only")
    func massRoundTripsAndRoundsForDisplay() {
        let weight = UnitConversion.mass(Decimal(12), in: .kilograms)
        #expect(UnitConversion.value(of: weight, in: .kilograms) == Decimal(12))
        #expect(UnitConversion.displayMass(weight, in: .kilograms, roundingIncrement: decimal("0.5")) == Decimal(12))
        #expect(UnitConversion.displayMass(weight, in: .pounds, roundingIncrement: Decimal(1)) == Decimal(26))
        #expect(UnitConversion.displayMass(weight, in: .pounds, roundingIncrement: decimal("0.1")) == decimal("26.5"))
        #expect(weight == Mass(grams: 12_000))

        let pound = UnitConversion.mass(Decimal(1), in: .pounds)
        #expect(UnitConversion.displayMass(pound, in: .pounds, roundingIncrement: Decimal(1)) == Decimal(1))
        #expect(UnitConversion.displayMass(pound, in: .kilograms, roundingIncrement: decimal("0.1")) == decimal("0.5"))

        // Weight display rounds to the nearest 0.5 kg.
        #expect(UnitConversion.displayMass(Mass(grams: 5_700), in: .kilograms, roundingIncrement: decimal("0.5")) == decimal("5.5"))

        let exactFactor = Mass(grams: 45_359_237)
        #expect(UnitConversion.displayMass(exactFactor, in: .pounds, roundingIncrement: Decimal(1)) == Decimal(100_000))
    }

    @Test("unit preferences map to unit systems and never rewrite canonical values")
    func unitSystemPreferencesDoNotRewriteCanonicalValues() {
        #expect(DepthUnit.metres.unitSystem == .metric)
        #expect(DepthUnit.feet.unitSystem == .imperial)
        #expect(PressureUnit.bar.unitSystem == .metric)
        #expect(PressureUnit.psi.unitSystem == .imperial)
        #expect(TemperatureUnit.celsius.unitSystem == .metric)
        #expect(TemperatureUnit.fahrenheit.unitSystem == .imperial)
        #expect(VolumeUnit.litres.unitSystem == .metric)
        #expect(VolumeUnit.cubicFeet.unitSystem == .imperial)
        #expect(MassUnit.kilograms.unitSystem == .metric)
        #expect(MassUnit.pounds.unitSystem == .imperial)

        #expect(UnitSystem.metric.depthUnit == .metres)
        #expect(UnitSystem.imperial.depthUnit == .feet)
        #expect(UnitSystem.metric.pressureUnit == .bar)
        #expect(UnitSystem.imperial.pressureUnit == .psi)
        #expect(UnitSystem.metric.temperatureUnit == .celsius)
        #expect(UnitSystem.imperial.temperatureUnit == .fahrenheit)
        #expect(UnitSystem.metric.volumeUnit == .litres)
        #expect(UnitSystem.imperial.volumeUnit == .cubicFeet)
        #expect(UnitSystem.metric.massUnit == .kilograms)
        #expect(UnitSystem.imperial.massUnit == .pounds)

        let canonical = UnitConversion.depth(decimal("30.5"), in: .metres)
        let metric = UnitConversion.displayDepth(
            canonical,
            in: UnitSystem.metric.depthUnit,
            roundingIncrement: decimal("0.1")
        )
        let imperial = UnitConversion.displayDepth(
            canonical,
            in: UnitSystem.imperial.depthUnit,
            roundingIncrement: Decimal(1)
        )
        #expect(metric == decimal("30.5"))
        #expect(imperial == Decimal(100))
        #expect(canonical == Depth(millimetres: 30_500))
    }

    @Test("user-entered values keep the entered unit, value and canonical equivalent")
    func enteredValuesPreserveEnteredUnitAndCanonical() {
        let enteredDepth = EnteredDepth(value: decimal("30.5"), unit: .metres)
        #expect(enteredDepth.value == decimal("30.5"))
        #expect(enteredDepth.unit == .metres)
        #expect(enteredDepth.canonical == Depth(millimetres: 30_500))

        let enteredPressure = EnteredPressure(value: Decimal(3_000), unit: .psi)
        #expect(enteredPressure.value == Decimal(3_000))
        #expect(enteredPressure.unit == .psi)
        #expect(enteredPressure.canonical == Pressure(millibars: 206_843))

        let enteredTemperature = EnteredTemperature(value: decimal("98.6"), unit: .fahrenheit)
        #expect(enteredTemperature.unit == .fahrenheit)
        #expect(enteredTemperature.canonical == Temperature(centidegreesCelsius: 3_700))

        let enteredVolume = EnteredVolume(value: Decimal(12), unit: .litres)
        #expect(enteredVolume.unit == .litres)
        #expect(enteredVolume.canonical == Volume(millilitres: 12_000))

        let enteredMass = EnteredMass(value: Decimal(12), unit: .kilograms)
        #expect(enteredMass.unit == .kilograms)
        #expect(enteredMass.canonical == Mass(grams: 12_000))
    }

    @Test("GUE per-unit-system constants never derive from conversion")
    func gueConstantsAreNotConversions() {
        // GUE publishes 40 bar (metric Minimum Gas floor) and 500 psi (imperial
        // floor) independently. They are constants for the GUE rules module
        // (#35), never conversions: 40 bar converts to ~580 psi, not 500 psi.
        let convertedMetricFloor = UnitConversion.displayPressure(
            UnitConversion.pressure(Decimal(40), in: .bar),
            in: .psi,
            roundingIncrement: Decimal(1)
        )
        #expect(convertedMetricFloor == Decimal(580))
        #expect(convertedMetricFloor != Decimal(500))

        let convertedImperialFloor = UnitConversion.displayPressure(
            UnitConversion.pressure(Decimal(500), in: .psi),
            in: .bar,
            roundingIncrement: Decimal(1)
        )
        #expect(convertedImperialFloor == Decimal(34))
        #expect(convertedImperialFloor != Decimal(40))
    }
}
