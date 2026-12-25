import Foundation

/// Deterministic `yyyy-MM-dd` date rendering used by the display-name fallback
/// (SPEC §2.4). Injectable so tests and UI can pin time zone/locale.
public struct MetadataDateFormatter: Hashable, Sendable {
    public var timeZone: TimeZone
    public var locale: Locale

    public init(timeZone: TimeZone = .current, locale: Locale = .current) {
        self.timeZone = timeZone
        self.locale = locale
    }

    public static let utcTesting = MetadataDateFormatter(
        timeZone: TimeZone(secondsFromGMT: 0)!,
        locale: Locale(identifier: "en_US_POSIX")
    )

    public func string(from date: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        calendar.locale = locale
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        let year = parts.year ?? 0
        let month = parts.month ?? 0
        let day = parts.day ?? 0
        return String(format: "%04d-%02d-%02d", year, month, day)
    }
}

/// Which fallback supplied a dive's display name (SPEC §2.4).
public enum DiveDisplayNameSource: String, Sendable, Codable, CaseIterable {
    case name
    case diveSite
    case diveNumber
    case date
    case placeholder
}

/// Resolved log-list display name and the source of the value.
public struct DiveDisplayName: Hashable, Sendable, Codable {
    public let value: String
    public let source: DiveDisplayNameSource

    public init(value: String, source: DiveDisplayNameSource) {
        self.value = value
        self.source = source
    }
}

/// Display-name fallback chain: Name → Dive site name → "Dive #N" → date
/// (SPEC §2.4). An empty dive still falls back to its imported date.
public enum DiveDisplayNameResolver {
    public static func resolve(
        for dive: Dive,
        siteName: String?,
        dateFormatter: MetadataDateFormatter = MetadataDateFormatter()
    ) -> DiveDisplayName {
        if let name = nonBlank(dive.name) {
            return DiveDisplayName(value: name, source: .name)
        }
        if let site = nonBlank(siteName) {
            return DiveDisplayName(value: site, source: .diveSite)
        }
        if let number = dive.diveNumber {
            return DiveDisplayName(value: "Dive #\(number)", source: .diveNumber)
        }
        if let startTime = dive.startTime {
            return DiveDisplayName(value: dateFormatter.string(from: startTime), source: .date)
        }
        return DiveDisplayName(value: "Dive", source: .placeholder)
    }

    private static func nonBlank(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

/// Fields shown in each log-list row and their fixed order (SPEC §2.4).
public enum DiveListField: String, Sendable, Codable, CaseIterable {
    case displayName
    case dateTime
    case duration
    case maxDepth
    case siteName
}

/// Fixed log-list row field order: display name, date/time, duration, max
/// depth, and site only when it is not already the display name.
public enum DiveListLayout {
    public static let fields: [DiveListField] = [.displayName, .dateTime, .duration, .maxDepth, .siteName]
}

/// Metadata portion of a log-list row: the display name plus the site label
/// when it is distinct from the display name.
public struct DiveListRow: Hashable, Sendable, Codable {
    public let displayName: DiveDisplayName
    public let siteName: String?

    public init(displayName: DiveDisplayName, siteName: String?) {
        self.displayName = displayName
        self.siteName = siteName
    }
}

public enum DiveListRowResolver {
    public static func resolve(
        for dive: Dive,
        siteName: String?,
        dateFormatter: MetadataDateFormatter = MetadataDateFormatter()
    ) -> DiveListRow {
        let displayName = DiveDisplayNameResolver.resolve(
            for: dive,
            siteName: siteName,
            dateFormatter: dateFormatter
        )
        let trimmedSite = siteName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let distinctSite = trimmedSite.flatMap { site in
            site.isEmpty || site == displayName.value ? nil : site
        }
        return DiveListRow(displayName: displayName, siteName: distinctSite)
    }
}

/// Dive-detail field groups (SPEC §2.4, issue #16).
public enum DiveDetailSection: String, Sendable, Codable, CaseIterable {
    case header
    case logbook
    case equipmentAndWeightCheck
    case derivedValues
    case profile
}

/// Fields grouped within the dive-detail sections.
public enum DiveDetailField: String, Sendable, Codable, CaseIterable {
    // Header
    case name
    case site
    case date
    case duration
    case maxDepth
    // Logbook
    case diveNumber
    case teammates
    case conditions
    case entry
    case labels
    case notes
    // Equipment and weight check
    case equipmentConfiguration
    case weightCheck
    // Derived values
    case scr
    case surfaceInterval
    // Profile
    case profile
}

public enum DiveDetailLayout {
    public static let sections: [DiveDetailSection] = [
        .header,
        .logbook,
        .equipmentAndWeightCheck,
        .derivedValues,
        .profile,
    ]

    public static func fields(in section: DiveDetailSection) -> [DiveDetailField] {
        switch section {
        case .header:
            return [.name, .site, .date, .duration, .maxDepth]
        case .logbook:
            return [.diveNumber, .teammates, .conditions, .entry, .labels, .notes]
        case .equipmentAndWeightCheck:
            return [.equipmentConfiguration, .weightCheck]
        case .derivedValues:
            return [.scr, .surfaceInterval]
        case .profile:
            return [.profile]
        }
    }
}
