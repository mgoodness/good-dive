import Foundation

/// Errors thrown by `GoodDiveStore` implementations.
public enum GoodDiveStoreError: Error, Equatable, Sendable {
    /// A bundle failed validation before the transaction started.
    case invalidBundle(reason: String)
    /// A requested entity does not exist.
    case notFound(id: UUID)
}

/// A transactional import commit for one immutable source record and its
/// derived dive, sample chunks, gas supplies and pressure gaps.
///
/// `upsertImportedBundle` commits all of these atomically (per-dive atomicity,
/// ADR-0012) and is idempotent by the source record's canonical deterministic
/// identity.
public struct SourceRecordBundle: Hashable, Sendable, Codable {
    public var sourceRecord: SourceRecord
    public var dive: Dive
    public var sampleChunks: [SampleChunk]
    public var gasSupplies: [GasSupply]
    public var transmitters: [Transmitter]
    public var pressureGaps: [PressureGap]

    public init(
        sourceRecord: SourceRecord,
        dive: Dive,
        sampleChunks: [SampleChunk],
        gasSupplies: [GasSupply],
        transmitters: [Transmitter] = [],
        pressureGaps: [PressureGap]
    ) {
        self.sourceRecord = sourceRecord
        self.dive = dive
        self.sampleChunks = sampleChunks
        self.gasSupplies = gasSupplies
        self.transmitters = transmitters
        self.pressureGaps = pressureGaps
    }
}

/// Result of `upsertImportedBundle`.
public enum SourceRecordUpsertOutcome: Hashable, Sendable, Codable {
    /// A new source record and derived dive were committed.
    case inserted
    /// The canonical identity already existed; source-derived fields and
    /// chunks were refreshed while logbook edits and overrides were preserved.
    case refreshed
    /// The source identity is absorbed or split; it resolves to the derived
    /// dive(s) and no original dive is recreated.
    case resolvedToAlias([UUID])
}

/// Query for dives, combining any-match label filtering with site, teammate,
/// Dive leader, Instructor, computer and inclusive date bounds (SPEC §2.4,
/// §7.3; ADR-0019).
public struct DiveQuery: Hashable, Sendable, Codable {
    /// When non-empty, a dive matches if it carries at least one of these labels.
    public var labelIDs: [UUID]
    public var diveSiteID: UUID?
    public var teammateID: UUID?
    /// Matches dives whose leadership relationship is this Person as Dive leader.
    /// Distinct from `teammateID`: leading a dive does not make the Person a
    /// Teammate (GLOSSARY: Dive leader; ADR-0019).
    public var leaderPersonID: UUID?
    /// Matches dives whose leadership relationship is this Person as Instructor.
    public var instructorPersonID: UUID?
    /// Matches dives linked to this Trip (GLOSSARY: Trip; ADR-0019).
    public var tripID: UUID?
    /// Matches dives whose **effective** Operator is this Operator, whether it
    /// is the Dive's own override or inherited from its Trip (GLOSSARY:
    /// Operator; ADR-0019).
    public var operatorID: UUID?
    /// Matches dives with a source record from this computer; manual dives
    /// match no computer.
    public var computerSerial: DiveComputerSerial?
    /// Inclusive lower bound on `Dive.startDateTime`.
    public var startDate: LocalDateTime?
    /// Inclusive upper bound on `Dive.startDateTime`.
    public var endDate: LocalDateTime?
    /// When false (default), dives hidden by a Tombstone are omitted.
    public var includeTombstoned: Bool

    public init(
        labelIDs: [UUID] = [],
        diveSiteID: UUID? = nil,
        teammateID: UUID? = nil,
        leaderPersonID: UUID? = nil,
        instructorPersonID: UUID? = nil,
        tripID: UUID? = nil,
        operatorID: UUID? = nil,
        computerSerial: DiveComputerSerial? = nil,
        startDate: LocalDateTime? = nil,
        endDate: LocalDateTime? = nil,
        includeTombstoned: Bool = false
    ) {
        self.labelIDs = labelIDs
        self.diveSiteID = diveSiteID
        self.teammateID = teammateID
        self.leaderPersonID = leaderPersonID
        self.instructorPersonID = instructorPersonID
        self.tripID = tripID
        self.operatorID = operatorID
        self.computerSerial = computerSerial
        self.startDate = startDate
        self.endDate = endDate
        self.includeTombstoned = includeTombstoned
    }
}

/// Resolution of a canonical dive/source identity through aliases and
/// tombstones (SPEC §2.1).
public struct ResolvedDiveIdentity: Hashable, Sendable, Codable {
    public let identity: UUID
    public let diveIDs: [UUID]
    public let isTombstoned: Bool
    public let aliasKind: AliasKind?

    public init(
        identity: UUID,
        diveIDs: [UUID],
        isTombstoned: Bool,
        aliasKind: AliasKind?
    ) {
        self.identity = identity
        self.diveIDs = diveIDs
        self.isTombstoned = isTombstoned
        self.aliasKind = aliasKind
    }
}

/// The resolved outcome of opening the app's logbook (SPEC §3; ADR-0008).
///
/// There is no substitute store. A logbook that cannot be opened is reported as
/// unavailable and the app shows the unavailable-logbook screen, so a launch can
/// never log into a throwaway store and lose the session's dives on quit (#112).
/// `InMemoryGoodDiveStore` remains for previews and tests only.
public enum GoodDiveStoreSetup: Sendable {
    /// The logbook opened. `usesCloudKit == false` means local-only, which the
    /// shell shows as an informational chip.
    case ready(store: any GoodDiveStore, usesCloudKit: Bool)
    /// The on-disk logbook exists but cannot be opened. `reason` is shown to the
    /// user; the store file itself is left in place.
    case unavailable(reason: String)
}

/// Repository protocol over Sendable domain value types (SPEC §3; ADR-0008).
///
/// The SwiftData + CloudKit implementation (#33) and the in-memory reference
/// store both conform to this seam; UI, import and archive talk only to it.
///
/// Conventions:
/// - All methods are `async throws` and safe to call from any concurrency
///   domain (`Sendable`).
/// - Save/upsert methods are idempotent by entity identity (`id` or canonical
///   key); deleting a missing record is a no-op.
/// - `dives()` is ordered by `startDateTime` descending (nil last), then `id`
///   ascending; tombstoned dives are hidden.
/// - `sampleChunks(sourceRecordID:)` is ordered by `chunkIndex` ascending.
/// - `pressureGaps(gasSupplyID:)` is ordered by `startSampleIndex`, then `id`.
/// - `overrides(targetID:)` is ordered by `recordedAt`, then `id`.
/// - `allX()` methods return deterministic `id`-ascending order unless noted.
public protocol GoodDiveStore: Sendable {
    // MARK: Dives

    func saveDive(_ dive: Dive) async throws
    func dive(id: UUID) async throws -> Dive?
    func dives(matching query: DiveQuery) async throws -> [Dive]
    func deleteDive(id: UUID) async throws

    // MARK: Source records and sample chunks

    func saveSourceRecord(_ record: SourceRecord) async throws
    func sourceRecord(id: UUID) async throws -> SourceRecord?
    func allSourceRecords() async throws -> [SourceRecord]
    func deleteSourceRecord(id: UUID) async throws

    func saveSampleChunk(_ chunk: SampleChunk) async throws
    func sampleChunks(sourceRecordID: UUID) async throws -> [SampleChunk]
    func deleteSampleChunk(id: UUID) async throws
    func deleteSampleChunks(sourceRecordID: UUID) async throws

    /// Atomically inserts or refreshes a complete imported dive bundle by
    /// canonical source identity, resolving absorbed/split identities through
    /// aliases instead of recreating originals.
    ///
    /// Seed policy: the bundle's Gas supplies, Transmitters and Pressure gaps
    /// are written only on the first commit for a source identity. Later
    /// refreshes leave them user-managed (cylinder edits, deletions, primary
    /// promotion) so re-import never overwrites them or resurrects a deleted
    /// Gas supply (SPEC §2.1, §2.2). Source-derived dive fields and sample
    /// chunks still refresh; logbook fields, Overrides and createdAt stay.
    func upsertImportedBundle(_ bundle: SourceRecordBundle) async throws -> SourceRecordUpsertOutcome

    // MARK: Dive computers

    func saveDiveComputer(_ computer: DiveComputer) async throws
    func diveComputer(serial: DiveComputerSerial) async throws -> DiveComputer?
    func allDiveComputers() async throws -> [DiveComputer]
    func deleteDiveComputer(serial: DiveComputerSerial) async throws
    /// Sets or clears a computer's user-chosen name without touching its
    /// connect metadata; naming an unknown serial creates an unnamed-metadata
    /// record, and clearing the name keeps the record (ADR-0016).
    func setDiveComputerName(_ name: String?, for serial: DiveComputerSerial) async throws
    /// Creates or refreshes a computer's connect metadata (model, firmware,
    /// last-seen) while preserving any user-chosen name.
    func upsertDiveComputerMetadata(
        serial: DiveComputerSerial,
        model: String?,
        firmware: String?,
        lastSeen: Date
    ) async throws

    // MARK: Gas data

    func saveGasSupply(_ supply: GasSupply) async throws
    func gasSupply(id: UUID) async throws -> GasSupply?
    func gasSupplies(diveID: UUID) async throws -> [GasSupply]
    func allGasSupplies() async throws -> [GasSupply]
    /// Deletes a Gas supply and its Pressure gaps. Its Transmitter row is kept
    /// because transmitters are shared by serial across dives; source records,
    /// samples and Overrides remain untouched (ADR-0003, ADR-0005).
    ///
    /// Primary-supply invariant: deleting a `.primary` Gas supply when other
    /// supplies remain on the same dive and none is already `.primary`
    /// promotes the earliest remaining supply (`createdAt`, then `id`) to
    /// `.primary`. Deleting the only supply leaves the dive without supplies.
    func deleteGasSupply(id: UUID) async throws

    func saveTransmitter(_ transmitter: Transmitter) async throws
    func transmitter(id: UUID) async throws -> Transmitter?
    func allTransmitters() async throws -> [Transmitter]
    func deleteTransmitter(id: UUID) async throws

    func savePressureGap(_ gap: PressureGap) async throws
    func pressureGap(id: UUID) async throws -> PressureGap?
    func pressureGaps(gasSupplyID: UUID) async throws -> [PressureGap]
    func allPressureGaps() async throws -> [PressureGap]
    func deletePressureGap(id: UUID) async throws

    // MARK: Derived dive operations (split/merge)

    /// Durable split/merge recipes so samples and Undo resolve after relaunch
    /// and on other devices (SPEC §2.1; ADR-0005).
    func saveDiveDerivation(_ record: DiveDerivationRecord) async throws
    func diveDerivation(id: UUID) async throws -> DiveDerivationRecord?
    func allDiveDerivations() async throws -> [DiveDerivationRecord]
    func deleteDiveDerivation(id: UUID) async throws

    // MARK: Equipment and checks

    func saveEquipmentConfiguration(_ configuration: EquipmentConfiguration) async throws
    func equipmentConfiguration(id: UUID) async throws -> EquipmentConfiguration?
    func allEquipmentConfigurations() async throws -> [EquipmentConfiguration]
    func deleteEquipmentConfiguration(id: UUID) async throws

    func saveWeightCheck(_ check: WeightCheck) async throws
    func weightCheck(id: UUID) async throws -> WeightCheck?
    func weightCheck(forDiveID diveID: UUID) async throws -> WeightCheck?
    func allWeightChecks() async throws -> [WeightCheck]
    func deleteWeightCheck(id: UUID) async throws

    // MARK: Metadata

    func saveDiveSite(_ site: DiveSite) async throws
    func diveSite(id: UUID) async throws -> DiveSite?
    func allDiveSites() async throws -> [DiveSite]
    func deleteDiveSite(id: UUID) async throws

    func savePerson(_ person: Person) async throws
    func person(id: UUID) async throws -> Person?
    func allPeople() async throws -> [Person]
    func deletePerson(id: UUID) async throws

    func saveOperator(_ operatorRecord: Operator) async throws
    func `operator`(id: UUID) async throws -> Operator?
    func allOperators() async throws -> [Operator]
    func deleteOperator(id: UUID) async throws

    func saveTrip(_ trip: Trip) async throws
    func trip(id: UUID) async throws -> Trip?
    func allTrips() async throws -> [Trip]
    func deleteTrip(id: UUID) async throws

    func saveLabel(_ label: Label) async throws
    func label(id: UUID) async throws -> Label?
    func allLabels() async throws -> [Label]
    func deleteLabel(id: UUID) async throws

    // MARK: Overrides

    func saveOverride(_ override: Override) async throws
    func override(id: UUID) async throws -> Override?
    func overrides(targetID: UUID) async throws -> [Override]
    func allOverrides() async throws -> [Override]
    func deleteOverride(id: UUID) async throws

    // MARK: Aliases and tombstones

    func saveAlias(_ alias: IdentityAlias) async throws
    func alias(sourceIdentity: UUID) async throws -> IdentityAlias?
    func allAliases() async throws -> [IdentityAlias]
    func deleteAlias(sourceIdentity: UUID) async throws

    func saveTombstone(_ tombstone: DiveTombstone) async throws
    func tombstone(absorbedDiveID: UUID) async throws -> DiveTombstone?
    func allTombstones() async throws -> [DiveTombstone]
    func deleteTombstone(absorbedDiveID: UUID) async throws

    // MARK: Settings

    func saveSettings(_ settings: AppSettings) async throws
    func settings() async throws -> AppSettings?
}

public extension GoodDiveStore {
    /// All visible dives (default query; tombstones hidden).
    func dives() async throws -> [Dive] {
        try await dives(matching: DiveQuery())
    }

    /// All dives including tombstoned absorbed rows (archive/undo).
    func allDives() async throws -> [Dive] {
        try await dives(matching: DiveQuery(includeTombstoned: true))
    }

    /// Clears a computer's user-chosen name (forget); the registry record
    /// stays while dives reference its serial (ADR-0016).
    func clearDiveComputerName(for serial: DiveComputerSerial) async throws {
        try await setDiveComputerName(nil, for: serial)
    }

    /// Resolves a source/dive identity through aliases and tombstones.
    /// Returns nil when the identity is unknown to the store.
    func resolveIdentity(_ identity: UUID) async throws -> ResolvedDiveIdentity? {
        if let alias = try await alias(sourceIdentity: identity) {
            return ResolvedDiveIdentity(
                identity: identity,
                diveIDs: alias.resolvedDiveIDs,
                isTombstoned: false,
                aliasKind: alias.kind
            )
        }
        if let tombstone = try await tombstone(absorbedDiveID: identity) {
            return ResolvedDiveIdentity(
                identity: identity,
                diveIDs: [tombstone.mergedIntoDiveID],
                isTombstoned: true,
                aliasKind: .mergedIntoPrimary
            )
        }
        if try await dive(id: identity) != nil {
            return ResolvedDiveIdentity(
                identity: identity,
                diveIDs: [identity],
                isTombstoned: false,
                aliasKind: nil
            )
        }
        return nil
    }
}
