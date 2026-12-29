import Foundation
import GoodDiveDomain
import Observation

/// `@MainActor` form state for the dive logbook editor (SPEC §2.4, §5.2;
/// ADR-0007). Validates the numeric fields inline through
/// `DiveLogbookValidation`, the same strict parse/validate implementation
/// `saveLogbook` uses, while preserving every field in the draft unchanged.
@MainActor
@Observable
final class DiveLogbookEditorFormModel {
    var draft: DiveLogbookDraft

    init(draft: DiveLogbookDraft = DiveLogbookDraft()) {
        self.draft = draft
    }

    var temperatureUnitSymbol: String {
        draft.inputUnitSystem.temperatureUnit.symbol
    }

    var visibilityUnitSymbol: String {
        draft.inputUnitSystem.depthUnit.symbol
    }

    var visibilityPlaceholder: String {
        draft.inputUnitSystem == .metric ? "15" : "50"
    }

    var airTemperaturePlaceholder: String {
        draft.inputUnitSystem == .metric ? "22" : "72"
    }

    var startPressurePlaceholder: String {
        draft.inputUnitSystem == .metric ? "200" : "3000"
    }

    var endPressurePlaceholder: String {
        draft.inputUnitSystem == .metric ? "50" : "750"
    }

    var averageDepthPlaceholder: String {
        draft.inputUnitSystem == .metric ? "18" : "60"
    }

    var visibilityValidationMessage: String? {
        DiveLogbookValidation.visibilityIssue(draft.visibility)?.message
    }

    var validationIssues: [DiveLogbookEditorValidationIssue] {
        var issues: [DiveLogbookEditorValidationIssue] = []
        if diveNumberValidationMessage != nil {
            issues.append(.invalidDiveNumber)
        }
        if visibilityValidationMessage != nil {
            issues.append(.invalidVisibility)
        }
        if airTemperatureValidationMessage != nil {
            issues.append(.invalidAirTemperature)
        }
        if startPressureValidationMessage != nil {
            issues.append(.invalidStartPressure)
        }
        if endPressureValidationMessage != nil {
            issues.append(.invalidEndPressure)
        }
        if durationValidationMessage != nil {
            issues.append(.invalidDuration)
        }
        if averageDepthValidationMessage != nil {
            issues.append(.invalidAverageDepth)
        }
        if scrOverrideValidationMessage != nil {
            issues.append(.invalidSCR)
        }
        if let issue = weightCarriedIssue {
            issues.append(issue)
        }
        if leadershipPersonValidationMessage != nil {
            issues.append(.leadershipPersonRequired)
        }
        return issues
    }

    var isValid: Bool {
        validationIssues.isEmpty
    }

    private var weightCarriedIssue: DiveLogbookEditorValidationIssue? {
        if case let .invalid(issue) = DiveLogbookValidation.weightCarried(from: draft) {
            return issue
        }
        return nil
    }

    /// Inline message for the total field (missing or malformed total).
    var weightCarriedTotalValidationMessage: String? {
        switch weightCarriedIssue {
        case .invalidWeightCarriedTotal?, .weightCarriedTotalRequired?:
            return weightCarriedIssue?.message
        default:
            return nil
        }
    }

    /// Inline message for the buckets (malformed bucket or sum mismatch).
    var weightCarriedDistributionValidationMessage: String? {
        switch weightCarriedIssue {
        case .invalidWeightCarriedBucket?, .weightCarriedDistributionMismatch?:
            return weightCarriedIssue?.message
        default:
            return nil
        }
    }

    /// Inline message for a chosen leadership role that has no Person yet.
    var leadershipPersonValidationMessage: String? {
        DiveLogbookValidation.leadershipPersonMessage(
            role: draft.leadershipRole,
            personID: draft.leadershipPersonID
        )
    }

    var diveNumberValidationMessage: String? {
        DiveLogbookValidation.diveNumberIssue(draft.diveNumber)?.message
    }

    var airTemperatureValidationMessage: String? {
        DiveLogbookValidation.airTemperatureIssue(draft.airTemperature)?.message
    }

    var startPressureValidationMessage: String? {
        DiveLogbookValidation.pressureIssue(
            draft.startPressureText,
            issue: .invalidStartPressure
        )?.message
    }

    var endPressureValidationMessage: String? {
        DiveLogbookValidation.pressureIssue(
            draft.endPressureText,
            issue: .invalidEndPressure
        )?.message
    }

    var durationValidationMessage: String? {
        DiveLogbookValidation.durationIssue(draft.durationText)?.message
    }

    var averageDepthValidationMessage: String? {
        DiveLogbookValidation.positiveDecimalIssue(
            draft.averageDepthText,
            issue: .invalidAverageDepth
        )?.message
    }

    var scrOverrideValidationMessage: String? {
        DiveLogbookValidation.positiveDecimalIssue(
            draft.scrOverrideText,
            issue: .invalidSCR
        )?.message
    }

    /// The validated draft; nil while any numeric field is invalid.
    func makeDraft() -> DiveLogbookDraft? {
        guard isValid else { return nil }
        return draft
    }
}
