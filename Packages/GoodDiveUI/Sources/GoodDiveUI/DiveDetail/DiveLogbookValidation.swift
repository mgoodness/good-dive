import Foundation
import GoodDiveDomain

/// Inline validation failures for the dive logbook editor's numeric fields
/// (SPEC §2.4, §5.2; ADR-0007).
enum DiveLogbookEditorValidationIssue: String, Hashable, Sendable {
    case invalidDiveNumber
    case invalidAirTemperature
    case invalidStartPressure
    case invalidEndPressure
    case invalidDuration
    case invalidAverageDepth
    case invalidSCR
    case invalidWeightCarriedTotal
    case invalidWeightCarriedBucket
    case weightCarriedTotalRequired
    case weightCarriedDistributionMismatch

    var message: String {
        switch self {
        case .invalidDiveNumber:
            return "Dive number must be a whole number"
        case .invalidAirTemperature:
            return "Air temperature must be a number"
        case .invalidStartPressure:
            return "Start pressure must be a positive number"
        case .invalidEndPressure:
            return "End pressure must be a positive number"
        case .invalidDuration:
            return "Duration must be mm:ss or seconds"
        case .invalidAverageDepth:
            return "Average depth must be a positive number"
        case .invalidSCR:
            return "SCR must be a positive number"
        case .invalidWeightCarriedTotal:
            return "Weight carried must be a positive number"
        case .invalidWeightCarriedBucket:
            return "Weight buckets must be zero or positive numbers"
        case .weightCarriedTotalRequired:
            return "Enter the total weight carried"
        case .weightCarriedDistributionMismatch:
            return "Weight buckets must add up to the total weight carried"
        }
    }
}

/// One strict parse/validate implementation shared by the logbook editor form
/// model and `saveLogbook`, so both reject the same partial numbers with the
/// same messages.
enum DiveLogbookValidation {
    static func trimmed(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func diveNumberIssue(_ text: String) -> DiveLogbookEditorValidationIssue? {
        let value = trimmed(text)
        guard !value.isEmpty else { return nil }
        return parseDiveNumber(value) == nil ? .invalidDiveNumber : nil
    }

    static func airTemperatureIssue(_ text: String) -> DiveLogbookEditorValidationIssue? {
        let value = trimmed(text)
        guard !value.isEmpty else { return nil }
        return parseAirTemperature(value) == nil ? .invalidAirTemperature : nil
    }

    static func pressureIssue(
        _ text: String,
        issue: DiveLogbookEditorValidationIssue
    ) -> DiveLogbookEditorValidationIssue? {
        positiveDecimalIssue(text, issue: issue)
    }

    static func durationIssue(_ text: String) -> DiveLogbookEditorValidationIssue? {
        let value = trimmed(text)
        guard !value.isEmpty else { return nil }
        guard let seconds = parseDurationSeconds(value), seconds > 0 else {
            return .invalidDuration
        }
        return nil
    }

    static func positiveDecimalIssue(
        _ text: String,
        issue: DiveLogbookEditorValidationIssue
    ) -> DiveLogbookEditorValidationIssue? {
        let value = trimmed(text)
        guard !value.isEmpty else { return nil }
        return parsePositiveDecimal(value) == nil ? issue : nil
    }

    static func parseDiveNumber(_ text: String) -> Int? {
        let value = trimmed(text)
        guard !value.isEmpty else { return nil }
        return Int(value)
    }

    static func parseAirTemperature(_ text: String) -> Decimal? {
        StrictDecimal.parseInput(text)
    }

    static func parsePositiveDecimal(_ text: String) -> Decimal? {
        StrictDecimal.parsePositiveInput(text)
    }

    static func parseDurationSeconds(_ text: String) -> Int? {
        let trimmed = trimmed(text)
        guard !trimmed.isEmpty else { return nil }
        let parts = trimmed.split(separator: ":", omittingEmptySubsequences: false)
        if parts.count == 1 {
            return Int(parts[0])
        }
        let numbers = parts.compactMap { Int($0) }
        guard numbers.count == parts.count else { return nil }
        if parts.count == 2 {
            return numbers[0] * 60 + numbers[1]
        }
        if parts.count == 3 {
            return numbers[0] * 3600 + numbers[1] * 60 + numbers[2]
        }
        return nil
    }
}

/// Weight carried parsing and validation shared by the logbook editor form
/// and `saveLogbook` (GLOSSARY: Weight carried; SPEC §2.4). Total is required
/// to record anything; buckets are optional but, once entered, must sum to it.
extension DiveLogbookValidation {
    enum WeightCarriedResult: Equatable {
        case none
        case value(WeightCarried)
        case invalid(DiveLogbookEditorValidationIssue)
    }

    static func weightCarried(from draft: DiveLogbookDraft) -> WeightCarriedResult {
        let unit = draft.weightCarriedUnitSystem
        let bucketTexts = [
            draft.weightCarriedDitchable,
            draft.weightCarriedBackplate,
            draft.weightCarriedTrimPockets,
            draft.weightCarriedAnkleOther,
        ]
        let note = trimmed(draft.weightCarriedNote)
        let totalText = trimmed(draft.weightCarriedTotal)
        let anyBucket = bucketTexts.contains { !trimmed($0).isEmpty }

        if totalText.isEmpty {
            return anyBucket || !note.isEmpty ? .invalid(.weightCarriedTotalRequired) : .none
        }
        guard let total = mass(totalText, unit: unit, baseline: draft.weightCarriedBaseline?.total, positive: true)
        else {
            return .invalid(.invalidWeightCarriedTotal)
        }

        var distribution: WeightDistribution?
        if anyBucket {
            let baselines = draft.weightCarriedBaseline?.distribution
            let baselineMasses = [
                baselines?.ditchable, baselines?.backplate, baselines?.trimPockets, baselines?.ankleOther,
            ]
            var masses: [Mass] = []
            for (text, baseline) in zip(bucketTexts, baselineMasses) {
                if trimmed(text).isEmpty {
                    masses.append(Mass(grams: 0))
                } else if let value = mass(text, unit: unit, baseline: baseline, positive: false) {
                    masses.append(value)
                } else {
                    return .invalid(.invalidWeightCarriedBucket)
                }
            }
            let built = WeightDistribution(
                ditchable: masses[0], backplate: masses[1], trimPockets: masses[2], ankleOther: masses[3]
            )
            guard built.total == total else {
                return .invalid(.weightCarriedDistributionMismatch)
            }
            distribution = built
        }
        return .value(WeightCarried(total: total, distribution: distribution, note: note.isEmpty ? nil : note))
    }

    /// Parses `text` in `unit`; text equal to the display of `baseline` keeps
    /// the baseline's exact canonical grams.
    private static func mass(_ text: String, unit: UnitSystem, baseline: Mass?, positive: Bool) -> Mass? {
        if let baseline,
            trimmed(text) == DiveDisplayFormat.weightCarriedValue(baseline, in: unit)
        {
            return baseline
        }
        guard let decimal = positive
            ? StrictDecimal.parsePositiveInput(text)
            : StrictDecimal.parseNonNegativeInput(text)
        else { return nil }
        return UnitConversion.mass(decimal, in: unit.massUnit)
    }
}
