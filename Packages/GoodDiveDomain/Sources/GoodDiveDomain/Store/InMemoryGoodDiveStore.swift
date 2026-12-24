import Foundation

/// In-memory reference implementation of `GoodDiveStore`.
///
/// It is the deterministic reference for the reusable contract suite and runs
/// on Linux (SPEC §7.3); the SwiftData + CloudKit implementation (#33) must
/// satisfy the same contract. It is also suitable for fast in-memory import
/// and domain tests.
public actor InMemoryGoodDiveStore: GoodDiveStore, ReconcileRunning {
    private var diveStorage: [UUID: Dive] = [:]
    private var sourceRecordStorage: [UUID: SourceRecord] = [:]
    private var chunkStorage: [UUID: SampleChunk] = [:]
    private var gasSupplyStorage: [UUID: GasSupply] = [:]
    private var transmitterStorage: [UUID: Transmitter] = [:]
    private var pressureGapStorage: [UUID: PressureGap] = [:]
    private var gasPlanStorage: [UUID: GasPlan] = [:]
    private var equipmentConfigurationStorage: [UUID: EquipmentConfiguration] = [:]
    private var weightCheckStorage: [UUID: WeightCheck] = [:]
    private var diveSiteStorage: [UUID: DiveSite] = [:]
    private var teammateStorage: [UUID: Teammate] = [:]
    private var labelStorage: [UUID: Label] = [:]
    private var overrideStorage: [UUID: Override] = [:]
    private var aliasStorage: [UUID: IdentityAlias] = [:]
    private var tombstoneStorage: [UUID: DiveTombstone] = [:]
    private var settingsStorage: AppSettings?

    public init() {}

    // MARK: - Dives

    public func saveDive(_ dive: Dive) async throws {
        diveStorage[dive.id] = dive
    }

    public func dive(id: UUID) async throws -> Dive? {
        diveStorage[id]
    }

    public func dives(matching query: DiveQuery) async throws -> [Dive] {
        let tombstonedIDs = Set(tombstoneStorage.values.map(\.absorbedDiveID))
        let labelFilter = Set(query.labelIDs)

        let filtered = diveStorage.values.filter { dive in
            if !query.includeTombstoned, tombstonedIDs.contains(dive.id) {
                return false
            }
            if !labelFilter.isEmpty, labelFilter.isDisjoint(with: dive.labelIDs) {
                return false
            }
            if let siteID = query.diveSiteID, dive.diveSiteID != siteID {
                return false
            }
            if let teammateID = query.teammateID, !dive.teammateIDs.contains(teammateID) {
                return false
            }
            if let startDate = query.startDate {
                guard let startTime = dive.startTime, startTime >= startDate else {
                    return false
                }
            }
            if let endDate = query.endDate {
                guard let startTime = dive.startTime, startTime <= endDate else {
                    return false
                }
            }
            return true
        }

        return filtered.sorted { lhs, rhs in
            switch (lhs.startTime, rhs.startTime) {
            case let (left?, right?):
                if left != right {
                    return left > right
                }
            case (nil, _?):
                return false
            case (_?, nil):
                return true
            case (nil, nil):
                break
            }
            return lhs.id.uuidString < rhs.id.uuidString
        }
    }

    public func deleteDive(id: UUID) async throws {
        diveStorage.removeValue(forKey: id)
    }

    // MARK: - Source records and chunks

    public func saveSourceRecord(_ record: SourceRecord) async throws {
        sourceRecordStorage[record.id] = record
    }

    public func sourceRecord(id: UUID) async throws -> SourceRecord? {
        sourceRecordStorage[id]
    }

    public func allSourceRecords() async throws -> [SourceRecord] {
        sourceRecordStorage.values.sorted { $0.id.uuidString < $1.id.uuidString }
    }

    public func deleteSourceRecord(id: UUID) async throws {
        sourceRecordStorage.removeValue(forKey: id)
        chunkStorage = chunkStorage.filter { $0.value.sourceRecordID != id }
    }

    public func saveSampleChunk(_ chunk: SampleChunk) async throws {
        chunkStorage[chunk.id] = chunk
    }

    public func sampleChunks(sourceRecordID: UUID) async throws -> [SampleChunk] {
        chunkStorage.values
            .filter { $0.sourceRecordID == sourceRecordID }
            .sorted { lhs, rhs in
                if lhs.chunkIndex != rhs.chunkIndex {
                    return lhs.chunkIndex < rhs.chunkIndex
                }
                return lhs.id.uuidString < rhs.id.uuidString
            }
    }

    public func deleteSampleChunk(id: UUID) async throws {
        chunkStorage.removeValue(forKey: id)
    }

    public func deleteSampleChunks(sourceRecordID: UUID) async throws {
        chunkStorage = chunkStorage.filter { $0.value.sourceRecordID != sourceRecordID }
    }

    public func upsertImportedBundle(_ bundle: SourceRecordBundle) async throws -> SourceRecordUpsertOutcome {
        let record = bundle.sourceRecord
        let recordID = record.id

        // Validate before mutating so a failed bundle commits nothing.
        var seenChunkIndices = Set<Int>()
        for chunk in bundle.sampleChunks {
            guard chunk.sourceRecordID == recordID else {
                throw GoodDiveStoreError.invalidBundle(
                    reason: "Sample chunk belongs to a different source record"
                )
            }
            guard seenChunkIndices.insert(chunk.chunkIndex).inserted else {
                throw GoodDiveStoreError.invalidBundle(
                    reason: "Duplicate sample chunk index \(chunk.chunkIndex)"
                )
            }
        }
        for gap in bundle.pressureGaps {
            if let gapSourceID = gap.sourceRecordID, gapSourceID != recordID {
                throw GoodDiveStoreError.invalidBundle(
                    reason: "Pressure gap belongs to a different source record"
                )
            }
        }

        // Resolve absorbed/split identities before creating an original dive.
        if let alias = aliasStorage[recordID] {
            sourceRecordStorage[recordID] = record
            chunkStorage = chunkStorage.filter { $0.value.sourceRecordID != recordID }
            for chunk in bundle.sampleChunks {
                chunkStorage[chunk.id] = chunk
            }
            return .resolvedToAlias(alias.resolvedDiveIDs)
        }

        let existingDive = diveStorage[bundle.dive.id]
        let isRefresh = existingDive != nil || sourceRecordStorage[recordID] != nil

        guard isRefresh || bundle.dive.sourceRecordIDs.contains(recordID) else {
            throw GoodDiveStoreError.invalidBundle(
                reason: "Imported dive must reference its source record"
            )
        }

        // Commit atomically: all validation has completed.
        sourceRecordStorage[recordID] = record
        chunkStorage = chunkStorage.filter { $0.value.sourceRecordID != recordID }
        for chunk in bundle.sampleChunks {
            chunkStorage[chunk.id] = chunk
        }

        if var existing = existingDive {
            // Re-import refreshes source-derived fields only; logbook fields,
            // Overrides and createdAt are preserved (ADR-0003).
            let combined = existing.sourceRecordIDs + bundle.dive.sourceRecordIDs + [recordID]
            existing.sourceRecordIDs = Array(Set(combined)).sorted { $0.uuidString < $1.uuidString }
            if let incomingStart = bundle.dive.startTime {
                existing.startTime = incomingStart
            }
            if existing.waterType == nil {
                existing.waterType = bundle.dive.waterType
            }
            diveStorage[existing.id] = existing
        } else {
            var newDive = bundle.dive
            let combined = newDive.sourceRecordIDs + [recordID]
            newDive.sourceRecordIDs = Array(Set(combined)).sorted { $0.uuidString < $1.uuidString }
            diveStorage[newDive.id] = newDive
        }

        for supply in bundle.gasSupplies {
            gasSupplyStorage[supply.id] = supply
        }
        for transmitter in bundle.transmitters {
            transmitterStorage[transmitter.id] = transmitter
        }
        for gap in bundle.pressureGaps {
            pressureGapStorage[gap.id] = gap
        }

        return isRefresh ? .refreshed : .inserted
    }

    /// Launch/remote-change reconcile entry point (SPEC §3; ADR-0008).
    public func runReconcile(now: Date = Date()) async throws {
        let allDives = try await dives()
        let result = DiveReconciler.reconcile(dives: allDives, now: now)
        for winner in result.dives {
            if let existing = try await dive(id: winner.id), existing == winner {
                continue
            }
            try await saveDive(winner)
        }
        for alias in result.aliases {
            try await saveAlias(alias)
        }
        for tombstone in result.tombstones {
            try await saveTombstone(tombstone)
        }
        for removedID in result.removedDiveIDs {
            try await deleteDive(id: removedID)
        }
    }

    // MARK: - Gas data

    public func saveGasSupply(_ supply: GasSupply) async throws {
        gasSupplyStorage[supply.id] = supply
    }

    public func gasSupply(id: UUID) async throws -> GasSupply? {
        gasSupplyStorage[id]
    }

    public func gasSupplies(diveID: UUID) async throws -> [GasSupply] {
        gasSupplyStorage.values
            .filter { $0.diveID == diveID }
            .sorted { lhs, rhs in
                if lhs.createdAt != rhs.createdAt {
                    return lhs.createdAt < rhs.createdAt
                }
                return lhs.id.uuidString < rhs.id.uuidString
            }
    }

    public func allGasSupplies() async throws -> [GasSupply] {
        gasSupplyStorage.values.sorted { $0.id.uuidString < $1.id.uuidString }
    }

    public func deleteGasSupply(id: UUID) async throws {
        gasSupplyStorage.removeValue(forKey: id)
    }

    public func saveTransmitter(_ transmitter: Transmitter) async throws {
        transmitterStorage[transmitter.id] = transmitter
    }

    public func transmitter(id: UUID) async throws -> Transmitter? {
        transmitterStorage[id]
    }

    public func allTransmitters() async throws -> [Transmitter] {
        transmitterStorage.values.sorted { $0.id.uuidString < $1.id.uuidString }
    }

    public func deleteTransmitter(id: UUID) async throws {
        transmitterStorage.removeValue(forKey: id)
    }

    public func savePressureGap(_ gap: PressureGap) async throws {
        pressureGapStorage[gap.id] = gap
    }

    public func pressureGap(id: UUID) async throws -> PressureGap? {
        pressureGapStorage[id]
    }

    public func pressureGaps(gasSupplyID: UUID) async throws -> [PressureGap] {
        pressureGapStorage.values
            .filter { $0.gasSupplyID == gasSupplyID }
            .sorted { lhs, rhs in
                if lhs.startSampleIndex != rhs.startSampleIndex {
                    return lhs.startSampleIndex < rhs.startSampleIndex
                }
                return lhs.id.uuidString < rhs.id.uuidString
            }
    }

    public func allPressureGaps() async throws -> [PressureGap] {
        pressureGapStorage.values.sorted { $0.id.uuidString < $1.id.uuidString }
    }

    public func deletePressureGap(id: UUID) async throws {
        pressureGapStorage.removeValue(forKey: id)
    }

    public func saveGasPlan(_ plan: GasPlan) async throws {
        gasPlanStorage[plan.id] = plan
    }

    public func gasPlan(id: UUID) async throws -> GasPlan? {
        gasPlanStorage[id]
    }

    public func allGasPlans() async throws -> [GasPlan] {
        gasPlanStorage.values.sorted { $0.id.uuidString < $1.id.uuidString }
    }

    public func deleteGasPlan(id: UUID) async throws {
        gasPlanStorage.removeValue(forKey: id)
    }

    // MARK: - Equipment and checks

    public func saveEquipmentConfiguration(_ configuration: EquipmentConfiguration) async throws {
        equipmentConfigurationStorage[configuration.id] = configuration
    }

    public func equipmentConfiguration(id: UUID) async throws -> EquipmentConfiguration? {
        equipmentConfigurationStorage[id]
    }

    public func allEquipmentConfigurations() async throws -> [EquipmentConfiguration] {
        equipmentConfigurationStorage.values.sorted { $0.id.uuidString < $1.id.uuidString }
    }

    public func deleteEquipmentConfiguration(id: UUID) async throws {
        equipmentConfigurationStorage.removeValue(forKey: id)
    }

    public func saveWeightCheck(_ check: WeightCheck) async throws {
        weightCheckStorage[check.id] = check
    }

    public func weightCheck(id: UUID) async throws -> WeightCheck? {
        weightCheckStorage[id]
    }

    public func weightCheck(forDiveID diveID: UUID) async throws -> WeightCheck? {
        weightCheckStorage.values
            .filter { $0.linkedDiveID == diveID }
            .sorted { lhs, rhs in
                if lhs.dateTime != rhs.dateTime {
                    return lhs.dateTime > rhs.dateTime
                }
                return lhs.id.uuidString < rhs.id.uuidString
            }
            .first
    }

    public func allWeightChecks() async throws -> [WeightCheck] {
        weightCheckStorage.values.sorted { $0.id.uuidString < $1.id.uuidString }
    }

    public func deleteWeightCheck(id: UUID) async throws {
        weightCheckStorage.removeValue(forKey: id)
    }

    // MARK: - Metadata

    public func saveDiveSite(_ site: DiveSite) async throws {
        diveSiteStorage[site.id] = site
    }

    public func diveSite(id: UUID) async throws -> DiveSite? {
        diveSiteStorage[id]
    }

    public func allDiveSites() async throws -> [DiveSite] {
        diveSiteStorage.values.sorted { $0.id.uuidString < $1.id.uuidString }
    }

    public func deleteDiveSite(id: UUID) async throws {
        diveSiteStorage.removeValue(forKey: id)
    }

    public func saveTeammate(_ teammate: Teammate) async throws {
        teammateStorage[teammate.id] = teammate
    }

    public func teammate(id: UUID) async throws -> Teammate? {
        teammateStorage[id]
    }

    public func allTeammates() async throws -> [Teammate] {
        teammateStorage.values.sorted { $0.id.uuidString < $1.id.uuidString }
    }

    public func deleteTeammate(id: UUID) async throws {
        teammateStorage.removeValue(forKey: id)
    }

    public func saveLabel(_ label: Label) async throws {
        labelStorage[label.id] = label
    }

    public func label(id: UUID) async throws -> Label? {
        labelStorage[id]
    }

    public func allLabels() async throws -> [Label] {
        labelStorage.values.sorted { $0.id.uuidString < $1.id.uuidString }
    }

    public func deleteLabel(id: UUID) async throws {
        labelStorage.removeValue(forKey: id)
    }

    // MARK: - Overrides

    public func saveOverride(_ override: Override) async throws {
        overrideStorage[override.id] = override
    }

    public func override(id: UUID) async throws -> Override? {
        overrideStorage[id]
    }

    public func overrides(targetID: UUID) async throws -> [Override] {
        overrideStorage.values
            .filter { $0.targetID == targetID }
            .sorted { lhs, rhs in
                if lhs.recordedAt != rhs.recordedAt {
                    return lhs.recordedAt < rhs.recordedAt
                }
                return lhs.id.uuidString < rhs.id.uuidString
            }
    }

    public func allOverrides() async throws -> [Override] {
        overrideStorage.values.sorted { $0.id.uuidString < $1.id.uuidString }
    }

    public func deleteOverride(id: UUID) async throws {
        overrideStorage.removeValue(forKey: id)
    }

    // MARK: - Aliases and tombstones

    public func saveAlias(_ alias: IdentityAlias) async throws {
        aliasStorage[alias.sourceIdentity] = alias
    }

    public func alias(sourceIdentity: UUID) async throws -> IdentityAlias? {
        aliasStorage[sourceIdentity]
    }

    public func allAliases() async throws -> [IdentityAlias] {
        aliasStorage.values.sorted { $0.sourceIdentity.uuidString < $1.sourceIdentity.uuidString }
    }

    public func deleteAlias(sourceIdentity: UUID) async throws {
        aliasStorage.removeValue(forKey: sourceIdentity)
    }

    public func saveTombstone(_ tombstone: DiveTombstone) async throws {
        tombstoneStorage[tombstone.absorbedDiveID] = tombstone
    }

    public func tombstone(absorbedDiveID: UUID) async throws -> DiveTombstone? {
        tombstoneStorage[absorbedDiveID]
    }

    public func allTombstones() async throws -> [DiveTombstone] {
        tombstoneStorage.values.sorted { $0.absorbedDiveID.uuidString < $1.absorbedDiveID.uuidString }
    }

    public func deleteTombstone(absorbedDiveID: UUID) async throws {
        tombstoneStorage.removeValue(forKey: absorbedDiveID)
    }

    // MARK: - Settings

    public func saveSettings(_ settings: AppSettings) async throws {
        settingsStorage = settings
    }

    public func settings() async throws -> AppSettings? {
        settingsStorage
    }
}
