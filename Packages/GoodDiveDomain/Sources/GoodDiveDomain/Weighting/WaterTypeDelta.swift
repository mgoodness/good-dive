import Foundation

/// Outcome of a pure water-type delta computation.
public struct WaterTypeDeltaResult: Hashable, Sendable, Codable {
    /// Required lead change in canonical grams (positive = more lead), or nil
    /// when the delta could not be computed from sourced inputs.
    public let delta: Mass?
    public let withheldReason: WeightRecommendationWithheldReason?

    public init(delta: Mass?, withheldReason: WeightRecommendationWithheldReason?) {
        self.delta = delta
        self.withheldReason = withheldReason
    }
}

public extension WeightingDeltas {
    /// Computes the water-type delta as
    /// `displacedVolume × (ρ_target − ρ_source) / (1 − ρ_target/ρ_lead)`.
    ///
    /// The displaced volume is supplied directly or derived from the diver's
    /// body mass + dry gear mass + anchor lead mass at neutral buoyancy in the
    /// source water. Missing diver body mass withholds the cross-water
    /// adjustment; Brackish has no committed density and is withheld unless a
    /// documented value is explicitly supplied.
    static func waterTypeDelta(
        from source: WaterType,
        to target: WaterType,
        bodyMass: Mass?,
        dryGearMass: Mass?,
        anchorWeight: Mass,
        displacedVolume: Volume? = nil,
        brackishDensityKilogramsPerCubicMetre: Int? = nil,
        leadDensityKilogramsPerLitre: Decimal = WeightingConstants.leadDensityKilogramsPerLitre
    ) -> WaterTypeDeltaResult {
        guard source != target else {
            return WaterTypeDeltaResult(delta: Mass(grams: 0), withheldReason: nil)
        }

        guard
            let sourceDensity = density(
                for: source,
                brackishDensityKilogramsPerCubicMetre: brackishDensityKilogramsPerCubicMetre
            ),
            let targetDensity = density(
                for: target,
                brackishDensityKilogramsPerCubicMetre: brackishDensityKilogramsPerCubicMetre
            )
        else {
            return WaterTypeDeltaResult(delta: nil, withheldReason: .unknownWaterDensity)
        }

        let volumeLitres: Decimal
        if let displacedVolume {
            volumeLitres = Decimal(displacedVolume.millilitres) / Decimal(1_000)
        } else {
            guard let bodyMass else {
                return WaterTypeDeltaResult(delta: nil, withheldReason: .missingBodyMass)
            }
            let totalMassKilograms =
                (Decimal(bodyMass.grams) + Decimal(dryGearMass?.grams ?? 0) + Decimal(anchorWeight.grams))
                / Decimal(1_000)
            volumeLitres = totalMassKilograms * Decimal(1_000) / Decimal(sourceDensity)
        }

        let rhoSource = Decimal(sourceDensity)
        let rhoTarget = Decimal(targetDensity)
        let buoyantForceKilograms = volumeLitres * (rhoTarget - rhoSource) / Decimal(1_000)
        let leadDenominator = Decimal(1) - rhoTarget / (leadDensityKilogramsPerLitre * Decimal(1_000))
        let leadDeltaKilograms = buoyantForceKilograms / leadDenominator
        let grams = leadDeltaKilograms * Decimal(1_000)
        return WaterTypeDeltaResult(delta: Mass(grams: roundedInt64(grams)), withheldReason: nil)
    }

    private static func density(
        for waterType: WaterType,
        brackishDensityKilogramsPerCubicMetre: Int?
    ) -> Int? {
        if let density = waterType.densityKilogramsPerCubicMetre {
            return density
        }
        return waterType == .brackish ? brackishDensityKilogramsPerCubicMetre : nil
    }
}
