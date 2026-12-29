import Foundation

/// A calendar day with no time of day and no time zone (GLOSSARY: Local date;
/// ADR-0015). It renders the same text on every device and bridges to a stored
/// `Date` at UTC midnight, mirroring `LocalDateTime`'s fixed-UTC convention.
///
/// It is stored as its `year`, `month` and `day` fields rather than a `Date`,
/// so an archive or derivation payload written on one calendar keeps the same
/// day when read back anywhere.
public struct LocalDate: Hashable, Comparable, Sendable, Codable {
    public let year: Int
    public let month: Int
    public let day: Int

    public init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    /// Bridge from a stored value that holds the day as UTC midnight (archive
    /// tables, SwiftData attributes, editor pickers bound to the UTC zone).
    public init(storedDate date: Date) {
        let parts = Self.utcCalendar.dateComponents([.year, .month, .day], from: date)
        self.init(
            year: parts.year ?? 1970,
            month: parts.month ?? 1,
            day: parts.day ?? 1
        )
    }

    /// The persisted representation: UTC midnight on this calendar day.
    public var storedDate: Date {
        let components = DateComponents(year: year, month: month, day: day)
        return Self.utcCalendar.date(from: components) ?? Date(timeIntervalSince1970: 0)
    }

    public static func < (lhs: LocalDate, rhs: LocalDate) -> Bool {
        (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)
    }

    /// `yyyy-MM-dd`.
    public var dateText: String {
        String(format: "%04d-%02d-%02d", year, month, day)
    }

    private static let utcCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }()
}
