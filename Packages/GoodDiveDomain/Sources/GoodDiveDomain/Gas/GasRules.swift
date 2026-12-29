import Foundation

extension GasRule {
    /// Multiplier `n` used by the minimum-fill calculator: all usable is `1 ×`,
    /// half usable is `2 ×`, thirds is `3 ×`.
    public var fillMultiplier: Int {
        switch self {
        case .allUsable: 1
        case .halfUsable: 2
        case .thirds: 3
        }
    }

    var shareFraction: Rational {
        switch self {
        case .allUsable: Rational(1)
        case .halfUsable: Rational(1, 2)
        case .thirds: Rational(1, 3)
        }
    }
}

public struct GasRuleOutcome: Hashable, Sendable {
    public let gasRule: GasRule
    public let shareNative: Decimal
    public let turnPressureExactNative: Decimal
    public let turnPressureNative: Int?
    public let turnPressure: Pressure?

    public init(
        gasRule: GasRule,
        shareNative: Decimal,
        turnPressureExactNative: Decimal,
        turnPressureNative: Int?,
        turnPressure: Pressure?
    ) {
        self.gasRule = gasRule
        self.shareNative = shareNative
        self.turnPressureExactNative = turnPressureExactNative
        self.turnPressureNative = turnPressureNative
        self.turnPressure = turnPressure
    }
}

public struct GasRulesResult: Hashable, Sendable {
    public let unitSystem: UnitSystem
    public let fillPressure: Pressure
    public let fillNative: Int
    public let minimumGasPressure: Pressure
    public let minimumGasNative: Int
    public let usableGasPressure: Pressure
    public let usableGasNative: Int
    public let usableGasNativeExact: Decimal
    public let isInsufficientGas: Bool
    public let outcomes: [GasRuleOutcome]
    public let usableGas: UsableGas
    public let turnPressures: [GasRuleTurnPressure]

    public func outcome(for rule: GasRule) -> GasRuleOutcome? {
        outcomes.first { $0.gasRule == rule }
    }

    public func turnPressureNative(for rule: GasRule) -> Int? {
        outcome(for: rule)?.turnPressureNative
    }

    public func turnPressure(for rule: GasRule) -> Pressure? {
        outcome(for: rule)?.turnPressure
    }
}

/// Gas rules (All usable / Half usable / Thirds) on `fill − Minimum Gas`
/// with turn pressures rounded up to the pinned system's next step.
public enum GasRulesCalculator {
    public static func evaluate(
        cylinderSet: CylinderSet,
        minimumGas: MinimumGasResult,
        selectedRule: GasRule = .allUsable
    ) -> GasRulesResult {
        evaluate(
            cylinderSet: cylinderSet,
            minimumGasPressure: minimumGas.pressure,
            minimumGasNativeOverride: Rational(minimumGas.pressureNative),
            selectedRule: selectedRule,
            unitSystem: minimumGas.unitSystem
        )
    }

    public static func evaluate(
        cylinderSet: CylinderSet,
        minimumGasPressure: Pressure,
        selectedRule: GasRule = .allUsable,
        unitSystem: UnitSystem
    ) -> GasRulesResult {
        evaluate(
            cylinderSet: cylinderSet,
            minimumGasPressure: minimumGasPressure,
            minimumGasNativeOverride: nil,
            selectedRule: selectedRule,
            unitSystem: unitSystem
        )
    }

    private static func evaluate(
        cylinderSet: CylinderSet,
        minimumGasPressure: Pressure,
        minimumGasNativeOverride: Rational?,
        selectedRule: GasRule,
        unitSystem: UnitSystem
    ) -> GasRulesResult {
        let cylinder = NativeCylinderSet(cylinderSet: cylinderSet, unitSystem: unitSystem)
        let constants = cylinder.constants
        let fill = cylinder.fill
        let minimumGas =
            minimumGasNativeOverride
            ?? GUENativeUnits.pressure(minimumGasPressure, unitSystem: unitSystem)
        let usableRaw = fill - minimumGas
        let insufficient = usableRaw <= Rational.zero
        let usable = insufficient ? Rational.zero : usableRaw
        let turnStep = Rational(decimal: constants.turnPressureRoundingStep)

        var outcomes: [GasRuleOutcome] = []
        for rule in GasRule.allCases {
            let share = usable * rule.shareFraction
            let turnRaw = fill - share
            if insufficient {
                outcomes.append(
                    GasRuleOutcome(
                        gasRule: rule,
                        shareNative: share.decimal,
                        turnPressureExactNative: turnRaw.decimal,
                        turnPressureNative: nil,
                        turnPressure: nil
                    )
                )
            } else {
                let rounded = turnRaw.roundedUpToMultiple(of: turnStep)
                outcomes.append(
                    GasRuleOutcome(
                        gasRule: rule,
                        shareNative: share.decimal,
                        turnPressureExactNative: turnRaw.decimal,
                        turnPressureNative: Int(rounded.intValue),
                        turnPressure: GUENativeUnits.canonicalPressure(rounded, unitSystem: unitSystem)
                    )
                )
            }
        }

        let fillNative = Int(fill.rounded())
        let usableCanonical = GUENativeUnits.canonicalPressure(usable, unitSystem: unitSystem)
        let usableNative = usable.rounded()
        let turnPressures = outcomes.compactMap { outcome -> GasRuleTurnPressure? in
            guard let pressure = outcome.turnPressure else { return nil }
            return GasRuleTurnPressure(gasRule: outcome.gasRule, pressure: pressure)
        }

        return GasRulesResult(
            unitSystem: unitSystem,
            fillPressure: cylinderSet.cylinder.ratedPressure,
            fillNative: fillNative,
            minimumGasPressure: minimumGasPressure,
            minimumGasNative: Int(minimumGas.rounded()),
            usableGasPressure: usableCanonical,
            usableGasNative: Int(usableNative),
            usableGasNativeExact: usable.decimal,
            isInsufficientGas: insufficient,
            outcomes: outcomes,
            usableGas: UsableGas(pressure: usableCanonical, gasRule: selectedRule, unitSystem: unitSystem),
            turnPressures: turnPressures
        )
    }
}
