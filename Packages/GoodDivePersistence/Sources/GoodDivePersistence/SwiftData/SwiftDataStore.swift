#if canImport(SwiftData)
    import Foundation
    import SwiftData
    import GoodDiveDomain

    /// SwiftData implementation of `GoodDiveStore` with CloudKit-compatible
    /// models (SPEC §3; ADR-0008).
    ///
    /// Each method creates a short-lived `ModelContext` on the actor and saves it
    /// explicitly, so commits are atomic per call and safe from any concurrency
    /// domain. Tests use the in-memory or local configurations; app builds pass a
    /// CloudKit configuration (`SwiftDataGoodDiveStore.cloudKit`).
    public actor SwiftDataGoodDiveStore: GoodDiveStore, ReconcileRunning {
        private let container: ModelContainer

        public init(container: ModelContainer) {
            self.container = container
        }

        // MARK: - Factories

        /// Local in-memory store for tests, previews and fast domain tests.
        public static func inMemory() throws -> SwiftDataGoodDiveStore {
            let schema = Schema(versionedSchema: GoodDiveSchemaV2.self)
            let configuration = GoodDivePersistenceConfiguration.inMemory()
            let container = try ModelContainer(for: schema, configurations: [configuration])
            return SwiftDataGoodDiveStore(container: container)
        }

        /// Local on-disk store with CloudKit disabled.
        ///
        /// No migration plan: the current schema alone opens a fresh store and any
        /// store written by a build that only lacked additive models. A store from
        /// before the Teammate → Person rename must be caught *before* it gets here:
        /// opening it with this schema does not fail, it infers an empty person
        /// table and drops the teammate table. `GoodDiveStoreFactory` therefore
        /// compares the store's metadata first and routes those stores through
        /// `StoreRebaseline` (#112).
        public static func local(url: URL) throws -> SwiftDataGoodDiveStore {
            let schema = Schema(versionedSchema: GoodDiveSchemaV2.self)
            let configuration = GoodDivePersistenceConfiguration.local(url: url)
            let container = try ModelContainer(for: schema, configurations: [configuration])
            return SwiftDataGoodDiveStore(container: container)
        }

        /// Store backed by the app's private CloudKit database.
        public static func cloudKit(
            containerIdentifier: String,
            url: URL? = nil
        ) throws -> SwiftDataGoodDiveStore {
            let schema = Schema(versionedSchema: GoodDiveSchemaV2.self)
            let configuration = GoodDivePersistenceConfiguration.cloudKit(
                containerIdentifier: containerIdentifier,
                url: url
            )
            let container = try ModelContainer(for: schema, configurations: [configuration])
            return SwiftDataGoodDiveStore(container: container)
        }

        // MARK: - Context helpers

        private func makeContext() -> ModelContext {
            ModelContext(container)
        }

        private func fetchAll<T: PersistentModel>(_ type: T.Type, in context: ModelContext) throws -> [T] {
            try context.fetch(FetchDescriptor<T>())
        }

        /// Generic idempotent upsert used by every entity save method.
        @discardableResult
        private func upsert<T: PersistentModel>(
            _ type: T.Type,
            in context: ModelContext,
            matching predicate: (T) -> Bool,
            update: (T) -> Void,
            make: () -> T
        ) throws -> T {
            let existing = try fetchAll(type, in: context).filter(predicate)
            if let first = existing.first {
                for model in existing {
                    update(model)
                }
                return first
            }
            let model = make()
            update(model)
            context.insert(model)
            return model
        }

        /// Generic delete-every-matching helper; deleting nothing is a no-op.
        private func deleteAll<T: PersistentModel>(
            _ type: T.Type,
            in context: ModelContext,
            matching predicate: (T) -> Bool
        ) throws {
            let models = try fetchAll(type, in: context).filter(predicate)
            guard !models.isEmpty else { return }
            for model in models {
                context.delete(model)
            }
        }

        // MARK: - Dives

        public func saveDive(_ dive: Dive) async throws {
            let context = makeContext()
            try upsert(
                DiveRecord.self,
                in: context,
                matching: { $0.id == dive.id },
                update: { $0.apply(dive) },
                make: { DiveRecord() }
            )
            try context.save()
        }

        public func dive(id: UUID) async throws -> Dive? {
            let context = makeContext()
            let models = try fetchAll(DiveRecord.self, in: context).filter { $0.id == id }
            return models.map { $0.toDomain() }.sorted(by: DiveReconciler.winnerOrder).first
        }

        public func dives(matching query: DiveQuery) async throws -> [Dive] {
            let context = makeContext()
            let tombstonedIDs = Set(try fetchAll(DiveTombstoneEntity.self, in: context).map(\.absorbedDiveID))
            var recordSerials: [UUID: DiveComputerSerial] = [:]
            for record in try fetchAll(SourceRecordEntity.self, in: context) {
                recordSerials[record.id] = DiveComputerSerial(record.computerSerialRaw)
            }
            var tripOperatorIDs: [UUID: UUID] = [:]
            for trip in try fetchAll(TripEntity.self, in: context) {
                if let operatorID = trip.operatorID {
                    tripOperatorIDs[trip.id] = operatorID
                }
            }
            return try fetchAll(DiveRecord.self, in: context)
                .map { $0.toDomain() }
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
            let context = makeContext()
            try deleteAll(DiveRecord.self, in: context) { $0.id == id }
            try context.save()
        }

        // MARK: - Source records and sample chunks

        @discardableResult
        private func upsertSourceRecord(_ record: SourceRecord, in context: ModelContext) throws -> SourceRecordEntity {
            try upsert(
                SourceRecordEntity.self,
                in: context,
                matching: { $0.id == record.id },
                update: { $0.apply(record) },
                make: { SourceRecordEntity() }
            )
        }

        private func replaceChunks(
            _ chunks: [SampleChunk],
            sourceRecord: SourceRecordEntity,
            in context: ModelContext
        ) throws {
            let existing = try fetchAll(SampleChunkEntity.self, in: context)
                .filter { $0.sourceRecordID == sourceRecord.id }
            sourceRecord.chunks = []
            for model in existing {
                context.delete(model)
            }
            for chunk in chunks {
                let model = SampleChunkEntity()
                model.apply(chunk)
                model.sourceRecord = sourceRecord
                context.insert(model)
            }
        }

        public func saveSourceRecord(_ record: SourceRecord) async throws {
            let context = makeContext()
            try upsertSourceRecord(record, in: context)
            try context.save()
        }

        public func sourceRecord(id: UUID) async throws -> SourceRecord? {
            let context = makeContext()
            let models = try fetchAll(SourceRecordEntity.self, in: context).filter { $0.id == id }
            return models.sorted { $0.createdAt < $1.createdAt }.first?.toDomain()
        }

        public func allSourceRecords() async throws -> [SourceRecord] {
            let context = makeContext()
            return try fetchAll(SourceRecordEntity.self, in: context)
                .map { $0.toDomain() }
                .sorted { $0.id.uuidString < $1.id.uuidString }
        }

        public func deleteSourceRecord(id: UUID) async throws {
            let context = makeContext()
            let chunks = try fetchAll(SampleChunkEntity.self, in: context)
                .filter { $0.sourceRecordID == id }
            for chunk in chunks {
                context.delete(chunk)
            }
            let records = try fetchAll(SourceRecordEntity.self, in: context).filter { $0.id == id }
            for record in records {
                context.delete(record)
            }
            try context.save()
        }

        public func saveSampleChunk(_ chunk: SampleChunk) async throws {
            let context = makeContext()
            let source = try fetchAll(SourceRecordEntity.self, in: context)
                .first { $0.id == chunk.sourceRecordID }
            let existing = try fetchAll(SampleChunkEntity.self, in: context).filter { $0.id == chunk.id }
            if existing.isEmpty {
                let model = SampleChunkEntity()
                model.apply(chunk)
                model.sourceRecord = source
                context.insert(model)
            } else {
                for model in existing {
                    model.apply(chunk)
                    model.sourceRecord = source
                }
            }
            try context.save()
        }

        public func sampleChunks(sourceRecordID: UUID) async throws -> [SampleChunk] {
            let context = makeContext()
            return try fetchAll(SampleChunkEntity.self, in: context)
                .filter { $0.sourceRecordID == sourceRecordID }
                .map { $0.toDomain() }
                .sorted { lhs, rhs in
                    if lhs.chunkIndex != rhs.chunkIndex {
                        return lhs.chunkIndex < rhs.chunkIndex
                    }
                    return lhs.id.uuidString < rhs.id.uuidString
                }
        }

        public func deleteSampleChunk(id: UUID) async throws {
            let context = makeContext()
            let models = try fetchAll(SampleChunkEntity.self, in: context).filter { $0.id == id }
            guard !models.isEmpty else { return }
            for model in models {
                context.delete(model)
            }
            try context.save()
        }

        public func deleteSampleChunks(sourceRecordID: UUID) async throws {
            let context = makeContext()
            let models = try fetchAll(SampleChunkEntity.self, in: context)
                .filter { $0.sourceRecordID == sourceRecordID }
            guard !models.isEmpty else { return }
            for model in models {
                context.delete(model)
            }
            try context.save()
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

            let context = makeContext()
            let alias = try fetchAll(IdentityAliasEntity.self, in: context)
                .first { $0.sourceIdentity == recordID }
            if let alias {
                let sourceModel = try upsertSourceRecord(record, in: context)
                try replaceChunks(bundle.sampleChunks, sourceRecord: sourceModel, in: context)
                try context.save()
                return .resolvedToAlias(alias.toDomain().resolvedDiveIDs)
            }

            let existingDives = try fetchAll(DiveRecord.self, in: context).filter { $0.id == bundle.dive.id }
            let previousRecord = try fetchAll(SourceRecordEntity.self, in: context).first { $0.id == recordID }
            let previousImportedStart = previousRecord?.startTime.map(LocalDateTime.init(storedWallClock:))
            let existingRecord = previousRecord != nil
            let isRefresh = !existingDives.isEmpty || existingRecord
            guard isRefresh || bundle.dive.sourceRecordIDs.contains(recordID) else {
                throw GoodDiveStoreError.invalidBundle(
                    reason: "Imported dive must reference its source record"
                )
            }

            let sourceModel = try upsertSourceRecord(record, in: context)
            try replaceChunks(bundle.sampleChunks, sourceRecord: sourceModel, in: context)

            if let existing = existingDives.first {
                var updated = existing.toDomain()
                let combined = updated.sourceRecordIDs + bundle.dive.sourceRecordIDs + [recordID]
                updated.sourceRecordIDs = Array(Set(combined)).sorted { $0.uuidString < $1.uuidString }
                // A corrected Dive start is kept (ADR-0015).
                updated.startDateTime = DiveStartCorrection.afterReimport(
                    current: updated.startDateTime,
                    previousImported: previousImportedStart,
                    incoming: bundle.dive.startDateTime
                )
                if updated.waterType == nil {
                    updated.waterType = bundle.dive.waterType
                }
                for model in existingDives {
                    model.apply(updated)
                }
            } else {
                var newDive = bundle.dive
                let combined = newDive.sourceRecordIDs + [recordID]
                newDive.sourceRecordIDs = Array(Set(combined)).sorted { $0.uuidString < $1.uuidString }
                let model = DiveRecord()
                model.apply(newDive)
                context.insert(model)
            }

            // Seed Gas supplies, Transmitters and Pressure gaps only on the first
            // commit for a source identity (see GoodDiveStore seed policy).
            if !existingRecord {
                for supply in bundle.gasSupplies {
                    try upsertGasSupply(supply, in: context)
                }
                for transmitter in bundle.transmitters {
                    try upsertTransmitter(transmitter, in: context)
                }
                for gap in bundle.pressureGaps {
                    try upsertPressureGap(gap, in: context)
                }
            }

            try context.save()
            return isRefresh ? .refreshed : .inserted
        }

        // MARK: - Dive computers

        public func saveDiveComputer(_ computer: DiveComputer) async throws {
            let context = makeContext()
            try upsertDiveComputer(computer, in: context)
            try context.save()
        }

        @discardableResult
        private func upsertDiveComputer(
            _ computer: DiveComputer,
            in context: ModelContext
        ) throws -> DiveComputerEntity {
            try upsert(
                DiveComputerEntity.self,
                in: context,
                matching: { $0.serialRaw == computer.serial.rawValue },
                update: { $0.apply(computer) },
                make: { DiveComputerEntity() }
            )
        }

        public func diveComputer(serial: DiveComputerSerial) async throws -> DiveComputer? {
            let context = makeContext()
            return try fetchAll(DiveComputerEntity.self, in: context)
                .filter { $0.serialRaw == serial.rawValue }
                .map { $0.toDomain() }
                .sorted { $0.id.uuidString < $1.id.uuidString }
                .first
        }

        public func allDiveComputers() async throws -> [DiveComputer] {
            let context = makeContext()
            return try fetchAll(DiveComputerEntity.self, in: context)
                .map { $0.toDomain() }
                .sorted { $0.id.uuidString < $1.id.uuidString }
        }

        public func deleteDiveComputer(serial: DiveComputerSerial) async throws {
            let context = makeContext()
            try deleteAll(DiveComputerEntity.self, in: context) {
                $0.serialRaw == serial.rawValue
            }
            try context.save()
        }

        public func setDiveComputerName(
            _ name: String?,
            for serial: DiveComputerSerial
        ) async throws {
            let context = makeContext()
            let normalized = DiveComputer.normalizedName(name)
            try upsert(
                DiveComputerEntity.self,
                in: context,
                matching: { $0.serialRaw == serial.rawValue },
                update: { row in
                    row.initializeIdentityIfNeeded(serial: serial)
                    row.name = normalized
                    row.schemaVersion = goodDiveCurrentSchemaVersion
                },
                make: { DiveComputerEntity() }
            )
            try context.save()
        }

        public func upsertDiveComputerMetadata(
            serial: DiveComputerSerial,
            model: String?,
            firmware: String?,
            lastSeen: Date
        ) async throws {
            let context = makeContext()
            try upsert(
                DiveComputerEntity.self,
                in: context,
                matching: { $0.serialRaw == serial.rawValue },
                update: { row in
                    row.initializeIdentityIfNeeded(serial: serial)
                    row.model = model
                    row.firmware = firmware
                    row.lastSeen = lastSeen
                    row.schemaVersion = goodDiveCurrentSchemaVersion
                },
                make: { DiveComputerEntity() }
            )
            try context.save()
        }

        // MARK: - Gas data

        @discardableResult
        private func upsertGasSupply(_ supply: GasSupply, in context: ModelContext) throws -> GasSupplyEntity {
            try upsert(
                GasSupplyEntity.self,
                in: context,
                matching: { $0.id == supply.id },
                update: { $0.apply(supply) },
                make: { GasSupplyEntity() }
            )
        }

        @discardableResult
        private func upsertPressureGap(_ gap: PressureGap, in context: ModelContext) throws -> PressureGapEntity {
            let supply = try fetchAll(GasSupplyEntity.self, in: context).first { $0.id == gap.gasSupplyID }
            return try upsert(
                PressureGapEntity.self,
                in: context,
                matching: { $0.id == gap.id },
                update: {
                    $0.apply(gap)
                    $0.gasSupply = supply
                },
                make: { PressureGapEntity() }
            )
        }

        public func saveGasSupply(_ supply: GasSupply) async throws {
            let context = makeContext()
            try upsertGasSupply(supply, in: context)
            try context.save()
        }

        public func gasSupply(id: UUID) async throws -> GasSupply? {
            let context = makeContext()
            return try fetchAll(GasSupplyEntity.self, in: context)
                .first { $0.id == id }?
                .toDomain()
        }

        public func gasSupplies(diveID: UUID) async throws -> [GasSupply] {
            let context = makeContext()
            return try fetchAll(GasSupplyEntity.self, in: context)
                .filter { $0.diveID == diveID }
                .map { $0.toDomain() }
                .sorted { lhs, rhs in
                    if lhs.createdAt != rhs.createdAt {
                        return lhs.createdAt < rhs.createdAt
                    }
                    return lhs.id.uuidString < rhs.id.uuidString
                }
        }

        public func allGasSupplies() async throws -> [GasSupply] {
            let context = makeContext()
            return try fetchAll(GasSupplyEntity.self, in: context)
                .map { $0.toDomain() }
                .sorted { $0.id.uuidString < $1.id.uuidString }
        }

        public func deleteGasSupply(id: UUID) async throws {
            let context = makeContext()
            let allSupplies = try fetchAll(GasSupplyEntity.self, in: context)
            let deleted = allSupplies.first { $0.id == id }?.toDomain()
            // Remove Pressure gaps explicitly so both stores share the same
            // no-dangling-reference semantics even on a schema without cascade.
            try deleteAll(PressureGapEntity.self, in: context) { $0.gasSupplyID == id }
            try deleteAll(GasSupplyEntity.self, in: context) { $0.id == id }
            if let deleted, deleted.role == .primary {
                let remaining =
                    allSupplies
                    .filter { $0.id != id && $0.diveID == deleted.diveID }
                    .map { $0.toDomain() }
                    .sorted { lhs, rhs in
                        if lhs.createdAt != rhs.createdAt {
                            return lhs.createdAt < rhs.createdAt
                        }
                        return lhs.id.uuidString < rhs.id.uuidString
                    }
                if !remaining.contains(where: { $0.role == .primary }),
                    var promoted = remaining.first,
                    let model = allSupplies.first(where: { $0.id == promoted.id })
                {
                    promoted.role = .primary
                    model.roleRaw = promoted.role.rawValue
                }
            }
            try context.save()
        }

        @discardableResult
        private func upsertTransmitter(
            _ transmitter: Transmitter,
            in context: ModelContext
        ) throws -> TransmitterEntity {
            try upsert(
                TransmitterEntity.self,
                in: context,
                matching: { $0.id == transmitter.id },
                update: { $0.apply(transmitter) },
                make: { TransmitterEntity() }
            )
        }

        public func saveTransmitter(_ transmitter: Transmitter) async throws {
            let context = makeContext()
            try upsertTransmitter(transmitter, in: context)
            try context.save()
        }

        public func transmitter(id: UUID) async throws -> Transmitter? {
            let context = makeContext()
            return try fetchAll(TransmitterEntity.self, in: context)
                .first { $0.id == id }?
                .toDomain()
        }

        public func allTransmitters() async throws -> [Transmitter] {
            let context = makeContext()
            return try fetchAll(TransmitterEntity.self, in: context)
                .map { $0.toDomain() }
                .sorted { $0.id.uuidString < $1.id.uuidString }
        }

        public func deleteTransmitter(id: UUID) async throws {
            let context = makeContext()
            try deleteAll(TransmitterEntity.self, in: context) { $0.id == id }
            try context.save()
        }

        public func savePressureGap(_ gap: PressureGap) async throws {
            let context = makeContext()
            try upsertPressureGap(gap, in: context)
            try context.save()
        }

        public func pressureGap(id: UUID) async throws -> PressureGap? {
            let context = makeContext()
            return try fetchAll(PressureGapEntity.self, in: context)
                .first { $0.id == id }?
                .toDomain()
        }

        public func pressureGaps(gasSupplyID: UUID) async throws -> [PressureGap] {
            let context = makeContext()
            return try fetchAll(PressureGapEntity.self, in: context)
                .filter { $0.gasSupplyID == gasSupplyID }
                .map { $0.toDomain() }
                .sorted { lhs, rhs in
                    if lhs.startSampleIndex != rhs.startSampleIndex {
                        return lhs.startSampleIndex < rhs.startSampleIndex
                    }
                    return lhs.id.uuidString < rhs.id.uuidString
                }
        }

        public func allPressureGaps() async throws -> [PressureGap] {
            let context = makeContext()
            return try fetchAll(PressureGapEntity.self, in: context)
                .map { $0.toDomain() }
                .sorted { $0.id.uuidString < $1.id.uuidString }
        }

        public func deletePressureGap(id: UUID) async throws {
            let context = makeContext()
            try deleteAll(PressureGapEntity.self, in: context) { $0.id == id }
            try context.save()
        }

        public func saveDiveDerivation(_ record: DiveDerivationRecord) async throws {
            let context = makeContext()
            try upsert(
                DiveDerivationEntity.self,
                in: context,
                matching: { $0.id == record.id },
                update: { $0.apply(record) },
                make: { DiveDerivationEntity() }
            )
            try context.save()
        }

        public func diveDerivation(id: UUID) async throws -> DiveDerivationRecord? {
            let context = makeContext()
            return try fetchAll(DiveDerivationEntity.self, in: context)
                .first { $0.id == id }?
                .toDomain()
        }

        public func allDiveDerivations() async throws -> [DiveDerivationRecord] {
            let context = makeContext()
            return try fetchAll(DiveDerivationEntity.self, in: context)
                .compactMap { $0.toDomain() }
                .sorted { lhs, rhs in
                    if lhs.createdAt != rhs.createdAt {
                        return lhs.createdAt < rhs.createdAt
                    }
                    return lhs.id.uuidString < rhs.id.uuidString
                }
        }

        public func deleteDiveDerivation(id: UUID) async throws {
            let context = makeContext()
            try deleteAll(DiveDerivationEntity.self, in: context) { $0.id == id }
            try context.save()
        }

        // MARK: - Equipment and checks

        public func saveEquipmentConfiguration(_ configuration: EquipmentConfiguration) async throws {
            let context = makeContext()
            try upsert(
                EquipmentConfigurationEntity.self,
                in: context,
                matching: { $0.id == configuration.id },
                update: { $0.apply(configuration) },
                make: { EquipmentConfigurationEntity() }
            )
            try context.save()
        }

        public func equipmentConfiguration(id: UUID) async throws -> EquipmentConfiguration? {
            let context = makeContext()
            return try fetchAll(EquipmentConfigurationEntity.self, in: context)
                .first { $0.id == id }?
                .toDomain()
        }

        public func allEquipmentConfigurations() async throws -> [EquipmentConfiguration] {
            let context = makeContext()
            return try fetchAll(EquipmentConfigurationEntity.self, in: context)
                .map { $0.toDomain() }
                .sorted { $0.id.uuidString < $1.id.uuidString }
        }

        public func deleteEquipmentConfiguration(id: UUID) async throws {
            let context = makeContext()
            try deleteAll(EquipmentConfigurationEntity.self, in: context) { $0.id == id }
            try context.save()
        }

        public func saveWeightCheck(_ check: WeightCheck) async throws {
            let context = makeContext()
            try upsert(
                WeightCheckEntity.self,
                in: context,
                matching: { $0.id == check.id },
                update: { $0.apply(check) },
                make: { WeightCheckEntity() }
            )
            try context.save()
        }

        public func weightCheck(id: UUID) async throws -> WeightCheck? {
            let context = makeContext()
            return try fetchAll(WeightCheckEntity.self, in: context)
                .first { $0.id == id }?
                .toDomain()
        }

        public func weightCheck(forDiveID diveID: UUID) async throws -> WeightCheck? {
            let context = makeContext()
            return try fetchAll(WeightCheckEntity.self, in: context)
                .filter { $0.linkedDiveID == diveID }
                .map { $0.toDomain() }
                .sorted { lhs, rhs in
                    if lhs.dateTime != rhs.dateTime {
                        return lhs.dateTime > rhs.dateTime
                    }
                    return lhs.id.uuidString < rhs.id.uuidString
                }
                .first
        }

        public func allWeightChecks() async throws -> [WeightCheck] {
            let context = makeContext()
            return try fetchAll(WeightCheckEntity.self, in: context)
                .map { $0.toDomain() }
                .sorted { $0.id.uuidString < $1.id.uuidString }
        }

        public func deleteWeightCheck(id: UUID) async throws {
            let context = makeContext()
            try deleteAll(WeightCheckEntity.self, in: context) { $0.id == id }
            try context.save()
        }

        // MARK: - Metadata

        public func saveDiveSite(_ site: DiveSite) async throws {
            let context = makeContext()
            try upsert(
                DiveSiteEntity.self,
                in: context,
                matching: { $0.id == site.id },
                update: { $0.apply(site) },
                make: { DiveSiteEntity() }
            )
            try context.save()
        }

        public func diveSite(id: UUID) async throws -> DiveSite? {
            let context = makeContext()
            return try fetchAll(DiveSiteEntity.self, in: context)
                .first { $0.id == id }?
                .toDomain()
        }

        public func allDiveSites() async throws -> [DiveSite] {
            let context = makeContext()
            return try fetchAll(DiveSiteEntity.self, in: context)
                .map { $0.toDomain() }
                .sorted { $0.id.uuidString < $1.id.uuidString }
        }

        public func deleteDiveSite(id: UUID) async throws {
            let context = makeContext()
            try deleteAll(DiveSiteEntity.self, in: context) { $0.id == id }
            try context.save()
        }

        public func savePerson(_ person: Person) async throws {
            let context = makeContext()
            try upsert(
                PersonEntity.self,
                in: context,
                matching: { $0.id == person.id },
                update: { $0.apply(person) },
                make: { PersonEntity() }
            )
            try context.save()
        }

        public func person(id: UUID) async throws -> Person? {
            let context = makeContext()
            return try fetchAll(PersonEntity.self, in: context)
                .first { $0.id == id }?
                .toDomain()
        }

        public func allPeople() async throws -> [Person] {
            let context = makeContext()
            return try fetchAll(PersonEntity.self, in: context)
                .map { $0.toDomain() }
                .sorted { $0.id.uuidString < $1.id.uuidString }
        }

        public func deletePerson(id: UUID) async throws {
            let context = makeContext()
            try deleteAll(PersonEntity.self, in: context) { $0.id == id }
            try context.save()
        }

        public func saveOperator(_ operatorRecord: Operator) async throws {
            let context = makeContext()
            try upsert(
                OperatorEntity.self,
                in: context,
                matching: { $0.id == operatorRecord.id },
                update: { $0.apply(operatorRecord) },
                make: { OperatorEntity() }
            )
            try context.save()
        }

        public func `operator`(id: UUID) async throws -> Operator? {
            let context = makeContext()
            return try fetchAll(OperatorEntity.self, in: context)
                .first { $0.id == id }?
                .toDomain()
        }

        public func allOperators() async throws -> [Operator] {
            let context = makeContext()
            return try fetchAll(OperatorEntity.self, in: context)
                .map { $0.toDomain() }
                .sorted { $0.id.uuidString < $1.id.uuidString }
        }

        public func deleteOperator(id: UUID) async throws {
            let context = makeContext()
            try deleteAll(OperatorEntity.self, in: context) { $0.id == id }
            try context.save()
        }

        public func saveTrip(_ trip: Trip) async throws {
            let context = makeContext()
            try upsert(
                TripEntity.self,
                in: context,
                matching: { $0.id == trip.id },
                update: { $0.apply(trip) },
                make: { TripEntity() }
            )
            try context.save()
        }

        public func trip(id: UUID) async throws -> Trip? {
            let context = makeContext()
            return try fetchAll(TripEntity.self, in: context)
                .first { $0.id == id }?
                .toDomain()
        }

        public func allTrips() async throws -> [Trip] {
            let context = makeContext()
            return try fetchAll(TripEntity.self, in: context)
                .map { $0.toDomain() }
                .sorted { $0.id.uuidString < $1.id.uuidString }
        }

        public func deleteTrip(id: UUID) async throws {
            let context = makeContext()
            try deleteAll(TripEntity.self, in: context) { $0.id == id }
            try context.save()
        }

        public func saveLabel(_ label: Label) async throws {
            let context = makeContext()
            try upsert(
                LabelEntity.self,
                in: context,
                matching: { $0.id == label.id },
                update: { $0.apply(label) },
                make: { LabelEntity() }
            )
            try context.save()
        }

        public func label(id: UUID) async throws -> Label? {
            let context = makeContext()
            return try fetchAll(LabelEntity.self, in: context)
                .first { $0.id == id }?
                .toDomain()
        }

        public func allLabels() async throws -> [Label] {
            let context = makeContext()
            return try fetchAll(LabelEntity.self, in: context)
                .map { $0.toDomain() }
                .sorted { $0.id.uuidString < $1.id.uuidString }
        }

        public func deleteLabel(id: UUID) async throws {
            let context = makeContext()
            try deleteAll(LabelEntity.self, in: context) { $0.id == id }
            try context.save()
        }

        // MARK: - Overrides

        public func saveOverride(_ override: Override) async throws {
            let context = makeContext()
            try upsert(
                OverrideEntity.self,
                in: context,
                matching: { $0.id == override.id },
                update: { $0.apply(override) },
                make: { OverrideEntity() }
            )
            try context.save()
        }

        public func override(id: UUID) async throws -> Override? {
            let context = makeContext()
            return try fetchAll(OverrideEntity.self, in: context)
                .first { $0.id == id }?
                .toDomain()
        }

        public func overrides(targetID: UUID) async throws -> [Override] {
            let context = makeContext()
            return try fetchAll(OverrideEntity.self, in: context)
                .filter { $0.targetID == targetID }
                .map { $0.toDomain() }
                .sorted { lhs, rhs in
                    if lhs.recordedAt != rhs.recordedAt {
                        return lhs.recordedAt < rhs.recordedAt
                    }
                    return lhs.id.uuidString < rhs.id.uuidString
                }
        }

        public func allOverrides() async throws -> [Override] {
            let context = makeContext()
            return try fetchAll(OverrideEntity.self, in: context)
                .map { $0.toDomain() }
                .sorted { $0.id.uuidString < $1.id.uuidString }
        }

        public func deleteOverride(id: UUID) async throws {
            let context = makeContext()
            try deleteAll(OverrideEntity.self, in: context) { $0.id == id }
            try context.save()
        }

        // MARK: - Aliases and tombstones

        public func saveAlias(_ alias: IdentityAlias) async throws {
            let context = makeContext()
            try upsert(
                IdentityAliasEntity.self,
                in: context,
                matching: { $0.sourceIdentity == alias.sourceIdentity },
                update: { $0.apply(alias) },
                make: { IdentityAliasEntity() }
            )
            try context.save()
        }

        public func alias(sourceIdentity: UUID) async throws -> IdentityAlias? {
            let context = makeContext()
            return try fetchAll(IdentityAliasEntity.self, in: context)
                .filter { $0.sourceIdentity == sourceIdentity }
                .map { $0.toDomain() }
                .sorted { $0.id.uuidString < $1.id.uuidString }
                .first
        }

        public func allAliases() async throws -> [IdentityAlias] {
            let context = makeContext()
            return try fetchAll(IdentityAliasEntity.self, in: context)
                .map { $0.toDomain() }
                .sorted { $0.sourceIdentity.uuidString < $1.sourceIdentity.uuidString }
        }

        public func deleteAlias(sourceIdentity: UUID) async throws {
            let context = makeContext()
            try deleteAll(IdentityAliasEntity.self, in: context) { $0.sourceIdentity == sourceIdentity }
            try context.save()
        }

        public func saveTombstone(_ tombstone: DiveTombstone) async throws {
            let context = makeContext()
            try upsert(
                DiveTombstoneEntity.self,
                in: context,
                matching: { $0.absorbedDiveID == tombstone.absorbedDiveID },
                update: { $0.apply(tombstone) },
                make: { DiveTombstoneEntity() }
            )
            try context.save()
        }

        public func tombstone(absorbedDiveID: UUID) async throws -> DiveTombstone? {
            let context = makeContext()
            return try fetchAll(DiveTombstoneEntity.self, in: context)
                .first { $0.absorbedDiveID == absorbedDiveID }?
                .toDomain()
        }

        public func allTombstones() async throws -> [DiveTombstone] {
            let context = makeContext()
            return try fetchAll(DiveTombstoneEntity.self, in: context)
                .map { $0.toDomain() }
                .sorted { $0.absorbedDiveID.uuidString < $1.absorbedDiveID.uuidString }
        }

        public func deleteTombstone(absorbedDiveID: UUID) async throws {
            let context = makeContext()
            try deleteAll(DiveTombstoneEntity.self, in: context) { $0.absorbedDiveID == absorbedDiveID }
            try context.save()
        }

        // MARK: - Settings

        public func saveSettings(_ settings: AppSettings) async throws {
            let context = makeContext()
            try upsert(
                AppSettingsEntity.self,
                in: context,
                matching: { _ in true },
                update: { $0.apply(settings) },
                make: {
                    let model = AppSettingsEntity()
                    model.id = goodDiveSettingsRecordID
                    return model
                }
            )
            try context.save()
        }

        public func settings() async throws -> AppSettings? {
            let context = makeContext()
            return try fetchAll(AppSettingsEntity.self, in: context)
                .sorted { $0.id.uuidString < $1.id.uuidString }
                .first?
                .toDomain()
        }

        // MARK: - Reconcile

        /// Protocol entry point for launch and remote-change reconcile passes.
        public func runReconcile(now: Date = Date()) async throws {
            _ = try await reconcile(now: now)
        }

        /// Row-aware reconcile pass over visible dives: duplicate rows sharing a
        /// UUID are removed individually, divergent loser identities become
        /// aliases/tombstones at `now`, and the surviving row carries the unioned
        /// collections. Exposed to the app on launch and remote-change notifications.
        @discardableResult
        public func reconcile(now: Date = Date()) async throws -> ReconcileSummary {
            let context = makeContext()
            let tombstonedIDs = Set(try fetchAll(DiveTombstoneEntity.self, in: context).map(\.absorbedDiveID))
            let activeRows = try fetchAll(DiveRecord.self, in: context).filter { !tombstonedIDs.contains($0.id) }
            let rowsAndDives = activeRows.map { model in
                (model: model, dive: model.toDomain())
            }
            let diveValues = rowsAndDives.map(\.dive)
            let indexGroups = DiveReconciler.groupedIndices(for: diveValues)

            var updatedIDs: [UUID] = []
            var removedIDs = Set<UUID>()
            var aliasCount = 0
            var tombstoneCount = 0

            for indices in indexGroups {
                let sortedIndices = indices.sorted { lhs, rhs in
                    DiveReconciler.winnerOrder(diveValues[lhs], diveValues[rhs])
                }
                guard let winnerIndex = sortedIndices.first else { continue }
                let members = indices.map { diveValues[$0] }
                let result = DiveReconciler.reconcile(dives: members, now: now)
                guard let winner = result.dives.first else { continue }

                rowsAndDives[winnerIndex].model.apply(winner)
                for index in sortedIndices.dropFirst() {
                    context.delete(rowsAndDives[index].model)
                }

                for alias in result.aliases {
                    try upsertAlias(alias, in: context)
                    aliasCount += 1
                }
                for tombstone in result.tombstones {
                    try upsertTombstone(tombstone, in: context)
                    tombstoneCount += 1
                }
                removedIDs.formUnion(result.removedDiveIDs)
                updatedIDs.append(winner.id)
            }

            if context.hasChanges {
                try context.save()
            }

            return ReconcileSummary(
                groupCount: indexGroups.count,
                updatedDiveIDs: updatedIDs.sorted { $0.uuidString < $1.uuidString },
                removedDiveIDs: removedIDs.sorted { $0.uuidString < $1.uuidString },
                aliasCount: aliasCount,
                tombstoneCount: tombstoneCount
            )
        }

        private func upsertAlias(_ alias: IdentityAlias, in context: ModelContext) throws {
            try upsert(
                IdentityAliasEntity.self,
                in: context,
                matching: { $0.sourceIdentity == alias.sourceIdentity },
                update: { $0.apply(alias) },
                make: { IdentityAliasEntity() }
            )
        }

        private func upsertTombstone(_ tombstone: DiveTombstone, in context: ModelContext) throws {
            try upsert(
                DiveTombstoneEntity.self,
                in: context,
                matching: { $0.absorbedDiveID == tombstone.absorbedDiveID },
                update: { $0.apply(tombstone) },
                make: { DiveTombstoneEntity() }
            )
        }
    }
#endif
