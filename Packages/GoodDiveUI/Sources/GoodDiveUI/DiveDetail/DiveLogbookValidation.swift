import Foundation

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
