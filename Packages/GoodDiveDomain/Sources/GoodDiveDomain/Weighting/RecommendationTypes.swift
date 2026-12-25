import Foundation

/// Reasons the engine warns that it is extrapolating away from the logged
/// anchor conditions.
public enum WeightRecommendationWarning: String, Codable, Sendable, CaseIterable {
    case extrapolatingWaterType
    case extrapolatingGear
    case extrapolatingGasState
    case nearestConfigurationEstimate
}

/// Actions the UI should prompt when a recommendation is withheld or absent.
public enum WeightRecommendationPrompt: String, Codable, Sendable, CaseIterable {
    case logNewWeightCheck
    case addDiverBodyMass
    case logTargetWaterTypeCheck
    case provideComponentOffset
    case confirmLegacyWeightCheck
    case provideBrackishDensity
}

/// Pre-dive lookup states for an Equipment configuration + Water type
/// (SPEC §2.3; issue #21 §4).
public enum PreDiveWeightLookupState: String, Codable, Sendable, CaseIterable {
    case noAnchor
    case withheld
    case lowConfidence
    case numeric
}

/// Basis shown with a recommendation: contributing checks and count.
public struct WeightRecommendationBasis: Hashable, Sendable, Codable {
    public let anchorCount: Int
    public let contributingAnchors: [WeightAnchor]
    public let isNearestConfiguration: Bool

    public var summary: String {
        "based on \(anchorCount) \(anchorCount == 1 ? "check" : "checks")"
    }

    public init(
        anchorCount: Int,
        contributingAnchors: [WeightAnchor],
        isNearestConfiguration: Bool
    ) {
        self.anchorCount = anchorCount
        self.contributingAnchors = contributingAnchors
        self.isNearestConfiguration = isNearestConfiguration
    }
}

/// Surfaced when contributing anchors disagree beyond one rounding increment
/// in the active display unit system.
public struct WeightAnchorDisagreement: Hashable, Sendable, Codable {
    public let spread: Mass
    public let unitSystem: UnitSystem
    public let choices: [Mass]
    public let message: String

    public init(spread: Mass, unitSystem: UnitSystem, choices: [Mass], message: String) {
        self.spread = spread
        self.unitSystem = unitSystem
        self.choices = choices
        self.message = message
    }
}

/// Inputs and optional user corrections for evaluating a recommendation.
public struct WeightingOptions: Hashable, Sendable {
    public var displayUnitSystem: UnitSystem
    public var gasMix: GasMix
    public var bodyMass: Mass?
    public var dryGearMass: Mass?
    public var displacedVolume: Volume?
    public var brackishDensityKilogramsPerCubicMetre: Int?
    public var reservePressure: Pressure
    public var componentOffsets: [WeightingComponentKey: Mass]
    public var overrides: [Override]
    /// Other Equipment configurations available for nearest-config fallback.
    public var configurations: [EquipmentConfiguration]

    public init(
        displayUnitSystem: UnitSystem = .metric,
        gasMix: GasMix = GasMix(oxygenPercent: 21, heliumPercent: 0, preset: .air),
        bodyMass: Mass? = nil,
        dryGearMass: Mass? = nil,
        displacedVolume: Volume? = nil,
        brackishDensityKilogramsPerCubicMetre: Int? = nil,
        reservePressure: Pressure = WeightingConstants.defaultReservePressure,
        componentOffsets: [WeightingComponentKey: Mass] = [:],
        overrides: [Override] = [],
        configurations: [EquipmentConfiguration] = []
    ) {
        self.displayUnitSystem = displayUnitSystem
        self.gasMix = gasMix
        self.bodyMass = bodyMass
        self.dryGearMass = dryGearMass
        self.displacedVolume = displacedVolume
        self.brackishDensityKilogramsPerCubicMetre = brackishDensityKilogramsPerCubicMetre
        self.reservePressure = reservePressure
        self.componentOffsets = componentOffsets
        self.overrides = overrides
        self.configurations = configurations
    }
}

/// Complete recommendation output plus the basis, warnings, prompts and
/// pre-dive lookup state needed by the UI (no print output).
public struct WeightRecommendationResult: Hashable, Sendable, Codable {
    public let recommendation: WeightRecommendation
    public let lookupState: PreDiveWeightLookupState
    public let basis: WeightRecommendationBasis?
    public let contributingAnchors: [WeightAnchor]
    public let normalizedAnchorWeights: [Mass]
    public let disagreement: WeightAnchorDisagreement?
    public let warnings: [WeightRecommendationWarning]
    public let prompts: [WeightRecommendationPrompt]
    public let unknownComponents: [WeightingComponentKey]
    public let appliedRecommendationOverride: Mass?
    public let unoverriddenWeight: Mass?
    public let displayUnitSystem: UnitSystem

    public init(
        recommendation: WeightRecommendation,
        lookupState: PreDiveWeightLookupState,
        basis: WeightRecommendationBasis?,
        contributingAnchors: [WeightAnchor],
        normalizedAnchorWeights: [Mass],
        disagreement: WeightAnchorDisagreement?,
        warnings: [WeightRecommendationWarning],
        prompts: [WeightRecommendationPrompt],
        unknownComponents: [WeightingComponentKey],
        appliedRecommendationOverride: Mass?,
        unoverriddenWeight: Mass?,
        displayUnitSystem: UnitSystem
    ) {
        self.recommendation = recommendation
        self.lookupState = lookupState
        self.basis = basis
        self.contributingAnchors = contributingAnchors
        self.normalizedAnchorWeights = normalizedAnchorWeights
        self.disagreement = disagreement
        self.warnings = warnings
        self.prompts = prompts
        self.unknownComponents = unknownComponents
        self.appliedRecommendationOverride = appliedRecommendationOverride
        self.unoverriddenWeight = unoverriddenWeight
        self.displayUnitSystem = displayUnitSystem
    }

    /// Display value in the user's preferred unit rounded to 0.5 kg / 1 lb.
    public func displayRecommendedWeight(in unitSystem: UnitSystem? = nil) -> Decimal? {
        guard let weight = recommendation.recommendedWeight else { return nil }
        return WeightRounding.displayWeight(weight, in: unitSystem ?? displayUnitSystem)
    }

    /// Rounded display value converted back to canonical grams.
    public func roundedRecommendedWeight(in unitSystem: UnitSystem? = nil) -> Mass? {
        guard let weight = recommendation.recommendedWeight else { return nil }
        return WeightRounding.roundedWeight(weight, in: unitSystem ?? displayUnitSystem)
    }
}
