import Foundation

/// A clock reading with no time zone (ADR-0015): the wall-clock date and time
/// where the diver was. It is stored as the seconds since 1970 that reading
/// would be if read as UTC, which is exactly what the PNF opening timestamp
/// holds, so the persisted representation needs no conversion.
///
/// There is deliberately no implicit `Date` conversion. Every bridge to or from
/// `Date` names the calendar it uses, and rendering goes through the fixed UTC
/// calendar, so a `LocalDateTime` shows the same text on every device.
public struct LocalDateTime: Hashable, Comparable, Sendable, Codable {
    /// Seconds since 1970 of this reading interpreted as UTC.
    public let wallClockSeconds: TimeInterval

    public init(wallClockSeconds: TimeInterval) {
        self.wallClockSeconds = wallClockSeconds
    }

    /// Bridge from a stored value that holds the wall clock read as UTC (the
    /// persisted `Date` representation, archive tables, PNF timestamps).
    public init(storedWallClock date: Date) {
        wallClockSeconds = date.timeIntervalSince1970
    }

    /// The device's wall-clock reading of a real instant in `timeZone`.
    public init(instant: Date, in timeZone: TimeZone) {
        wallClockSeconds =
            instant.timeIntervalSince1970
            + TimeInterval(timeZone.secondsFromGMT(for: instant))
    }

    public init(
        year: Int,
        month: Int,
        day: Int,
        hour: Int = 0,
        minute: Int = 0,
        second: Int = 0
    ) {
        let components = DateComponents(
            year: year, month: month, day: day,
            hour: hour, minute: minute, second: second
        )
        let date = Self.utcCalendar.date(from: components) ?? Date(timeIntervalSince1970: 0)
        wallClockSeconds = date.timeIntervalSince1970
    }

    /// The persisted representation: the wall clock read as UTC.
    public var storedWallClock: Date {
        Date(timeIntervalSince1970: wallClockSeconds)
    }

    /// Calendar fields of the reading (gregorian, UTC calendar).
    public var components: DateComponents {
        Self.utcCalendar.dateComponents(
            [.year, .month, .day, .hour, .minute, .second],
            from: storedWallClock
        )
    }

    /// Midnight at the start of this reading's calendar day.
    public var startOfDay: LocalDateTime {
        LocalDateTime(storedWallClock: Self.utcCalendar.startOfDay(for: storedWallClock))
    }

    public func addingTimeInterval(_ interval: TimeInterval) -> LocalDateTime {
        LocalDateTime(wallClockSeconds: wallClockSeconds + interval)
    }

    public func timeIntervalSince(_ other: LocalDateTime) -> TimeInterval {
        wallClockSeconds - other.wallClockSeconds
    }

    public func isSameDay(as other: LocalDateTime) -> Bool {
        startOfDay == other.startOfDay
    }

    public static func < (lhs: LocalDateTime, rhs: LocalDateTime) -> Bool {
        lhs.wallClockSeconds < rhs.wallClockSeconds
    }

    /// Encodes as the stored `Date` so archives and stores written before this
    /// type existed decode unchanged.
    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        self.init(storedWallClock: try container.decode(Date.self))
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(storedWallClock)
    }

    private static let utcCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }()

    /// `yyyy-MM-dd`.
    public var dateText: String {
        let parts = components
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    /// `yyyy-MM-dd HH:mm`.
    public var dateTimeText: String {
        let parts = components
        return String(
            format: "%04d-%02d-%02d %02d:%02d",
            parts.year ?? 0, parts.month ?? 0, parts.day ?? 0,
            parts.hour ?? 0, parts.minute ?? 0
        )
    }
}
