import Foundation

/// Conversions between native units and canonical SI fixed-point quantities
/// (ADR-0009).
///
/// Exact decimal factors are applied before the single rounding to the canonical
/// fixed-point integer, so no binary floating-point drift accumulates. Display
/// conversions convert and round a copy for presentation only; they never write
/// back to canonical storage.
///
/// GUE's per-unit-system constants (20 L/min vs 0.75 ft³/min, 40 bar vs
/// 500 psi, 3 m/min vs 10 ft/min) are independent published values, not
/// conversions, and never live in this module (see ADR-0004).
public enum UnitConversion {
    /// Converts a depth to canonical millimetres using the exact factor
    /// `1 ft = 0.3048 m`.
    public static func depth(_ value: Decimal, in unit: DepthUnit) -> Depth {
        switch unit {
        case .metres:
            return Depth(millimetres: roundedInt64(value * Decimal(1_000)))
        case .feet:
            return Depth(millimetres: roundedInt64(value * Decimal(3_048) / Decimal(10)))
        }
    }

    /// Converts a pressure to canonical millibars using the exact factor
    /// `1 psi = 0.0689475729 bar` (`68.9475729 mbar`).
    public static func pressure(_ value: Decimal, in unit: PressureUnit) -> Pressure {
        switch unit {
        case .bar:
            return Pressure(millibars: roundedInt64(value * Decimal(1_000)))
        case .psi:
            return Pressure(
                millibars: roundedInt64(
                    value * Decimal(689_475_729) / Decimal(10_000_000)
                )
            )
        }
    }

    /// Converts a temperature to canonical hundredths of a degree Celsius
    /// using the exact linear relation `°F = °C × 9/5 + 32`.
    public static func temperature(_ value: Decimal, in unit: TemperatureUnit) -> Temperature {
        switch unit {
        case .celsius:
            return Temperature(centidegreesCelsius: roundedInt64(value * Decimal(100)))
        case .fahrenheit:
            let centiCelsius = (value - Decimal(32)) * Decimal(500) / Decimal(9)
            return Temperature(centidegreesCelsius: roundedInt64(centiCelsius))
        }
    }

    /// Converts a volume to canonical millilitres. The cubic-foot factor is
    /// derived exactly from `1 ft = 0.3048 m`: `1 ft³ = 28.316846592 L`.
    public static func volume(_ value: Decimal, in unit: VolumeUnit) -> Volume {
        switch unit {
        case .litres:
            return Volume(millilitres: roundedInt64(value * Decimal(1_000)))
        case .cubicFeet:
            return Volume(
                millilitres: roundedInt64(
                    value * Decimal(28_316_846_592) / Decimal(1_000_000)
                )
            )
        }
    }

    /// Converts a mass to canonical grams using the exact factor
    /// `1 lb = 0.45359237 kg`.
    public static func mass(_ value: Decimal, in unit: MassUnit) -> Mass {
        switch unit {
        case .kilograms:
            return Mass(grams: roundedInt64(value * Decimal(1_000)))
        case .pounds:
            return Mass(
                grams: roundedInt64(
                    value * Decimal(45_359_237) / Decimal(100_000)
                )
            )
        }
    }

    /// Returns the unrounded value of a canonical depth in the given unit.
    public static func value(of depth: Depth, in unit: DepthUnit) -> Decimal {
        switch unit {
        case .metres:
            return Decimal(depth.millimetres) / Decimal(1_000)
        case .feet:
            return Decimal(depth.millimetres) * Decimal(10) / Decimal(3_048)
        }
    }

    /// Returns a depth converted to `unit` and rounded to `increment` for
    /// display only. The canonical `depth` is never modified.
    public static func displayDepth(
        _ depth: Depth,
        in unit: DepthUnit,
        roundingIncrement increment: Decimal
    ) -> Decimal {
        rounded(value(of: depth, in: unit), toIncrement: increment)
    }

    /// Returns the unrounded value of a canonical pressure in the given unit.
    public static func value(of pressure: Pressure, in unit: PressureUnit) -> Decimal {
        switch unit {
        case .bar:
            return Decimal(pressure.millibars) / Decimal(1_000)
        case .psi:
            return Decimal(pressure.millibars) * Decimal(10_000_000) / Decimal(689_475_729)
        }
    }

    /// Returns a pressure converted to `unit` and rounded to `increment` for
    /// display only. The canonical `pressure` is never modified.
    public static func displayPressure(
        _ pressure: Pressure,
        in unit: PressureUnit,
        roundingIncrement increment: Decimal
    ) -> Decimal {
        rounded(value(of: pressure, in: unit), toIncrement: increment)
    }

    /// Returns the unrounded value of a canonical temperature in the given unit.
    public static func value(of temperature: Temperature, in unit: TemperatureUnit) -> Decimal {
        switch unit {
        case .celsius:
            return Decimal(temperature.centidegreesCelsius) / Decimal(100)
        case .fahrenheit:
            return Decimal(temperature.centidegreesCelsius) * Decimal(9) / Decimal(500) + Decimal(32)
        }
    }

    /// Returns a temperature converted to `unit` and rounded to `increment`
    /// for display only. The canonical `temperature` is never modified.
    public static func displayTemperature(
        _ temperature: Temperature,
        in unit: TemperatureUnit,
        roundingIncrement increment: Decimal
    ) -> Decimal {
        rounded(value(of: temperature, in: unit), toIncrement: increment)
    }

    /// Returns the unrounded value of a canonical volume in the given unit.
    public static func value(of volume: Volume, in unit: VolumeUnit) -> Decimal {
        switch unit {
        case .litres:
            return Decimal(volume.millilitres) / Decimal(1_000)
        case .cubicFeet:
            return Decimal(volume.millilitres) * Decimal(1_000_000) / Decimal(28_316_846_592)
        }
    }

    /// Returns a volume converted to `unit` and rounded to `increment` for
    /// display only. The canonical `volume` is never modified.
    public static func displayVolume(
        _ volume: Volume,
        in unit: VolumeUnit,
        roundingIncrement increment: Decimal
    ) -> Decimal {
        rounded(value(of: volume, in: unit), toIncrement: increment)
    }

    /// Returns the unrounded value of a canonical mass in the given unit.
    public static func value(of mass: Mass, in unit: MassUnit) -> Decimal {
        switch unit {
        case .kilograms:
            return Decimal(mass.grams) / Decimal(1_000)
        case .pounds:
            return Decimal(mass.grams) * Decimal(100_000) / Decimal(45_359_237)
        }
    }

    /// Returns a mass converted to `unit` and rounded to `increment` for
    /// display only. The canonical `mass` is never modified.
    public static func displayMass(
        _ mass: Mass,
        in unit: MassUnit,
        roundingIncrement increment: Decimal
    ) -> Decimal {
        rounded(value(of: mass, in: unit), toIncrement: increment)
    }

    private static func rounded(_ value: Decimal, toIncrement increment: Decimal) -> Decimal {
        var quotient = value / increment
        var result = Decimal()
        NSDecimalRound(&result, &quotient, 0, .plain)
        return result * increment
    }

    private static func roundedInt64(_ value: Decimal) -> Int64 {
        var source = value
        var rounded = Decimal()
        NSDecimalRound(&rounded, &source, 0, .plain)
        return NSDecimalNumber(decimal: rounded).int64Value
    }
}
