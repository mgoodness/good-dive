import Foundation
import Testing
import GoodDiveDomain

@Suite("Minimum Gas (GUE CAT)")
struct MinimumGasTests {
    private func d12() -> CylinderSet {
        CylinderPresetCatalog.cylinderSet(preset: .twelveLitre, count: .doubles)
    }

    private func al80() -> CylinderSet {
        CylinderPresetCatalog.cylinderSet(preset: .al80, count: .single)
    }

    @Test("SPEC worked example: D12 at 30 m gives 50 bar minimum gas (1100 L)")
    func d12At30Metres() {
        let result = MinimumGasCalculator.calculate(
            maxDepth: UnitConversion.depth(Decimal(30), in: .metres),
            cylinderSet: d12(),
            perDiverPlanningSCR: Decimal(20),
            unitSystem: .metric
        )

        #expect(result.unitSystem == .metric)
        #expect(result.pressure == Pressure(millibars: 50_000))
        #expect(result.pressureNative == 50)
        #expect(result.volume == Volume(millilitres: 1_100_000))
        #expect(result.volumeNative == 1_100)
        #expect(result.exactVolumeNative == Decimal(1_100))
        #expect(result.exactPressureNative > Decimal(string: "45.83")!)
        #expect(result.exactPressureNative < Decimal(string: "45.84")!)
        #expect(!result.floorApplied)
    }

    @Test("SPEC worked example: AL80 at 100 ft gives 1700 psi minimum gas")
    func al80At100Feet() {
        let result = MinimumGasCalculator.calculate(
            maxDepth: UnitConversion.depth(Decimal(100), in: .feet),
            cylinderSet: al80(),
            perDiverPlanningSCR: Decimal(string: "0.75")!,
            unitSystem: .imperial
        )

        #expect(result.unitSystem == .imperial)
        #expect(result.pressure == UnitConversion.pressure(Decimal(1_700), in: .psi))
        #expect(result.pressureNative == 1_700)
        #expect(result.volumeNative == 42)
        #expect(result.exactVolumeNative > Decimal(string: "41.49")!)
        #expect(result.exactVolumeNative < Decimal(string: "41.51")!)
        #expect(!result.floorApplied)
    }

    @Test("floor 40 bar is applied last, after doubles halving")
    func floorAppliedLastAfterDoublesHalving() {
        let result = MinimumGasCalculator.calculate(
            maxDepth: UnitConversion.depth(Decimal(6), in: .metres),
            cylinderSet: d12(),
            perDiverPlanningSCR: Decimal(20),
            unitSystem: .metric
        )

        // Raw MG is 6.5 bar in the D12 (half of the 13 bar single-cylinder
        // value), rounded up to 10 bar; the 40 bar floor then applies last.
        #expect(result.exactPressureNative > Decimal(6))
        #expect(result.exactPressureNative < Decimal(7))
        #expect(result.pressure == Pressure(millibars: 40_000))
        #expect(result.pressureNative == 40)
        #expect(result.floorApplied)
    }

    @Test("imperial floor 500 psi is applied last, after doubles halving")
    func imperialFloorAppliedLast() {
        let result = MinimumGasCalculator.calculate(
            maxDepth: UnitConversion.depth(Decimal(10), in: .feet),
            cylinderSet: CylinderPresetCatalog.cylinderSet(preset: .al80, count: .doubles),
            perDiverPlanningSCR: Decimal(string: "0.75")!,
            unitSystem: .imperial
        )
        #expect(result.pressureNative == 500)
        #expect(result.pressure == UnitConversion.pressure(Decimal(500), in: .psi))
        #expect(result.floorApplied)
    }

    @Test("minimum gas is monotonic in depth")
    func monotonicInDepth() {
        var previousMetric = 0
        for metres in stride(from: 3, through: 39, by: 3) {
            let result = MinimumGasCalculator.calculate(
                maxDepth: UnitConversion.depth(Decimal(metres), in: .metres),
                cylinderSet: d12(),
                perDiverPlanningSCR: Decimal(20),
                unitSystem: .metric
            )
            #expect(result.pressureNative >= previousMetric)
            previousMetric = result.pressureNative
        }

        var previousImperial = 0
        for feet in stride(from: 10, through: 130, by: 10) {
            let result = MinimumGasCalculator.calculate(
                maxDepth: UnitConversion.depth(Decimal(feet), in: .feet),
                cylinderSet: al80(),
                perDiverPlanningSCR: Decimal(string: "0.75")!,
                unitSystem: .imperial
            )
            #expect(result.pressureNative >= previousImperial)
            previousImperial = result.pressureNative
        }
    }

    @Test("GUE per-unit-system constants are independent and never converted")
    func constantsNeverConverted() {
        let metric = GUEConstants.metric
        let imperial = GUEConstants.imperial

        #expect(metric.unitSystem == .metric)
        #expect(imperial.unitSystem == .imperial)
        #expect(metric.defaultPlanningSCR == Decimal(20))
        #expect(imperial.defaultPlanningSCR == Decimal(string: "0.75")!)
        #expect(metric.ascentRate == Decimal(3))
        #expect(imperial.ascentRate == Decimal(10))
        #expect(metric.minimumGasFloor == Decimal(40))
        #expect(imperial.minimumGasFloor == Decimal(500))
        #expect(metric.diverCount == 2)
        #expect(imperial.diverCount == 2)

        // 20 L/min is not exactly 0.75 ft³/min; 40 bar is not 500 psi.
        let convertedSCR = UnitConversion.volume(Decimal(string: "0.75")!, in: .cubicFeet)
        #expect(UnitConversion.value(of: convertedSCR, in: .litres) != metric.defaultPlanningSCR)
        let convertedFloor = UnitConversion.pressure(Decimal(500), in: .psi)
        #expect(UnitConversion.value(of: convertedFloor, in: .bar) != metric.minimumGasFloor)
    }

    @Test("only the current GUE CAT Minimum Gas method is implemented")
    func catOnlyNoLegacyHalfMethod() {
        for unitSystem in UnitSystem.allCases {
            let constants = GUEConstants.forUnitSystem(unitSystem)
            #expect(constants.unitSystem == unitSystem)
            #expect(constants.diverCount == 2)
            #expect(constants.problemSolvingMinutes == 1)
        }
        #expect(GasRule.allCases == [.allUsable, .halfUsable, .thirds])
        #expect(GasRule(rawValue: "halfPlus200") == nil)
        #expect(GasRule(rawValue: "halfPlus15Bar") == nil)
    }
}
