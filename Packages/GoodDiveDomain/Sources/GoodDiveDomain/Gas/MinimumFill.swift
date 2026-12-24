import Foundation

public struct MinimumFillResult: Hashable, Sendable {
    public let unitSystem: UnitSystem
    public let rule: GasRule
    public let multiplier: Int
    public let exactPressureNative: Decimal
    public let roundedPressureNative: Int
    public let roundedPressure: Pressure

    public init(
        unitSystem: UnitSystem,
        rule: GasRule,
        multiplier: Int,
        exactPressureNative: Decimal,
        roundedPressureNative: Int,
        roundedPressure: Pressure
    ) {
        self.unitSystem = unitSystem
        self.rule = rule
        self.multiplier = multiplier
        self.exactPressureNative = exactPressureNative
        self.roundedPressureNative = roundedPressureNative
        self.roundedPressure = roundedPressure
    }
}

/// Minimum-fill calculator: `n × gas needed + MG` where `n` is 1, 2 or 3 for
/// All usable, Half usable or Thirds (SPEC §5.3).
public enum MinimumFillCalculator {
    public static func calculate(
        gasNeeded: Pressure,
        minimumGas: MinimumGasResult,
        rule: GasRule
    ) -> MinimumFillResult {
        let unitSystem = minimumGas.unitSystem
        let constants = GUEConstants.forUnitSystem(unitSystem)
        let needed = GUENativeUnits.pressure(gasNeeded, unitSystem: unitSystem)
        let mg = Rational(minimumGas.pressureNative)
        return finish(
            needed: needed,
            minimumGas: mg,
            rule: rule,
            unitSystem: unitSystem,
            constants: constants
        )
    }

    public static func calculate(
        gasNeeded: Pressure,
        minimumGas: Pressure,
        rule: GasRule,
        unitSystem: UnitSystem
    ) -> MinimumFillResult {
        let constants = GUEConstants.forUnitSystem(unitSystem)
        let needed = GUENativeUnits.pressure(gasNeeded, unitSystem: unitSystem)
        let mg = GUENativeUnits.pressure(minimumGas, unitSystem: unitSystem)
        return finish(
            needed: needed,
            minimumGas: mg,
            rule: rule,
            unitSystem: unitSystem,
            constants: constants
        )
    }

    public static func calculate(
        gasNeededNative: Decimal,
        minimumGasNative: Decimal,
        rule: GasRule,
        unitSystem: UnitSystem
    ) -> MinimumFillResult {
        finish(
            needed: Rational(decimal: gasNeededNative),
            minimumGas: Rational(decimal: minimumGasNative),
            rule: rule,
            unitSystem: unitSystem,
            constants: GUEConstants.forUnitSystem(unitSystem)
        )
    }

    private static func finish(
        needed: Rational,
        minimumGas: Rational,
        rule: GasRule,
        unitSystem: UnitSystem,
        constants: GUEConstants
    ) -> MinimumFillResult {
        let multiplier = rule.fillMultiplier
        let exact = needed * Rational(multiplier) + minimumGas
        let step = Rational(decimal: constants.minimumGasRoundingStep)
        let rounded = exact.roundedUpToMultiple(of: step)
        return MinimumFillResult(
            unitSystem: unitSystem,
            rule: rule,
            multiplier: multiplier,
            exactPressureNative: exact.decimal,
            roundedPressureNative: Int(rounded.intValue),
            roundedPressure: GUENativeUnits.canonicalPressure(rounded, unitSystem: unitSystem)
        )
    }
}
