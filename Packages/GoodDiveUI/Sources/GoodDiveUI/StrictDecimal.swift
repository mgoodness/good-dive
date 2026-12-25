import Foundation

/// Strict decimal parsing shared by GoodDiveUI form models and save paths.
///
/// Rejects partial parses such as `"25C"` or `"200bar"` that
/// `Decimal(string:)` would otherwise accept, while keeping the comma
/// decimal separator accepted by user input fields.
enum StrictDecimal {
    private static let pattern = #"^[+-]?(?:[0-9]+(?:\.[0-9]*)?|\.[0-9]+)$"#
    private static let posix = Locale(identifier: "en_US_POSIX")

    /// Parses an already-trimmed strict decimal string (`.` separator).
    static func parse(_ text: String) -> Decimal? {
        guard !text.isEmpty,
            text.range(of: pattern, options: .regularExpression) != nil
        else {
            return nil
        }
        return Decimal(string: text, locale: posix)
    }

    /// Trims and normalizes a comma decimal separator, then parses strictly.
    static func parseInput(_ text: String) -> Decimal? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let normalized = trimmed.replacingOccurrences(of: ",", with: ".")
        return parse(normalized)
    }

    static func parsePositiveInput(_ text: String) -> Decimal? {
        guard let value = parseInput(text), value > 0 else { return nil }
        return value
    }

    static func parseNonNegativeInput(_ text: String) -> Decimal? {
        guard let value = parseInput(text), value >= 0 else { return nil }
        return value
    }
}
