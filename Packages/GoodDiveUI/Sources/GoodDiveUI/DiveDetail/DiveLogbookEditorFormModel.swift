import Foundation
import GoodDiveDomain
import Observation

/// Inline validation failures for the dive logbook editor's numeric fields
/// (SPEC §2.4, §5.2; ADR-0007).
enum DiveLogbookEditorValidationIssue: String, Hashable, Sendable, CaseIterable {
    case invalidDiveNumber
    case invalidAirTemperature
    case invalidStartPressure
    case invalidEndPressure
    case invalidDuration
    case invalidAverageDepth
    case invalidSCR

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
        }
    }
}

/// `@MainActor` form state for the dive logbook editor (SPEC §2.4, §5.2;
/// ADR-0007). Validates the numeric fields inline before the draft reaches
/// `saveLogbook`, while preserving every field in the draft unchanged.
@MainActor
@Observable
final class DiveLogbookEditorFormModel {
    var draft: DiveLogbookDraft

    init(draft: DiveLogbookDraft = DiveLogbookDraft()) {
        self.draft = draft
    }

    var validationIssues: [DiveLogbookEditorValidationIssue] {
        var issues: [DiveLogbookEditorValidationIssue] = []
        if diveNumberValidationMessage != nil {
            issues.append(.invalidDiveNumber)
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
        return issues
    }

    var isValid: Bool {
        validationIssues.isEmpty
    }

    /// Save is enabled only while every entered numeric field is valid.
    var canSave: Bool {
        isValid
    }

    var diveNumberValidationMessage: String? {
        let text = Self.trimmed(draft.diveNumber)
        guard !text.isEmpty else { return nil }
        return Int(text) == nil ? DiveLogbookEditorValidationIssue.invalidDiveNumber.message : nil
    }

    var airTemperatureValidationMessage: String? {
        let text = Self.trimmed(draft.airTemperature)
        guard !text.isEmpty else { return nil }
        return Self.parseStrictDecimal(text) == nil
            ? DiveLogbookEditorValidationIssue.invalidAirTemperature.message
            : nil
    }

    var startPressureValidationMessage: String? {
        validatorMessage(draft.startPressureText, issue: .invalidStartPressure)
    }

    var endPressureValidationMessage: String? {
        validatorMessage(draft.endPressureText, issue: .invalidEndPressure)
    }

    var durationValidationMessage: String? {
        let text = Self.trimmed(draft.durationText)
        guard !text.isEmpty else { return nil }
        guard let seconds = DiveDetailViewModel.parseDurationSeconds(text), seconds > 0 else {
            return DiveLogbookEditorValidationIssue.invalidDuration.message
        }
        return nil
    }

    var averageDepthValidationMessage: String? {
        validatorMessage(draft.averageDepthText, issue: .invalidAverageDepth)
    }

    var scrOverrideValidationMessage: String? {
        validatorMessage(draft.scrOverrideText, issue: .invalidSCR)
    }

    /// The validated draft; nil while any numeric field is invalid.
    func makeDraft() -> DiveLogbookDraft? {
        guard isValid else { return nil }
        return draft
    }

    private func validatorMessage(
        _ text: String,
        issue: DiveLogbookEditorValidationIssue
    ) -> String? {
        let trimmed = Self.trimmed(text)
        guard !trimmed.isEmpty else { return nil }
        return Self.parsePositiveDecimal(trimmed) == nil ? issue.message : nil
    }

    private static func trimmed(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func parseStrictDecimal(_ text: String) -> Decimal? {
        let pattern = #"^[+-]?(?:[0-9]+(?:\.[0-9]*)?|\.[0-9]+)$"#
        guard text.range(of: pattern, options: .regularExpression) != nil else {
            return nil
        }
        return Decimal(string: text, locale: Locale(identifier: "en_US_POSIX"))
    }

    private static func parsePositiveDecimal(_ text: String) -> Decimal? {
        let normalized = text.replacingOccurrences(of: ",", with: ".")
        guard let value = parseStrictDecimal(normalized), value > 0 else {
            return nil
        }
        return value
    }
}
