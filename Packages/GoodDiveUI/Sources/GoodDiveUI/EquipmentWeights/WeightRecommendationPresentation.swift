import Foundation
import GoodDiveDomain

/// Pure presentation mapping for a domain `WeightRecommendationResult`.
///
/// Views render this value only — no domain calculation lives in SwiftUI, and
/// weight recommendations never expose print output (SPEC §2.3, §6.4).
public struct WeightRecommendationPresentation: Equatable, Sendable {
    public struct CheckRow: Identifiable, Equatable, Sendable {
        public let id: UUID
        public let weightText: String
        public let detailText: String
        public let statusText: String?
        public let isPinned: Bool

        public init(
            id: UUID,
            weightText: String,
            detailText: String,
            statusText: String? = nil,
            isPinned: Bool = false
        ) {
            self.id = id
            self.weightText = weightText
            self.detailText = detailText
            self.statusText = statusText
            self.isPinned = isPinned
        }
    }

    public struct DeltaRow: Identifiable, Equatable, Sendable {
        public let id: Int
        public let label: String
        public let valueText: String
        public let kind: WeightDeltaKind

        public init(id: Int, label: String, valueText: String, kind: WeightDeltaKind) {
            self.id = id
            self.label = label
            self.valueText = valueText
            self.kind = kind
        }
    }

    public struct DisagreementPresentation: Equatable, Sendable {
        public struct Choice: Identifiable, Equatable, Sendable {
            public let id: Int
            public let weightText: String
            public let mass: Mass

            public init(id: Int, weightText: String, mass: Mass) {
                self.id = id
                self.weightText = weightText
                self.mass = mass
            }
        }

        public let message: String
        public let choices: [Choice]

        public init(message: String, choices: [Choice]) {
            self.message = message
            self.choices = choices
        }
    }

    public let lookupState: PreDiveWeightLookupState
    public let unitSystem: UnitSystem
    public let statusTitle: String?
    public let headline: String
    public let detail: String?
    public let basisText: String?
    public let contributingChecks: [CheckRow]
    public let deltaRows: [DeltaRow]
    public let warnings: [String]
    public let prompts: [String]
    public let disagreement: DisagreementPresentation?
    public let distributionSummary: String?
    public let unknownComponentsText: String?
    public let overrideText: String?
    public let isNumeric: Bool

    /// Weight recommendations are in-app only (SPEC §2.3; issue #21 §3).
    public static let showsPrintOutput = false

    public static func make(
        result: WeightRecommendationResult,
        checks: [WeightCheck]
    ) -> WeightRecommendationPresentation {
        let unitSystem = result.displayUnitSystem
        let checksByID = Dictionary(uniqueKeysWithValues: checks.map { ($0.id, $0) })

        let contributingChecks: [CheckRow] = result.contributingAnchors.map { anchor in
            var statusParts: [String] = []
            if anchor.isPinned {
                statusParts.append("Pinned")
            }
            if anchor.appliedOverride {
                statusParts.append(
                    "Overridden \(WeightPresentationFormatting.mass(anchor.originalWeight, in: unitSystem, increment: 0.1)) → \(WeightPresentationFormatting.mass(anchor.effectiveWeight, in: unitSystem, increment: 0.1))"
                )
            }
            return CheckRow(
                id: anchor.checkID,
                weightText: WeightPresentationFormatting.mass(
                    anchor.effectiveWeight,
                    in: unitSystem,
                    increment: 0.1
                ),
                detailText: "\(WeightPresentationFormatting.waterType(anchor.waterType)) · \(WeightPresentationFormatting.gasState(anchor.tankGasState)) · \(WeightPresentationFormatting.date(anchor.checkedAt))",
                statusText: statusParts.isEmpty ? nil : statusParts.joined(separator: " · "),
                isPinned: anchor.isPinned
            )
        }

        let deltaRows: [DeltaRow] = result.recommendation.deltas.enumerated().map { index, delta in
            DeltaRow(
                id: index,
                label: delta.label,
                valueText: WeightPresentationFormatting.signedMass(
                    delta.mass,
                    in: unitSystem,
                    increment: 0.1
                ),
                kind: delta.kind
            )
        }

        let distributionSummary: String?
        if let latestCheckID = result.contributingAnchors.first?.checkID,
            let latestCheck = checksByID[latestCheckID]
        {
            distributionSummary = WeightPresentationFormatting.distributionSummary(
                latestCheck.distribution,
                in: unitSystem
            )
        } else {
            distributionSummary = nil
        }

        let warnings = result.warnings.map(WeightPresentationFormatting.warning)
        let prompts = result.prompts.map(WeightPresentationFormatting.prompt)
        let disagreement: DisagreementPresentation? = result.disagreement.map { disagreement in
            DisagreementPresentation(
                message: disagreement.message,
                choices: disagreement.choices.enumerated().map { index, mass in
                    DisagreementPresentation.Choice(
                        id: index,
                        weightText: WeightPresentationFormatting.mass(
                            mass,
                            in: unitSystem,
                            increment: 0.5
                        ),
                        mass: mass
                    )
                }
            )
        }

        let headline: String
        let statusTitle: String?
        let detail: String?
        let isNumeric: Bool
        if let weight = result.recommendation.recommendedWeight {
            headline = WeightPresentationFormatting.recommendationMass(weight, in: unitSystem)
            isNumeric = result.lookupState == .numeric || result.lookupState == .lowConfidence
            statusTitle = result.lookupState == .lowConfidence ? "Low confidence" : nil
            detail = result.lookupState == .lowConfidence
                ? "Low confidence — nearest configuration estimate"
                : nil
        } else {
            headline = result.lookupState == .noAnchor ? "No anchor" : "Withheld"
            isNumeric = false
            statusTitle = result.lookupState == .noAnchor ? "No anchor" : "Withheld"
            detail = WeightPresentationFormatting.withheldDetail(result.recommendation.withheldReason)
        }

        var unknownComponentsText: String?
        if !result.unknownComponents.isEmpty {
            unknownComponentsText = result.unknownComponents
                .map(WeightPresentationFormatting.component)
                .joined(separator: ", ")
        }

        var overrideText: String?
        if let applied = result.appliedRecommendationOverride {
            let appliedText = WeightPresentationFormatting.recommendationMass(applied, in: unitSystem)
            if let original = result.unoverriddenWeight {
                let originalText = WeightPresentationFormatting.recommendationMass(
                    original,
                    in: unitSystem
                )
                overrideText = "Override \(appliedText) (median \(originalText))"
            } else {
                overrideText = "Override \(appliedText)"
            }
        }

        return WeightRecommendationPresentation(
            lookupState: result.lookupState,
            unitSystem: unitSystem,
            statusTitle: statusTitle,
            headline: headline,
            detail: detail,
            basisText: result.basis?.summary,
            contributingChecks: contributingChecks,
            deltaRows: deltaRows,
            warnings: warnings,
            prompts: prompts,
            disagreement: disagreement,
            distributionSummary: distributionSummary,
            unknownComponentsText: unknownComponentsText,
            overrideText: overrideText,
            isNumeric: isNumeric
        )
    }
}

/// Deterministic display formatting shared by the equipment & weights views
/// and presentations. Canonical values are only read, never rewritten.
public enum WeightPresentationFormatting {
    public static func recommendationMass(_ mass: Mass, in unitSystem: UnitSystem) -> String {
        let value = WeightRounding.displayWeight(mass, in: unitSystem)
        return "\(valueText(value, unitSystem: unitSystem, fractionDigits: unitSystem == .metric ? 1 : 0)) \(massUnit(unitSystem))"
    }

    public static func mass(_ mass: Mass, in unitSystem: UnitSystem, increment: Decimal) -> String {
        let unit = unitSystem.massUnit
        let value = UnitConversion.displayMass(mass, in: unit, roundingIncrement: increment)
        return "\(valueText(value, unitSystem: unitSystem, fractionDigits: fractionDigits(for: increment))) \(massUnit(unitSystem))"
    }

    public static func signedMass(_ mass: Mass, in unitSystem: UnitSystem, increment: Decimal) -> String {
        let unit = unitSystem.massUnit
        let value = UnitConversion.displayMass(mass, in: unit, roundingIncrement: increment)
        let text = valueText(abs(value), unitSystem: unitSystem, fractionDigits: fractionDigits(for: increment))
        let sign: String
        if mass.grams > 0 {
            sign = "+"
        } else if mass.grams < 0 {
            sign = "−"
        } else {
            sign = ""
        }
        return "\(sign)\(text) \(massUnit(unitSystem))"
    }

    public static func distributionSummary(_ distribution: WeightDistribution, in unitSystem: UnitSystem) -> String {
        let parts = [
            ("Ditchable", distribution.ditchable),
            ("Plate / P-weight", distribution.backplate),
            ("Trim pockets", distribution.trimPockets),
            ("Ankle / other", distribution.ankleOther),
        ]
        return parts.map { label, value in
            "\(label) \(mass(value, in: unitSystem, increment: 0.1))"
        }.joined(separator: " · ")
    }

    public static func waterType(_ waterType: WaterType) -> String {
        switch waterType {
        case .fresh: return "Fresh"
        case .en13319: return "EN13319"
        case .salt: return "Salt"
        case .brackish: return "Brackish"
        }
    }

    public static func gasState(_ gasState: TankGasState) -> String {
        switch gasState {
        case .full: return "Full"
        case .reserve: return "Reserve"
        case .empty: return "Empty"
        case let .pressure(pressure):
            let bars = UnitConversion.value(of: pressure, in: .bar)
            return "\(valueText(bars, unitSystem: .metric, fractionDigits: 0)) bar"
        }
    }

    public static func date(_ date: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        let year = components.year ?? 0
        let month = components.month ?? 0
        let day = components.day ?? 0
        return String(format: "%04d-%02d-%02d", year, month, day)
    }

    public static func warning(_ warning: WeightRecommendationWarning) -> String {
        switch warning {
        case .extrapolatingWaterType:
            return "Extrapolating across water types"
        case .extrapolatingGear:
            return "Extrapolating across gear changes"
        case .extrapolatingGasState:
            return "Extrapolating across gas states"
        case .nearestConfigurationEstimate:
            return "Low confidence — nearest configuration estimate"
        }
    }

    public static func withheldDetail(_ reason: WeightRecommendationWithheldReason?) -> String? {
        switch reason {
        case .unknownComponentChange:
            return "Unknown component change — log a new check or provide a component offset."
        case .missingBodyMass:
            return "Missing diver body mass — add body mass or log a check in this water type."
        case .unknownWaterDensity:
            return "Unknown water density — provide a brackish density or log a check in this water type."
        case .noAnchor:
            return "No anchor check yet — log a check in this water type."
        case nil:
            return nil
        }
    }

    public static func prompt(_ prompt: WeightRecommendationPrompt) -> String {
        switch prompt {
        case .logNewWeightCheck:
            return "Log a new weight check"
        case .addDiverBodyMass:
            return "Add diver body mass in Settings"
        case .logTargetWaterTypeCheck:
            return "Log a check in this water type"
        case .provideComponentOffset:
            return "Provide a component offset"
        case .confirmLegacyWeightCheck:
            return "Confirm legacy weight check"
        case .provideBrackishDensity:
            return "Provide a brackish water density"
        }
    }

    public static func component(_ key: WeightingComponentKey) -> String {
        switch key.rawValue {
        case WeightingComponentKey.cylinder.rawValue:
            return "Cylinder"
        case WeightingComponentKey.exposureSuit.rawValue:
            return "Exposure suit"
        case WeightingComponentKey.undergarment.rawValue:
            return "Undergarment"
        case WeightingComponentKey.backplate.rawValue:
            return "Backplate"
        case WeightingComponentKey.canisterLight.rawValue:
            return "Canister light"
        case WeightingComponentKey.camera.rawValue:
            return "Camera"
        default:
            if key.rawValue.hasPrefix("accessory:") {
                let name = String(key.rawValue.dropFirst("accessory:".count))
                return "Accessory: \(name)"
            }
            return key.rawValue
        }
    }

    public static func massUnit(_ unitSystem: UnitSystem) -> String {
        unitSystem == .metric ? "kg" : "lb"
    }

    static func valueText(_ value: Decimal, unitSystem: UnitSystem, fractionDigits: Int) -> String {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.minimumFractionDigits = fractionDigits
        formatter.maximumFractionDigits = fractionDigits
        formatter.usesGroupingSeparator = false
        return formatter.string(from: NSDecimalNumber(decimal: value)) ?? "\(value)"
    }

    private static func fractionDigits(for increment: Decimal) -> Int {
        increment < 1 ? 1 : 0
    }
}
