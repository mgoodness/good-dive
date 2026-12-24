import Foundation
import Testing
import GoodDiveDomain

@Suite("Gas rules and turn pressures")
struct GasRulesTests {
    private func d12() -> CylinderSet {
        CylinderPresetCatalog.cylinderSet(preset: .twelveLitre, count: .doubles)
    }

    private func al80() -> CylinderSet {
        CylinderPresetCatalog.cylinderSet(preset: .al80, count: .single)
    }

    @Test("D12 at 30 m: all/half/thirds turns are 50 / 130 / 150 bar")
    func d12Turns() {
        let cylinder = d12()
        let mg = MinimumGasCalculator.calculate(
            maxDepth: UnitConversion.depth(Decimal(30), in: .metres),
            cylinderSet: cylinder,
            perDiverPlanningSCR: Decimal(20),
            unitSystem: .metric
        )
        let result = GasRulesCalculator.evaluate(
            cylinderSet: cylinder,
            minimumGas: mg,
            selectedRule: .thirds
        )

        #expect(result.unitSystem == .metric)
        #expect(result.fillNative == 200)
        #expect(result.minimumGasNative == 50)
        #expect(result.usableGasNative == 150)
        #expect(result.usableGasPressure == Pressure(millibars: 150_000))
        #expect(!result.isInsufficientGas)
        #expect(result.turnPressureNative(for: .allUsable) == 50)
        #expect(result.turnPressureNative(for: .halfUsable) == 130)
        #expect(result.turnPressureNative(for: .thirds) == 150)
        #expect(result.usableGas.pressure == Pressure(millibars: 150_000))
        #expect(result.usableGas.gasRule == .thirds)
    }

    @Test("AL80 at 100 ft: all/half/thirds turns are 1700 / 2400 / 2600 psi")
    func al80Turns() {
        let cylinder = al80()
        let mg = MinimumGasCalculator.calculate(
            maxDepth: UnitConversion.depth(Decimal(100), in: .feet),
            cylinderSet: cylinder,
            perDiverPlanningSCR: Decimal(string: "0.75")!,
            unitSystem: .imperial
        )
        let result = GasRulesCalculator.evaluate(
            cylinderSet: cylinder,
            minimumGas: mg,
            selectedRule: .allUsable
        )

        #expect(result.fillNative == 3_000)
        #expect(result.minimumGasNative == 1_700)
        #expect(result.usableGasNative == 1_300)
        #expect(result.turnPressureNative(for: .allUsable) == 1_700)
        #expect(result.turnPressureNative(for: .halfUsable) == 2_400)
        #expect(result.turnPressureNative(for: .thirds) == 2_600)
        #expect(result.turnPressureNative(for: .halfUsable) == 2_400)
    }

    @Test("turn pressures round up and are never earlier than the exact turn")
    func turnPressuresRoundUp() {
        for metres in stride(from: 3, through: 39, by: 3) {
            let cylinder = d12()
            let depth = UnitConversion.depth(Decimal(metres), in: .metres)
            let mg = MinimumGasCalculator.calculate(
                maxDepth: depth,
                cylinderSet: cylinder,
                perDiverPlanningSCR: Decimal(20),
                unitSystem: .metric
            )
            let result = GasRulesCalculator.evaluate(cylinderSet: cylinder, minimumGas: mg)
            for rule in GasRule.allCases {
                guard let outcome = result.outcome(for: rule) else {
                    Issue.record("Missing rule outcome \(rule)")
                    continue
                }
                guard let rounded = outcome.turnPressureNative else { continue }
                #expect(rounded % 10 == 0)
                #expect(Decimal(rounded) >= outcome.turnPressureExactNative)
                #expect(Decimal(rounded) - outcome.turnPressureExactNative < Decimal(10))
            }
        }
    }

    @Test("insufficient gas is shown when fill is at or below minimum gas")
    func insufficientGas() {
        let lowCylinder = CylinderSet(
            cylinder: Cylinder(
                name: "Low 12",
                waterCapacity: Volume(millilitres: 12_000),
                ratedPressure: UnitConversion.pressure(Decimal(50), in: .bar),
                preset: .custom
            ),
            count: .single,
            valveConfiguration: ValveConfiguration(connection: .din)
        )
        let depth = UnitConversion.depth(Decimal(30), in: .metres)
        let mg = MinimumGasCalculator.calculate(
            maxDepth: depth,
            cylinderSet: lowCylinder,
            perDiverPlanningSCR: Decimal(20),
            unitSystem: .metric
        )
        #expect(mg.pressureNative == 100)

        let result = GasRulesCalculator.evaluate(cylinderSet: lowCylinder, minimumGas: mg)
        #expect(result.isInsufficientGas)
        #expect(result.usableGasNative == 0)
        #expect(result.usableGasPressure == Pressure(millibars: 0))
        #expect(result.turnPressureNative(for: .allUsable) == nil)
        #expect(result.turnPressureNative(for: .halfUsable) == nil)
        #expect(result.turnPressureNative(for: .thirds) == nil)
        #expect(result.turnPressures.isEmpty)
    }

    @Test("fill equal to minimum gas is also insufficient")
    func fillEqualToMinimumGasIsInsufficient() {
        let cylinder = CylinderSet(
            cylinder: Cylinder(
                name: "Exact 50",
                waterCapacity: Volume(millilitres: 12_000),
                ratedPressure: UnitConversion.pressure(Decimal(50), in: .bar),
                preset: .custom
            ),
            count: .single,
            valveConfiguration: ValveConfiguration(connection: .din)
        )
        let depth = UnitConversion.depth(Decimal(30), in: .metres)
        let mg = MinimumGasCalculator.calculate(
            maxDepth: depth,
            cylinderSet: d12(),
            perDiverPlanningSCR: Decimal(20),
            unitSystem: .metric
        )
        #expect(mg.pressureNative == 50)
        let result = GasRulesCalculator.evaluate(cylinderSet: cylinder, minimumGas: mg)
        #expect(result.isInsufficientGas)
        #expect(result.usableGasNative == 0)
        #expect(result.turnPressureNative(for: .allUsable) == nil)
    }

    @Test("gas rules can be evaluated from a Minimum Gas pressure directly")
    func pressureOverloadAndHelpers() {
        let result = GasRulesCalculator.evaluate(
            cylinderSet: d12(),
            minimumGasPressure: Pressure(millibars: 50_000),
            selectedRule: .halfUsable,
            unitSystem: .metric
        )
        #expect(result.fillNative == 200)
        #expect(result.minimumGasNative == 50)
        #expect(result.usableGasNative == 150)
        #expect(result.turnPressureNative(for: .halfUsable) == 130)
        #expect(result.turnPressure(for: .allUsable) == Pressure(millibars: 50_000))
        #expect(result.turnPressure(for: .thirds) == Pressure(millibars: 150_000))
        #expect(result.usableGas.gasRule == .halfUsable)
    }

    @Test("Half+200 / Half+15 bar is not a GUE rule and is never offered")
    func halfPlus200NeverOffered() {
        #expect(GasRule.allCases == [.allUsable, .halfUsable, .thirds])
        #expect(GasRule.allCases.map(\.rawValue) == ["allUsable", "halfUsable", "thirds"])
        #expect(GasRule(rawValue: "halfPlus200") == nil)
        #expect(GasRule(rawValue: "halfPlus15Bar") == nil)
        #expect(GasRule.halfUsable.fillMultiplier == 2)
        #expect(GasRule.thirds.fillMultiplier == 3)
        #expect(GasRule.allUsable.fillMultiplier == 1)
    }
}
