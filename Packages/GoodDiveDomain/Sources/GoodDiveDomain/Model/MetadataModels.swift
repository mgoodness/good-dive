import Foundation

/// Manually entered coordinates for a Dive site.
public struct GeoCoordinates: Hashable, Sendable, Codable {
    public var latitude: Decimal
    public var longitude: Decimal

    public init(latitude: Decimal, longitude: Decimal) {
        self.latitude = latitude
        self.longitude = longitude
    }
}

/// A reusable named place where a dive happens: a name, optional location
/// text and optional coordinates (GLOSSARY: Dive site; ADR-0007).
public struct DiveSite: Identifiable, Hashable, Sendable, Codable, ReusableMetadataRecord {
    public let id: UUID
    public var createdAt: Date
    public var name: String
    public var location: String?
    public var coordinates: GeoCoordinates?

    public init(
        id: UUID = UUID(),
        createdAt: Date,
        name: String,
        location: String? = nil,
        coordinates: GeoCoordinates? = nil
    ) {
        self.id = id
        self.createdAt = createdAt
        self.name = name
        self.location = location
        self.coordinates = coordinates
    }
}

/// A reusable person in the logbook: a name plus optional notes, referenced by
/// a Dive as a Teammate (GLOSSARY: Person; ADR-0007, ADR-0019).
public struct Person: Identifiable, Hashable, Sendable, Codable, ReusableMetadataRecord {
    public let id: UUID
    public var createdAt: Date
    public var name: String
    public var notes: String?

    public init(
        id: UUID = UUID(),
        createdAt: Date,
        name: String,
        notes: String? = nil
    ) {
        self.id = id
        self.createdAt = createdAt
        self.name = name
        self.notes = notes
    }
}

/// How an Operator ran or hosted dives and trips (GLOSSARY: Operator type).
///
/// A closed classification used for display and filtering only: every type
/// shares the same Operator fields and no type changes behaviour. Optional on
/// an Operator, so an operator whose type is unknown can still be saved.
public enum OperatorType: String, CaseIterable, Hashable, Sendable, Codable {
    case diveShop
    case resort
    case liveaboard
    case other
}

/// A reusable dive operator - a dive shop, resort, liveaboard or other
/// organisation that ran or hosted a dive or trip: a name plus an optional
/// type, location text and notes (GLOSSARY: Operator; ADR-0007, ADR-0019).
public struct Operator: Identifiable, Hashable, Sendable, Codable, ReusableMetadataRecord {
    public let id: UUID
    public var createdAt: Date
    public var name: String
    public var type: OperatorType?
    public var location: String?
    public var notes: String?

    public init(
        id: UUID = UUID(),
        createdAt: Date,
        name: String,
        type: OperatorType? = nil,
        location: String? = nil,
        notes: String? = nil
    ) {
        self.id = id
        self.createdAt = createdAt
        self.name = name
        self.type = type
        self.location = location
        self.notes = notes
    }
}

/// A reusable, flat grouping of Dives: a trimmed required name, optional start
/// and end Local date days, one optional Operator, optional location text and
/// notes (GLOSSARY: Trip; ADR-0019).
///
/// A Trip is deliberately flat: no parent/side-trip link, no multi-part
/// structure. Its dates are stored rather than derived from member Dives, and
/// it supplies no defaults to them.
public struct Trip: Identifiable, Hashable, Sendable, Codable, ReusableMetadataRecord {
    public let id: UUID
    public var createdAt: Date
    public var name: String
    public var startDay: LocalDate?
    public var endDay: LocalDate?
    public var operatorID: UUID?
    public var location: String?
    public var notes: String?

    public init(
        id: UUID = UUID(),
        createdAt: Date,
        name: String,
        startDay: LocalDate? = nil,
        endDay: LocalDate? = nil,
        operatorID: UUID? = nil,
        location: String? = nil,
        notes: String? = nil
    ) {
        self.id = id
        self.createdAt = createdAt
        self.name = name
        self.startDay = startDay
        self.endDay = endDay
        self.operatorID = operatorID
        self.location = location
        self.notes = notes
    }
}

/// A flat, user-defined classification label applied to dives for filtering and
/// querying (GLOSSARY: Label; ADR-0007). Case-insensitive uniqueness and
/// rename/delete semantics are owned by the metadata model (#37).
public struct Label: Identifiable, Hashable, Sendable, Codable, ReusableMetadataRecord {
    public let id: UUID
    public var createdAt: Date
    public var name: String

    public init(id: UUID = UUID(), createdAt: Date, name: String) {
        self.id = id
        self.createdAt = createdAt
        self.name = name
    }
}

/// App-level persisted preferences: display units, optional diver body mass,
/// the last Gas plan Planning SCR Override, team size and the default Cylinder
/// for new Gas supplies (SPEC §6.2 Settings).
///
/// Body mass is stored as canonical grams (ADR-0009); changing display units
/// never rewrites it. Older persisted archives that predate the
/// default Cylinder decode it as the 12 L single fallback.
///
/// `hasExplicitDefaultCylinder` distinguishes a legacy/unset default (12 L
/// single for new Gas supplies and Equipment configurations, while the Gas
/// plan keeps its unit-based default) from a default the user chose in
/// Settings (even when that choice is 12 L single). Older archives decode it as
/// `false` so existing installs stay unchanged until an explicit pick.
public struct AppSettings: Hashable, Sendable, Codable {
    public var displayUnitSystem: UnitSystem
    public var bodyMass: Mass?
    /// Last Gas plan Override, stored in the plan's pinned unit system; nil
    /// means the GUE default applies to the next plan.
    public var defaultPlanningSCR: SCR?
    public var teamSize: Int
    public var defaultCylinder: DefaultCylinder
    public var hasExplicitDefaultCylinder: Bool
    /// When on, every import first runs a **Clock sync** (#83). Off by default;
    /// older archives and synced settings without the key decode as `false`.
    public var syncComputerClockOnImport: Bool

    public init(
        displayUnitSystem: UnitSystem = .metric,
        bodyMass: Mass? = nil,
        defaultPlanningSCR: SCR? = nil,
        teamSize: Int = 2,
        defaultCylinder: DefaultCylinder = .fallback,
        hasExplicitDefaultCylinder: Bool = false,
        syncComputerClockOnImport: Bool = false
    ) {
        self.displayUnitSystem = displayUnitSystem
        self.bodyMass = bodyMass
        self.defaultPlanningSCR = defaultPlanningSCR
        self.teamSize = teamSize
        self.defaultCylinder = defaultCylinder
        self.hasExplicitDefaultCylinder = hasExplicitDefaultCylinder
        self.syncComputerClockOnImport = syncComputerClockOnImport
    }

    private enum CodingKeys: String, CodingKey {
        case displayUnitSystem
        case bodyMass
        case defaultPlanningSCR
        case teamSize
        case defaultCylinder
        case hasExplicitDefaultCylinder
        case syncComputerClockOnImport
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        displayUnitSystem =
            try container.decodeIfPresent(
                UnitSystem.self,
                forKey: .displayUnitSystem
            ) ?? .metric
        bodyMass = try container.decodeIfPresent(Mass.self, forKey: .bodyMass)
        defaultPlanningSCR = try container.decodeIfPresent(SCR.self, forKey: .defaultPlanningSCR)
        teamSize = try container.decodeIfPresent(Int.self, forKey: .teamSize) ?? 2
        defaultCylinder =
            try container.decodeIfPresent(
                DefaultCylinder.self,
                forKey: .defaultCylinder
            ) ?? .fallback
        hasExplicitDefaultCylinder =
            try container.decodeIfPresent(
                Bool.self,
                forKey: .hasExplicitDefaultCylinder
            ) ?? false
        syncComputerClockOnImport =
            try container.decodeIfPresent(
                Bool.self,
                forKey: .syncComputerClockOnImport
            ) ?? false
    }
}
