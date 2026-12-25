import Foundation

/// Pure-function computations for the Weighting model (SPEC §2.3, §7.2).
public enum WeightingDeltas {
    /// Gas density in kg/m³ at 15 °C, 1.013 bar. The three SPEC-listed mixes
    /// use the cited constants; other mixes use ideal mixing of the primary
    /// O₂/N₂/He densities, rounded to three decimals like the fact-sheet table.
    public static func gasDensity(for gasMix: GasMix) -> Decimal {
        if gasMix.preset == .air
            || (gasMix.oxygenPercent == Decimal(21) && gasMix.heliumPercent == Decimal(0))
        {
            return WeightingConstants.airDensity
        }
        if gasMix.preset == .nx32
            || (gasMix.oxygenPercent == Decimal(32) && gasMix.heliumPercent == Decimal(0))
        {
            return WeightingConstants.nx32Density
        }
        if gasMix.preset == .mix18_45
            || (gasMix.oxygenPercent == Decimal(18) && gasMix.heliumPercent == Decimal(45))
        {
            return WeightingConstants.trimix18_45Density
        }

        let oxygenFraction = gasMix.oxygenPercent / Decimal(100)
        let heliumFraction = gasMix.heliumPercent / Decimal(100)
        let nitrogenFraction = max(Decimal(0), Decimal(1) - oxygenFraction - heliumFraction)
        let density =
            oxygenFraction * WeightingConstants.oxygenDensity
            + nitrogenFraction * WeightingConstants.nitrogenDensity
            + heliumFraction * WeightingConstants.heliumDensity
        return round(density, scale: 3)
    }

    /// Gas mass in canonical grams for one or more identical cylinders:
    /// `m = waterCapacity × pressure × gasDensity`, with litres, bar and
    /// kg/m³ reduced to grams.
    public static func gasMass(
        gasMix: GasMix,
        waterCapacity: Volume,
        cylinderCount: Int,
        pressure: Pressure
    ) -> Mass {
        let totalMillilitres = Decimal(waterCapacity.millilitres) * Decimal(cylinderCount)
        let millibars = Decimal(pressure.millibars)
        let density = gasDensity(for: gasMix)
        // mL × mbar × kg/m³ / 10^6 = grams.
        let grams = totalMillilitres * millibars * density / Decimal(1_000_000)
        return Mass(grams: roundedInt64(grams))
    }

    /// Gas mass for a cylinder set (water capacity × cylinder count).
    public static func gasMass(
        gasMix: GasMix,
        cylinderSet: CylinderSet,
        pressure: Pressure
    ) -> Mass {
        gasMass(
            gasMix: gasMix,
            waterCapacity: cylinderSet.cylinder.waterCapacity,
            cylinderCount: cylinderSet.count.cylinderCount,
            pressure: pressure
        )
    }

    /// Resolves a check's tank gas state to an explicit canonical pressure.
    public static func resolvedPressure(
        for gasState: TankGasState,
        cylinderSet: CylinderSet?,
        reservePressure: Pressure = WeightingConstants.defaultReservePressure
    ) -> Pressure {
        switch gasState {
        case .full:
            return cylinderSet?.cylinder.ratedPressure ?? Pressure(millibars: 0)
        case .reserve:
            return reservePressure
        case .empty:
            return Pressure(millibars: 0)
        case .pressure(let pressure):
            return pressure
        }
    }

    /// Weight adjustment for moving an anchor check at `anchorGasState` to
    /// `targetGasState` at the target cylinder set. Positive means more lead
    /// is needed at the target state: `anchorGasMass - targetGasMass`.
    public static func gasStateDelta(
        gasMix: GasMix,
        anchorGasState: TankGasState,
        targetGasState: TankGasState,
        anchorCylinderSet: CylinderSet?,
        targetCylinderSet: CylinderSet?,
        reservePressure: Pressure = WeightingConstants.defaultReservePressure
    ) -> Mass {
        let anchorPressure = resolvedPressure(
            for: anchorGasState,
            cylinderSet: anchorCylinderSet,
            reservePressure: reservePressure
        )
        let targetPressure = resolvedPressure(
            for: targetGasState,
            cylinderSet: targetCylinderSet,
            reservePressure: reservePressure
        )
        let anchorMass: Mass
        if let anchorCylinderSet {
            anchorMass = gasMass(gasMix: gasMix, cylinderSet: anchorCylinderSet, pressure: anchorPressure)
        } else {
            anchorMass = Mass(grams: 0)
        }
        let targetMass: Mass
        if let targetCylinderSet {
            targetMass = gasMass(gasMix: gasMix, cylinderSet: targetCylinderSet, pressure: targetPressure)
        } else {
            targetMass = Mass(grams: 0)
        }
        return Mass(grams: anchorMass.grams - targetMass.grams)
    }

    static func round(_ value: Decimal, scale: Int) -> Decimal {
        var source = value
        var result = Decimal()
        NSDecimalRound(&result, &source, scale, .plain)
        return result
    }

    static func roundedInt64(_ value: Decimal) -> Int64 {
        var source = value
        var result = Decimal()
        NSDecimalRound(&result, &source, 0, .plain)
        return NSDecimalNumber(decimal: result).int64Value
    }
}
