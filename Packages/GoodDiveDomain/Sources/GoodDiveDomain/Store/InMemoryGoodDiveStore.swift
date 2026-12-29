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
    private var diveComputerStorage: [DiveComputerSerial: DiveComputer] = [:]
    private var chunkStorage: [UUID: SampleChunk] = [:]
    private var gasSupplyStorage: [UUID: GasSupply] = [:]
    private var transmitterStorage: [UUID: Transmitter] = [:]
    private var pressureGapStorage: [UUID: PressureGap] = [:]
    private var derivationStorage: [UUID: DiveDerivationRecord] = [:]
    private var equipmentConfigurationStorage: [UUID: EquipmentConfiguration] = [:]
    private var weightCheckStorage: [UUID: WeightCheck] = [:]
    private var diveSiteStorage: [UUID: DiveSite] = [:]
    private var personStorage: [UUID: Person] = [:]
    private var operatorStorage: [UUID: Operator] = [:]
    private var tripStorage: [UUID: Trip] = [:]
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
        let recordSerials: [UUID: DiveComputerSerial] = sourceRecordStorage.mapValues(
            \.computerSerial
        )
        let tripOperatorIDs: [UUID: UUID] = tripStorage.reduce(into: [:]) { result, entry in
            if let operatorID = entry.value.operatorID {
                result[entry.key] = operatorID
            }
        }
        return diveStorage.values
            .filter {
                query.matches(
                    $0,
                    isTombstoned: tombstonedIDs.contains($0.id),
                    computerSerials: $0.computerSerials(sourceRecordSerials: recordSerials),
                    tripOperatorIDs: tripOperatorIDs
                )
            }
            .sorted(by: Dive.ordering)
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
        let previousRecord = sourceRecordStorage[recordID]
        let existingRecord = previousRecord != nil
        let isRefresh = existingDive != nil || existingRecord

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
            // A corrected Dive start is kept (ADR-0015).
            existing.startDateTime = DiveStartCorrection.afterReimport(
                current: existing.startDateTime,
                previousImported: previousRecord?.startDateTime,
                incoming: bundle.dive.startDateTime
            )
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

        // Seed Gas supplies, Transmitters and Pressure gaps only on the first
        // commit for a source identity (see GoodDiveStore seed policy).
        if !existingRecord {
            for supply in bundle.gasSupplies {
                gasSupplyStorage[supply.id] = supply
            }
            for transmitter in bundle.transmitters {
                transmitterStorage[transmitter.id] = transmitter
            }
            for gap in bundle.pressureGaps {
                pressureGapStorage[gap.id] = gap
            }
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

    // MARK: - Dive computers

    public func saveDiveComputer(_ computer: DiveComputer) async throws {
        diveComputerStorage[computer.serial] = computer
    }

    public func diveComputer(serial: DiveComputerSerial) async throws -> DiveComputer? {
        diveComputerStorage[serial]
    }

    public func allDiveComputers() async throws -> [DiveComputer] {
        diveComputerStorage.values.sorted { $0.id.uuidString < $1.id.uuidString }
    }

    public func deleteDiveComputer(serial: DiveComputerSerial) async throws {
        diveComputerStorage.removeValue(forKey: serial)
    }

    public func setDiveComputerName(_ name: String?, for serial: DiveComputerSerial) async throws {
        var computer = diveComputerStorage[serial] ?? DiveComputer(serial: serial)
        computer.name = DiveComputer.normalizedName(name)
        diveComputerStorage[serial] = computer
    }

    public func upsertDiveComputerMetadata(
        serial: DiveComputerSerial,
        model: String?,
        firmware: String?,
        lastSeen: Date
    ) async throws {
        var computer = diveComputerStorage[serial] ?? DiveComputer(serial: serial)
        computer.model = model
        computer.firmware = firmware
        computer.lastSeen = lastSeen
        diveComputerStorage[serial] = computer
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
        let deleted = gasSupplyStorage.removeValue(forKey: id)
        pressureGapStorage = pressureGapStorage.filter { $0.value.gasSupplyID != id }
        guard let deleted, deleted.role == .primary else { return }
        let remaining = gasSupplyStorage.values
            .filter { $0.diveID == deleted.diveID }
            .sorted { lhs, rhs in
                if lhs.createdAt != rhs.createdAt {
                    return lhs.createdAt < rhs.createdAt
                }
                return lhs.id.uuidString < rhs.id.uuidString
            }
        guard !remaining.contains(where: { $0.role == .primary }),
            var promoted = remaining.first
        else { return }
        promoted.role = .primary
        gasSupplyStorage[promoted.id] = promoted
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

    public func saveDiveDerivation(_ record: DiveDerivationRecord) async throws {
        derivationStorage[record.id] = record
    }

    public func diveDerivation(id: UUID) async throws -> DiveDerivationRecord? {
        derivationStorage[id]
    }

    public func allDiveDerivations() async throws -> [DiveDerivationRecord] {
        derivationStorage.values.sorted { lhs, rhs in
            if lhs.createdAt != rhs.createdAt {
                return lhs.createdAt < rhs.createdAt
            }
            return lhs.id.uuidString < rhs.id.uuidString
        }
    }

    public func deleteDiveDerivation(id: UUID) async throws {
        derivationStorage.removeValue(forKey: id)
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

    public func savePerson(_ person: Person) async throws {
        personStorage[person.id] = person
    }

    public func person(id: UUID) async throws -> Person? {
        personStorage[id]
    }

    public func allPeople() async throws -> [Person] {
        personStorage.values.sorted { $0.id.uuidString < $1.id.uuidString }
    }

    public func deletePerson(id: UUID) async throws {
        personStorage.removeValue(forKey: id)
    }

    public func saveOperator(_ operatorRecord: Operator) async throws {
        operatorStorage[operatorRecord.id] = operatorRecord
    }

    public func `operator`(id: UUID) async throws -> Operator? {
        operatorStorage[id]
    }

    public func allOperators() async throws -> [Operator] {
        operatorStorage.values.sorted { $0.id.uuidString < $1.id.uuidString }
    }

    public func deleteOperator(id: UUID) async throws {
        operatorStorage.removeValue(forKey: id)
    }

    public func saveTrip(_ trip: Trip) async throws {
        tripStorage[trip.id] = trip
    }

    public func trip(id: UUID) async throws -> Trip? {
        tripStorage[id]
    }

    public func allTrips() async throws -> [Trip] {
        tripStorage.values.sorted { $0.id.uuidString < $1.id.uuidString }
    }

    public func deleteTrip(id: UUID) async throws {
        tripStorage.removeValue(forKey: id)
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
