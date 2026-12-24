import Foundation

/// Display rounding for Weight recommendations: 0.5 kg metric, 1 lb imperial.
/// Canonical Mass values are never rewritten; conversion/rounding is for
/// display and comparison only (SPEC §2.3, §3; ADR-0009).
public enum WeightRounding {
    /// Rounding increment in the display unit (0.5 kg or 1 lb).
    public static func increment(for unitSystem: UnitSystem) -> Decimal {
        switch unitSystem {
        case .metric:
            return Decimal(1) / Decimal(2)
        case .imperial:
            return Decimal(1)
        }
    }

    /// Rounding increment expressed in canonical grams, exact for the
    /// 1 lb = 0.45359237 kg definition.
    static func incrementGrams(for unitSystem: UnitSystem) -> Decimal {
        switch unitSystem {
        case .metric:
            return Decimal(500)
        case .imperial:
            return Decimal(45_359_237) / Decimal(100_000)
        }
    }

    /// Display value in the user's preferred unit, rounded to the increment.
    public static func displayWeight(_ mass: Mass, in unitSystem: UnitSystem) -> Decimal {
        UnitConversion.displayMass(
            mass,
            in: unitSystem.massUnit,
            roundingIncrement: increment(for: unitSystem)
        )
    }

    /// The rounded display value converted back to canonical grams, useful for
    /// presenting a recommendation as a carryable weight without mutating the
    /// underlying canonical value.
    public static func roundedWeight(_ mass: Mass, in unitSystem: UnitSystem) -> Mass {
        let displayed = displayWeight(mass, in: unitSystem)
        return UnitConversion.mass(displayed, in: unitSystem.massUnit)
    }

    /// True when the spread between contributing anchors is beyond one
    /// rounding increment in the active display unit system.
    public static func exceedsOneIncrement(spread: Mass, unitSystem: UnitSystem) -> Bool {
        Decimal(spread.grams) > incrementGrams(for: unitSystem)
    }
}
