import Foundation

/// How a dive entered the water (GLOSSARY: Entry; ADR-0007).
public enum Entry: String, Codable, Sendable, CaseIterable {
    case shore
    case boat
    case other
}

/// The leadership role a Person held on a Dive (GLOSSARY: Dive leader,
/// Instructor; ADR-0019).
public enum DiveLeadershipRole: String, Codable, Sendable, CaseIterable {
    case diveLeader
    case instructor
}

/// One optional leadership relationship on a Dive: the role plus the Person who
/// held it.
///
/// Modelling leadership as a single value is what makes "Dive leader and
/// Instructor both set" unrepresentable — choosing the other role replaces the
/// relationship (GLOSSARY: Dive leader, Instructor; ADR-0019).
public struct DiveLeadership: Hashable, Sendable, Codable {
    public var role: DiveLeadershipRole
    public var personID: UUID

    public init(role: DiveLeadershipRole, personID: UUID) {
        self.role = role
        self.personID = personID
    }
}

/// The part the diver logging the Dive played — Dive leader, Instructor or
/// Student (GLOSSARY: Own role; ADR-0019). Unset means an ordinary
/// recreational dive; it is chosen by the diver, never derived.
public enum OwnRole: String, Codable, Sendable, CaseIterable {
    case diveLeader
    case instructor
    case student
}

/// Good Dive-owned logbook conditions on a dive (SPEC §2.4).
public struct DiveConditions: Hashable, Sendable, Codable {
    public var weather: String?
    /// Horizontal visibility as a canonical distance (ADR-0009); entered and
    /// displayed in the Display unit.
    public var visibility: Depth?
    public var airTemperature: Temperature?

    public init(
        weather: String? = nil,
        visibility: Depth? = nil,
        airTemperature: Temperature? = nil
    ) {
        self.weather = weather
        self.visibility = visibility
        self.airTemperature = airTemperature
    }

    private enum CodingKeys: String, CodingKey { case weather, visibility, airTemperature }

    /// Decodes conditions, ignoring an older free-text `visibility` string
    /// (no such data exists to convert; ADR-0009).
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        weather = try container.decodeIfPresent(String.self, forKey: .weather)
        if (try? container.decodeIfPresent(String.self, forKey: .visibility)) != nil {
            visibility = nil
        } else {
            visibility = try container.decodeIfPresent(Depth.self, forKey: .visibility)
        }
        airTemperature = try container.decodeIfPresent(Temperature.self, forKey: .airTemperature)
    }
}

/// The dive time in the dive computer's closing record (GLOSSARY: Device
/// duration), retained alongside the derived in-water duration (ADR-0005).
public struct DeviceDuration: Hashable, Sendable, Codable {
    /// Closing-record dive time in whole seconds (PNF closing record 0x20 +6).
    public let seconds: Int

    public init(seconds: Int) {
        self.seconds = seconds
    }
}

/// The origin of a dive's canonical identity (SPEC §2.1 / ADR-0002).
public enum DiveIdentityKind: String, Codable, Sendable, CaseIterable {
    /// Deterministic identity derived from `(computer serial, PNF fingerprint)`.
    case computerSource
    /// Locally created dive with a local UUID.
    case manual
    /// Second half of a split, derived deterministically from the original
    /// dive identity plus its split point.
    case splitDerived
}

/// A logged dive as the user sees it — derived from one or more Source
/// records, merged, or manually entered (GLOSSARY: Dive).
///
/// Logbook fields are Good Dive-owned (ADR-0007); imported readings and
/// overrides live on `SourceRecord` and `Override` respectively so re-import
/// never clobbers user data (ADR-0003).
public struct Dive: Identifiable, Hashable, Sendable, Codable {
    public let id: UUID
    public var identityKind: DiveIdentityKind
    /// Canonical source records this dive is derived from; unioned across
    /// merges and sorted for deterministic value equality.
    public var sourceRecordIDs: [UUID]
    public var createdAt: Date
    public var startDateTime: LocalDateTime?
    /// Unit system this dive is evaluated in (ADR-0004); never changed by
    /// display-preference changes.
    public var unitSystem: UnitSystem
    public var waterType: WaterType?

    // Logbook metadata (SPEC §2.4).
    public var name: String?
    public var diveNumber: Int?
    public var diveSiteID: UUID?
    public var teammateIDs: [UUID]
    public var labelIDs: [UUID]
    public var notes: String?
    public var conditions: DiveConditions
    public var entry: Entry?
    /// Total weight carried on this dive (GLOSSARY: Weight carried).
    public var weightCarried: WeightCarried?
    public var equipmentConfigurationID: UUID?
    /// A dive links at most one Weight check (SPEC §2.3).
    public var weightCheckID: UUID?
    /// The optional leadership relationship: a Dive leader or an Instructor,
    /// never both (GLOSSARY: Dive leader, Instructor; ADR-0019).
    public var leadership: DiveLeadership?
    /// The diver's own part in the dive; nil is an ordinary recreational dive
    /// (GLOSSARY: Own role; ADR-0019).
    public var ownRole: OwnRole?
    /// The Trip this dive belongs to; at most one, nil when not grouped
    /// (GLOSSARY: Trip; ADR-0019).
    public var tripID: UUID?
    /// A Dive's own Operator, overriding the one it would inherit from its
    /// Trip; nil means it inherits (GLOSSARY: Operator; ADR-0019). The
    /// effective Operator is never copied onto the Dive.
    public var operatorOverrideID: UUID?
    /// Incremented whenever derived logbook fields change; lets Unmerge/Unsplit
    /// detect edits made since the derived operation (SPEC §2.1).
    public var logbookRevision: Int

    public init(
        id: UUID,
        identityKind: DiveIdentityKind = .manual,
        sourceRecordIDs: [UUID] = [],
        createdAt: Date,
        startDateTime: LocalDateTime? = nil,
        unitSystem: UnitSystem = .metric,
        waterType: WaterType? = nil,
        name: String? = nil,
        diveNumber: Int? = nil,
        diveSiteID: UUID? = nil,
        teammateIDs: [UUID] = [],
        labelIDs: [UUID] = [],
        notes: String? = nil,
        conditions: DiveConditions = DiveConditions(),
        entry: Entry? = nil,
        weightCarried: WeightCarried? = nil,
        equipmentConfigurationID: UUID? = nil,
        weightCheckID: UUID? = nil,
        leadership: DiveLeadership? = nil,
        ownRole: OwnRole? = nil,
        tripID: UUID? = nil,
        operatorOverrideID: UUID? = nil,
        logbookRevision: Int = 0
    ) {
        self.id = id
        self.identityKind = identityKind
        self.sourceRecordIDs = sourceRecordIDs
        self.createdAt = createdAt
        self.startDateTime = startDateTime
        self.unitSystem = unitSystem
        self.waterType = waterType
        self.name = name
        self.diveNumber = diveNumber
        self.diveSiteID = diveSiteID
        self.teammateIDs = teammateIDs
        self.labelIDs = labelIDs
        self.notes = notes
        self.conditions = conditions
        self.entry = entry
        self.weightCarried = weightCarried
        self.equipmentConfigurationID = equipmentConfigurationID
        self.weightCheckID = weightCheckID
        self.leadership = leadership
        self.ownRole = ownRole
        self.tripID = tripID
        self.operatorOverrideID = operatorOverrideID
        self.logbookRevision = logbookRevision
    }
}

/// The immutable imported dive computer record (GLOSSARY: Source record).
///
/// Its canonical identity is `(computerSerial, fingerprint)` and its UUID is
/// derived deterministically so re-imports and multi-device sync converge by
/// upsert. Raw PNF bytes are kept byte-for-byte for archive export; the sample
/// series is stored separately as immutable `SampleChunk` records.
public struct SourceRecord: Identifiable, Hashable, Sendable, Codable {
    public let computerSerial: DiveComputerSerial
    public let fingerprint: PNFFingerprint
    public let rawPNF: Data
    public let createdAt: Date
    /// Opening-record timestamp carried by the fingerprint.
    public var startDateTime: LocalDateTime?
    /// PNF final-record model byte (13 = Peregrine TX).
    public var modelCode: Int?
    public var firmwareVersion: String?
    public var firmwareNumber: Int?
    public var logversion: Int?
    public var sampleIntervalMilliseconds: Int?
    /// The unit flag the computer reported in this record (ADR-0009).
    public var sourceUnitSystem: UnitSystem?
    /// Raw density byte value from the opening record (1000/1020/1030).
    public var densityKilogramsPerCubicMetre: Int?
    /// Closing-record Device duration (seconds).
    public var deviceDuration: DeviceDuration?
    /// Closing-record maximum depth.
    public var deviceMaxDepth: Depth?
    /// Imported summary average depth when present (fallback for SCR).
    public var deviceAverageDepth: Depth?
    /// Dive number as reported by the computer; editable on `Dive`.
    public var diveNumber: Int?
    public var sampleCount: Int

    public var identity: SourceRecordIdentity {
        SourceRecordIdentity(computerSerial: computerSerial, fingerprint: fingerprint)
    }

    /// Canonical deterministic UUID (ADR-0002).
    public var id: UUID {
        identity.deterministicUUID
    }

    public init(
        computerSerial: DiveComputerSerial,
        fingerprint: PNFFingerprint,
        rawPNF: Data,
        createdAt: Date,
        startDateTime: LocalDateTime? = nil,
        modelCode: Int? = nil,
        firmwareVersion: String? = nil,
        firmwareNumber: Int? = nil,
        logversion: Int? = nil,
        sampleIntervalMilliseconds: Int? = nil,
        sourceUnitSystem: UnitSystem? = nil,
        densityKilogramsPerCubicMetre: Int? = nil,
        deviceDuration: DeviceDuration? = nil,
        deviceMaxDepth: Depth? = nil,
        deviceAverageDepth: Depth? = nil,
        diveNumber: Int? = nil,
        sampleCount: Int = 0
    ) {
        self.computerSerial = computerSerial
        self.fingerprint = fingerprint
        self.rawPNF = rawPNF
        self.createdAt = createdAt
        self.startDateTime = startDateTime
        self.modelCode = modelCode
        self.firmwareVersion = firmwareVersion
        self.firmwareNumber = firmwareNumber
        self.logversion = logversion
        self.sampleIntervalMilliseconds = sampleIntervalMilliseconds
        self.sourceUnitSystem = sourceUnitSystem
        self.densityKilogramsPerCubicMetre = densityKilogramsPerCubicMetre
        self.deviceDuration = deviceDuration
        self.deviceMaxDepth = deviceMaxDepth
        self.deviceAverageDepth = deviceAverageDepth
        self.diveNumber = diveNumber
        self.sampleCount = sampleCount
    }
}

/// An immutable child chunk of a source record's compressed sample series,
/// keyed by source-record identity + chunk index (SPEC §3).
public struct SampleChunk: Identifiable, Hashable, Sendable, Codable {
    public let sourceRecordID: UUID
    public let chunkIndex: Int
    /// Compressed sample payload. Immutable once written.
    public let payload: Data

    /// Deterministic UUID keyed by source-record identity + chunk index.
    public var id: UUID {
        DeterministicUUID.sampleChunk(sourceRecordID: sourceRecordID, chunkIndex: chunkIndex)
    }

    public init(sourceRecordID: UUID, chunkIndex: Int, payload: Data) {
        self.sourceRecordID = sourceRecordID
        self.chunkIndex = chunkIndex
        self.payload = payload
    }
}

/// Pressure transmitter tank slot reported by the dive computer (T1–T4).
public enum TankSlot: Int, Codable, Sendable, CaseIterable {
    case t1 = 1
    case t2 = 2
    case t3 = 3
    case t4 = 4
}

/// Transmitter battery bits carried in the top four bits of a PNF pressure
/// word: 0 normal, 1 critical, 2 warning (SPEC §4.2–4.3).
public enum TransmitterBatteryLevel: Int, Codable, Sendable, CaseIterable {
    case normal = 0
    case critical = 1
    case warning = 2
}

/// Why a pressure series has a gap; derived from PNF AI sentinel words and
/// never interpolated (GLOSSARY: Pressure gap; ADR-0003).
public enum PressureGapReason: String, Codable, Sendable, CaseIterable {
    /// `0xFFFF` — AI off.
    case aiOff
    /// `0xFFFE` — no comms 90 s+.
    case noSignal90SecondsPlus
    /// `0xFFFD` — no comms 30 s.
    case noSignal30Seconds
    /// `0xFFFC` — transmitter not paired.
    case transmitterNotPaired
    /// Any other sentinel word (`>= 0xFFF0`) that carries no reading.
    case unknownSentinel
}

/// A single tank-pressure reading: either a valid pressure with its battery
/// level, or a reasoned gap. Missing data is never zero-filled (ADR-0003).
public enum PressureReading: Hashable, Sendable, Codable {
    case pressure(Pressure, battery: TransmitterBatteryLevel)
    case gap(PressureGapReason)
}

/// One tank slot's reading for a single sample.
public struct GasSupplyPressureSample: Hashable, Sendable, Codable {
    public let tankSlot: TankSlot
    public let reading: PressureReading

    public init(tankSlot: TankSlot, reading: PressureReading) {
        self.tankSlot = tankSlot
        self.reading = reading
    }
}

/// A decoded sample from a source record's series.
///
/// Time is milliseconds from the source record's first sample
/// (`sampleIndex × interval` is owned by the import pipeline, #32).
public struct DiveSample: Hashable, Sendable, Codable {
    public let timeMilliseconds: Int64
    public let depth: Depth
    public let temperature: Temperature?
    public let gasSupplyPressures: [GasSupplyPressureSample]

    public init(
        timeMilliseconds: Int64,
        depth: Depth,
        temperature: Temperature? = nil,
        gasSupplyPressures: [GasSupplyPressureSample] = []
    ) {
        self.timeMilliseconds = timeMilliseconds
        self.depth = depth
        self.temperature = temperature
        self.gasSupplyPressures = gasSupplyPressures
    }
}

/// Provenance of an Override value (ADR-0003: overrides carry source + time).
public enum OverrideSource: String, Codable, Sendable, CaseIterable {
    case userEntered
    case imported
    case derived
}

/// Typed, canonical field keys for Overrides, including legacy aliases and
/// user-facing labels in one table (SPEC §2.1; ADR-0003).
public enum OverrideFieldKey: String, Codable, Sendable, CaseIterable {
    case scr = "scr"
    case startPressure = "scr.startPressure"
    case endPressure = "scr.endPressure"
    case duration = "scr.duration"
    case averageDepth = "scr.averageDepth"
    case diveNumber = "diveNumber"
    case weightRecommendation = "weightRecommendation"

    /// Resolves a persisted key, accepting the legacy unprefixed aliases.
    public init?(rawOrAlias raw: String) {
        switch raw {
        case "scr": self = .scr
        case "scr.startPressure", "startPressure": self = .startPressure
        case "scr.endPressure", "endPressure": self = .endPressure
        case "scr.duration", "duration": self = .duration
        case "scr.averageDepth", "averageDepth": self = .averageDepth
        case "diveNumber": self = .diveNumber
        case "weightRecommendation": self = .weightRecommendation
        default: return nil
        }
    }

    /// Every persisted spelling that resolves to this key.
    public var aliases: [String] {
        switch self {
        case .startPressure: [Self.startPressure.rawValue, "startPressure"]
        case .endPressure: [Self.endPressure.rawValue, "endPressure"]
        case .duration: [Self.duration.rawValue, "duration"]
        case .averageDepth: [Self.averageDepth.rawValue, "averageDepth"]
        default: [rawValue]
        }
    }

    /// User-facing Override field label.
    public var displayName: String {
        switch self {
        case .scr: "SCR"
        case .startPressure: "Start pressure"
        case .endPressure: "End pressure"
        case .duration: "Duration"
        case .averageDepth: "Average depth"
        case .diveNumber: "Dive number"
        case .weightRecommendation: "Weight recommendation"
        }
    }
}

/// A user-entered correction that takes precedence over an imported or derived
/// value while the original is preserved (GLOSSARY: Override; ADR-0003).
public struct Override: Identifiable, Hashable, Sendable, Codable {
    public let id: UUID
    /// The dive, source record or gas supply this override applies to.
    public let targetID: UUID
    /// Persisted field key (see `OverrideFieldKey`).
    public let fieldKey: String
    public let value: OverrideValue
    public let source: OverrideSource
    public let recordedAt: Date

    public init(
        id: UUID = UUID(),
        targetID: UUID,
        fieldKey: String,
        value: OverrideValue,
        source: OverrideSource = .userEntered,
        recordedAt: Date
    ) {
        self.id = id
        self.targetID = targetID
        self.fieldKey = fieldKey
        self.value = value
        self.source = source
        self.recordedAt = recordedAt
    }

    /// Typed field key when the persisted key is recognised.
    public var field: OverrideFieldKey? {
        OverrideFieldKey(rawOrAlias: fieldKey)
    }
}

/// Typed value carried by an Override. Canonical SI fixed-point values are
/// reused so overrides obey ADR-0009.
public enum OverrideValue: Hashable, Sendable, Codable {
    case depth(Depth)
    case pressure(Pressure)
    case temperature(Temperature)
    case volume(Volume)
    case mass(Mass)
    case duration(DeviceDuration)
    case text(String)
    case number(Decimal)
    case boolean(Bool)
}
