import Foundation

/// `manifest.json` at the root of every export archive (SPEC §3; ADR-0011).
public struct ArchiveManifest: Codable, Equatable, Sendable {
    /// The archive schema version this build writes.
    ///
    /// v2 added the dive-computers table; v3 renamed the teammates table to
    /// people when Teammate became the record's role and Person the record
    /// (ADR-0011, ADR-0019).
    public static let currentSchemaVersion = 3

    /// Older archives this build still restores. Schema v1 and v2 archives
    /// carry the same people rows under the legacy teammates table.
    public static let minimumSupportedSchemaVersion = 1

    public let schemaVersion: Int
    public let exportDate: Date
    public let appVersion: String

    public init(
        schemaVersion: Int = ArchiveManifest.currentSchemaVersion,
        exportDate: Date,
        appVersion: String
    ) {
        self.schemaVersion = schemaVersion
        self.exportDate = exportDate
        self.appVersion = appVersion
    }
}

/// Errors thrown while exporting or restoring an archive.
public enum ArchiveError: Error, Equatable, Sendable {
    case unsupportedSchemaVersion(found: Int, supported: Int)
    case missingEntry(String)
    case invalidManifest(String)
    case invalidTable(String, reason: String)
    case invalidArchive(String)
}

extension ArchiveError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .unsupportedSchemaVersion(let found, let supported):
            return "Unsupported archive schema version \(found); this version supports \(supported)."
        case .missingEntry(let path):
            return "Archive is missing required entry '\(path)'."
        case .invalidManifest(let reason):
            return "Archive manifest is invalid: \(reason)."
        case .invalidTable(let table, let reason):
            return "Archive table '\(table)' is invalid: \(reason)."
        case .invalidArchive(let reason):
            return "Archive is invalid: \(reason)."
        }
    }
}

/// How restore treats existing records that are absent from the archive.
public enum ArchiveRestoreMode: Equatable, Sendable {
    /// Additive restore: reconcile archived records by canonical identity and
    /// keep every existing record not represented in the archive.
    case merge
    /// Snapshot restore: after merging the archive, delete existing records
    /// that are absent from the archive. Deletions require explicit
    /// confirmation; without it restore returns `.requiresConfirmation` and
    /// changes nothing.
    case replace
}

/// Options for one restore invocation.
public struct ArchiveRestoreOptions: Equatable, Sendable {
    public var mode: ArchiveRestoreMode
    /// Must be true for `.replace` restore to delete existing records absent
    /// from the archive.
    public var confirmDeletions: Bool
    /// Injected clock used for reconcile aliases/tombstones.
    public var now: Date

    public init(
        mode: ArchiveRestoreMode = .merge,
        confirmDeletions: Bool = false,
        now: Date = Date()
    ) {
        self.mode = mode
        self.confirmDeletions = confirmDeletions
        self.now = now
    }
}

/// Existing store records absent from an archive, which a confirmed `.replace`
/// restore would delete.
public struct ArchiveDeletionPlan: Equatable, Sendable {
    public let diveIDs: [UUID]
    public let sourceRecordIDs: [UUID]
    public let sampleChunkIDs: [UUID]
    public let gasSupplyIDs: [UUID]
    public let transmitterIDs: [UUID]
    public let pressureGapIDs: [UUID]
    public let derivationIDs: [UUID]
    public let equipmentConfigurationIDs: [UUID]
    public let weightCheckIDs: [UUID]
    public let diveSiteIDs: [UUID]
    public let personIDs: [UUID]
    public let operatorIDs: [UUID]
    public let tripIDs: [UUID]
    public let labelIDs: [UUID]
    public let overrideIDs: [UUID]
    public let aliasSourceIdentities: [UUID]
    public let tombstoneAbsorbedDiveIDs: [UUID]
    public let diveComputerSerials: [DiveComputerSerial]

    public static let empty = ArchiveDeletionPlan()

    public init(
        diveIDs: [UUID] = [],
        sourceRecordIDs: [UUID] = [],
        sampleChunkIDs: [UUID] = [],
        gasSupplyIDs: [UUID] = [],
        transmitterIDs: [UUID] = [],
        pressureGapIDs: [UUID] = [],
        derivationIDs: [UUID] = [],
        equipmentConfigurationIDs: [UUID] = [],
        weightCheckIDs: [UUID] = [],
        diveSiteIDs: [UUID] = [],
        personIDs: [UUID] = [],
        operatorIDs: [UUID] = [],
        tripIDs: [UUID] = [],
        labelIDs: [UUID] = [],
        overrideIDs: [UUID] = [],
        aliasSourceIdentities: [UUID] = [],
        tombstoneAbsorbedDiveIDs: [UUID] = [],
        diveComputerSerials: [DiveComputerSerial] = []
    ) {
        self.diveIDs = diveIDs
        self.sourceRecordIDs = sourceRecordIDs
        self.sampleChunkIDs = sampleChunkIDs
        self.gasSupplyIDs = gasSupplyIDs
        self.transmitterIDs = transmitterIDs
        self.pressureGapIDs = pressureGapIDs
        self.derivationIDs = derivationIDs
        self.equipmentConfigurationIDs = equipmentConfigurationIDs
        self.weightCheckIDs = weightCheckIDs
        self.diveSiteIDs = diveSiteIDs
        self.personIDs = personIDs
        self.operatorIDs = operatorIDs
        self.tripIDs = tripIDs
        self.labelIDs = labelIDs
        self.overrideIDs = overrideIDs
        self.aliasSourceIdentities = aliasSourceIdentities
        self.tombstoneAbsorbedDiveIDs = tombstoneAbsorbedDiveIDs
        self.diveComputerSerials = diveComputerSerials
    }

    public var isEmpty: Bool {
        totalCount == 0
    }

    public var totalCount: Int {
        diveIDs.count
            + sourceRecordIDs.count
            + sampleChunkIDs.count
            + gasSupplyIDs.count
            + transmitterIDs.count
            + pressureGapIDs.count
            + derivationIDs.count
            + equipmentConfigurationIDs.count
            + weightCheckIDs.count
            + diveSiteIDs.count
            + personIDs.count
            + operatorIDs.count
            + tripIDs.count
            + labelIDs.count
            + overrideIDs.count
            + aliasSourceIdentities.count
            + tombstoneAbsorbedDiveIDs.count
            + diveComputerSerials.count
    }
}

/// Returned when a `.replace` restore would delete existing data and the
/// caller has not confirmed deletions. The store is left untouched.
public struct ArchiveRestoreConfirmation: Equatable, Sendable {
    public let schemaVersion: Int
    public let deletionPlan: ArchiveDeletionPlan

    public init(schemaVersion: Int, deletionPlan: ArchiveDeletionPlan) {
        self.schemaVersion = schemaVersion
        self.deletionPlan = deletionPlan
    }
}

/// Result of a completed restore.
public struct ArchiveRestoreReport: Equatable, Sendable {
    public let schemaVersion: Int
    public let exportDate: Date
    public let appVersion: String
    /// Existing records deleted by a confirmed `.replace` restore.
    public let deleted: ArchiveDeletionPlan
    /// Duplicate/absorbed dive IDs reconciled away by the deterministic
    /// canonical-identity rules during restore.
    public let removedDiveIDs: [UUID]

    public init(
        schemaVersion: Int,
        exportDate: Date,
        appVersion: String,
        deleted: ArchiveDeletionPlan,
        removedDiveIDs: [UUID]
    ) {
        self.schemaVersion = schemaVersion
        self.exportDate = exportDate
        self.appVersion = appVersion
        self.deleted = deleted
        self.removedDiveIDs = removedDiveIDs
    }
}

/// Outcome of `ArchiveRestorer.restore`.
public enum ArchiveRestoreOutcome: Equatable, Sendable {
    case restored(ArchiveRestoreReport)
    case requiresConfirmation(ArchiveRestoreConfirmation)
}

/// Archive entry paths shared by export and restore.
enum ArchiveLayout {
    static let manifest = "manifest.json"
    static let dives = "tables/dives.json"
    static let sourceRecords = "tables/source-records.json"
    static let diveComputers = "tables/dive-computers.json"
    static let sampleChunks = "tables/sample-chunks.json"
    static let gasSupplies = "tables/gas-supplies.json"
    static let transmitters = "tables/transmitters.json"
    static let pressureGaps = "tables/pressure-gaps.json"
    static let diveDerivations = "tables/dive-derivations.json"
    static let equipmentConfigurations = "tables/equipment-configurations.json"
    static let weightChecks = "tables/weight-checks.json"
    static let diveSites = "tables/dive-sites.json"
    static let people = "tables/people.json"
    static let legacyTeammates = "tables/teammates.json"
    static let operators = "tables/operators.json"
    static let trips = "tables/trips.json"
    static let labels = "tables/labels.json"
    static let overrides = "tables/overrides.json"
    static let aliases = "tables/aliases.json"
    static let tombstones = "tables/tombstones.json"
    static let settings = "tables/settings.json"
    static let pnfDirectory = "pnf/"
    static let csvSummary = "dives.csv"

    static func pnfPath(forSourceRecordID id: UUID) -> String {
        pnfDirectory + id.uuidString.lowercased() + ".pnf"
    }
}

/// Deterministic JSON coding shared by archive tables.
enum ArchiveJSON {
    static func encode<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(value)
    }

    static func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        try JSONDecoder().decode(type, from: data)
    }
}
