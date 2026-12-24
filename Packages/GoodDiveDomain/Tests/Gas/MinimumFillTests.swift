import Foundation
import Testing
import GoodDiveDomain

@Suite("Minimum fill")
struct MinimumFillTests {
    private func pressure(_ value: Decimal, _ unit: PressureUnit) -> Pressure {
        UnitConversion.pressure(value, in: unit)
    }

    @Test("GUE worked example: 120 bar needed + 50 bar minimum gas is a 170 bar fill")
    func allUsableWorkedExample() {
        let result = MinimumFillCalculator.calculate(
            gasNeeded: pressure(Decimal(120), .bar),
            minimumGas: pressure(Decimal(50), .bar),
            rule: .allUsable,
            unitSystem: .metric
        )
        #expect(result.rule == .allUsable)
        #expect(result.multiplier == 1)
        #expect(result.roundedPressureNative == 170)
        #expect(result.roundedPressure == Pressure(millibars: 170_000))
        #expect(result.exactPressureNative == Decimal(170))
    }

    @Test("gas needed is rounded with the multiplier before the minimum-gas reserve is added")
    func gasNeededRoundedExample() {
        let result = MinimumFillCalculator.calculate(
            gasNeeded: pressure(Decimal(117), .bar),
            minimumGas: pressure(Decimal(50), .bar),
            rule: .allUsable,
            unitSystem: .metric
        )
        #expect(result.exactPressureNative == Decimal(167))
        #expect(result.roundedPressureNative == 170)
    }

    @Test("thirds multiplies gas needed by 3 and half by 2")
    func ruleMultipliers() {
        let gasNeeded = pressure(Decimal(60), .bar)
        let minimumGas = pressure(Decimal(50), .bar)
        let all = MinimumFillCalculator.calculate(
            gasNeeded: gasNeeded,
            minimumGas: minimumGas,
            rule: .allUsable,
            unitSystem: .metric
        )
        let half = MinimumFillCalculator.calculate(
            gasNeeded: gasNeeded,
            minimumGas: minimumGas,
            rule: .halfUsable,
            unitSystem: .metric
        )
        let thirds = MinimumFillCalculator.calculate(
            gasNeeded: gasNeeded,
            minimumGas: minimumGas,
            rule: .thirds,
            unitSystem: .metric
        )
        #expect(all.roundedPressureNative == 110)
        #expect(half.roundedPressureNative == 170)
        #expect(thirds.roundedPressureNative == 230)
        #expect(all.exactPressureNative == Decimal(110))
        #expect(half.exactPressureNative == Decimal(170))
        #expect(thirds.exactPressureNative == Decimal(230))
    }

    @Test("minimum fill pressure rounds up to the next gauge increment")
    func roundsUp() {
        let result = MinimumFillCalculator.calculate(
            gasNeeded: pressure(Decimal(61), .bar),
            minimumGas: pressure(Decimal(50), .bar),
            rule: .thirds,
            unitSystem: .metric
        )
        #expect(result.exactPressureNative == Decimal(233))
        #expect(result.roundedPressureNative == 240)
    }

    @Test("minimum fill accepts a MinimumGasResult and native decimal inputs")
    func overloads() {
        let mg = MinimumGasCalculator.calculate(
            maxDepth: UnitConversion.depth(Decimal(30), in: .metres),
            cylinderSet: CylinderPresetCatalog.cylinderSet(preset: .twelveLitre, count: .doubles),
            perDiverPlanningSCR: Decimal(20),
            unitSystem: .metric
        )
        let viaResult = MinimumFillCalculator.calculate(
            gasNeeded: pressure(Decimal(120), .bar),
            minimumGas: mg,
            rule: .allUsable
        )
        #expect(viaResult.roundedPressureNative == 170)

        let native = MinimumFillCalculator.calculate(
            gasNeededNative: Decimal(61),
            minimumGasNative: Decimal(50),
            rule: .thirds,
            unitSystem: .metric
        )
        #expect(native.exactPressureNative == Decimal(233))
        #expect(native.roundedPressureNative == 240)
    }

    @Test("imperial minimum fill rounds up to the next 100 psi")
    func imperialRoundsUp() {
        let result = MinimumFillCalculator.calculate(
            gasNeeded: pressure(Decimal(500), .psi),
            minimumGas: pressure(Decimal(1_700), .psi),
            rule: .halfUsable,
            unitSystem: .imperial
        )
        // 2 x 500 + 1700 = 2700 psi exactly.
        #expect(result.exactPressureNative == Decimal(2_700))
        #expect(result.roundedPressureNative == 2_700)
        #expect(result.roundedPressure == pressure(Decimal(2_700), .psi))

        let rounding = MinimumFillCalculator.calculate(
            gasNeeded: pressure(Decimal(450), .psi),
            minimumGas: pressure(Decimal(1_700), .psi),
            rule: .halfUsable,
            unitSystem: .imperial
        )
        #expect(rounding.exactPressureNative == Decimal(2_600))
        #expect(rounding.roundedPressureNative == 2_600)
    }
}
