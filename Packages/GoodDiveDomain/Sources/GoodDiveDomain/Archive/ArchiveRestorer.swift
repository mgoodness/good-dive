import Foundation

/// Restores a versioned export archive into any `GoodDiveStore`.
///
/// Restore validates the manifest schema version, reconciles dives by
/// canonical identity using the deterministic winner/union rules, preserves
/// existing records in `.merge` mode and never deletes existing records not in
/// the archive without explicit confirmation in `.replace` mode.
public struct ArchiveRestorer: Sendable {
    public init() {}

    public func restore(
        _ archiveData: Data,
        into store: any GoodDiveStore,
        options: ArchiveRestoreOptions = ArchiveRestoreOptions()
    ) async throws -> ArchiveRestoreOutcome {
        let archive = try ZipArchive.read(archiveData)
        let manifest = try decodeManifest(from: archive)
        guard manifest.schemaVersion >= ArchiveManifest.minimumSupportedSchemaVersion,
            manifest.schemaVersion <= ArchiveManifest.currentSchemaVersion
        else {
            throw ArchiveError.unsupportedSchemaVersion(
                found: manifest.schemaVersion,
                supported: ArchiveManifest.currentSchemaVersion
            )
        }

        let archived = try decodeArchive(from: archive, manifest: manifest)
        let existing = try await readExisting(from: store)
        let deletionPlan = makeDeletionPlan(existing: existing, archived: archived)

        if options.mode == .replace, !deletionPlan.isEmpty, !options.confirmDeletions {
            return .requiresConfirmation(
                ArchiveRestoreConfirmation(
                    schemaVersion: manifest.schemaVersion,
                    deletionPlan: deletionPlan
                )
            )
        }

        let deleted: ArchiveDeletionPlan
        if options.mode == .replace, !deletionPlan.isEmpty {
            try await delete(deletionPlan, from: store)
            deleted = deletionPlan
        } else {
            deleted = .empty
        }

        try await apply(archived, to: store)

        let remainingExistingDives = existing.dives.filter {
            !deleted.diveIDs.contains($0.id)
        }
        let reconciled = DiveReconciler.reconcile(
            dives: remainingExistingDives + archived.dives,
            now: options.now
        )
        for dive in reconciled.dives {
            try await store.saveDive(dive)
        }
        for alias in reconciled.aliases {
            try await store.saveAlias(alias)
        }
        for tombstone in reconciled.tombstones {
            try await store.saveTombstone(tombstone)
        }
        for id in reconciled.removedDiveIDs {
            try await store.deleteDive(id: id)
        }

        return .restored(
            ArchiveRestoreReport(
                schemaVersion: manifest.schemaVersion,
                exportDate: manifest.exportDate,
                appVersion: manifest.appVersion,
                deleted: deleted,
                removedDiveIDs: reconciled.removedDiveIDs
            )
        )
    }

    /// Snapshot of the archive's decoded records.
    private struct DecodedArchive {
        let dives: [Dive]
        let sourceRecords: [SourceRecord]
        let diveComputers: [DiveComputer]
        let chunks: [SampleChunk]
        let gasSupplies: [GasSupply]
        let transmitters: [Transmitter]
        let pressureGaps: [PressureGap]
        let derivations: [DiveDerivationRecord]
        let equipmentConfigurations: [EquipmentConfiguration]
        let weightChecks: [WeightCheck]
        let diveSites: [DiveSite]
        let people: [Person]
        let operators: [Operator]
        let trips: [Trip]
        let labels: [Label]
        let overrides: [Override]
        let aliases: [IdentityAlias]
        let tombstones: [DiveTombstone]
        let settings: AppSettings?
    }

    /// Snapshot of the store before restore is applied.
    private struct ExistingSnapshot {
        let dives: [Dive]
        let sourceRecords: [SourceRecord]
        let diveComputers: [DiveComputer]
        let chunks: [SampleChunk]
        let gasSupplies: [GasSupply]
        let transmitters: [Transmitter]
        let pressureGaps: [PressureGap]
        let derivations: [DiveDerivationRecord]
        let equipmentConfigurations: [EquipmentConfiguration]
        let weightChecks: [WeightCheck]
        let diveSites: [DiveSite]
        let people: [Person]
        let operators: [Operator]
        let trips: [Trip]
        let labels: [Label]
        let overrides: [Override]
        let aliases: [IdentityAlias]
        let tombstones: [DiveTombstone]
    }

    private func decodeManifest(from archive: ZipArchive) throws -> ArchiveManifest {
        guard let data = archive.entry(named: ArchiveLayout.manifest) else {
            throw ArchiveError.missingEntry(ArchiveLayout.manifest)
        }
        do {
            return try ArchiveJSON.decode(ArchiveManifest.self, from: data)
        } catch {
            throw ArchiveError.invalidManifest(String(describing: error))
        }
    }

    private func decodeArchive(
        from archive: ZipArchive,
        manifest: ArchiveManifest
    ) throws -> DecodedArchive {
        let dives: [Dive] = try decodeTable(ArchiveLayout.dives, from: archive)
        let sourceRecordRows: [ArchiveSourceRecord] = try decodeTable(
            ArchiveLayout.sourceRecords,
            from: archive
        )
        var sourceRecords: [SourceRecord] = []
        for row in sourceRecordRows {
            let pnfPath = ArchiveLayout.pnfPath(forSourceRecordID: row.id)
            guard let rawPNF = archive.entry(named: pnfPath) else {
                throw ArchiveError.missingEntry(pnfPath)
            }
            sourceRecords.append(row.toSourceRecord(rawPNF: rawPNF))
        }
        let diveComputers: [DiveComputer]
        if manifest.schemaVersion >= 2 {
            diveComputers = try decodeTable(ArchiveLayout.diveComputers, from: archive)
        } else {
            // Pre-bump archives predate the registry; restore empty so a
            // backfill can create records from the restored source records.
            diveComputers = []
        }
        let chunks: [SampleChunk] = try decodeTable(ArchiveLayout.sampleChunks, from: archive)
        let gasSupplies: [GasSupply] = try decodeTable(ArchiveLayout.gasSupplies, from: archive)
        let transmitters: [Transmitter] = try decodeTable(ArchiveLayout.transmitters, from: archive)
        let pressureGaps: [PressureGap] = try decodeTable(ArchiveLayout.pressureGaps, from: archive)
        let derivations: [DiveDerivationRecord] = try decodeTable(
            ArchiveLayout.diveDerivations,
            from: archive
        )
        let equipmentConfigurations: [EquipmentConfiguration] = try decodeTable(
            ArchiveLayout.equipmentConfigurations,
            from: archive
        )
        let weightChecks: [WeightCheck] = try decodeTable(ArchiveLayout.weightChecks, from: archive)
        let diveSites: [DiveSite] = try decodeTable(ArchiveLayout.diveSites, from: archive)
        let people: [Person]
        if manifest.schemaVersion >= 3 {
            people = try decodeTable(ArchiveLayout.people, from: archive)
        } else {
            // Pre-v3 archives wrote the same rows under the legacy teammates
            // table name; they restore as Person records with links intact.
            people = try decodeTable(ArchiveLayout.legacyTeammates, from: archive)
        }
        // The operators table is additive (ADR-0011): archives written before
        // #107 simply omit it and restore with no Operator records.
        let operators: [Operator] = try decodeOptionalTable(ArchiveLayout.operators, from: archive)
        // The trips table is additive (ADR-0011): archives written before
        // #108 simply omit it and restore with no Trip records.
        let trips: [Trip] = try decodeOptionalTable(ArchiveLayout.trips, from: archive)
        let labels: [Label] = try decodeTable(ArchiveLayout.labels, from: archive)
        let overrides: [Override] = try decodeTable(ArchiveLayout.overrides, from: archive)
        let aliases: [IdentityAlias] = try decodeTable(ArchiveLayout.aliases, from: archive)
        let tombstones: [DiveTombstone] = try decodeTable(ArchiveLayout.tombstones, from: archive)
        let settingsTable: ArchiveSettingsTable = try decodeTable(ArchiveLayout.settings, from: archive)

        return DecodedArchive(
            dives: dives,
            sourceRecords: sourceRecords,
            diveComputers: diveComputers,
            chunks: chunks,
            gasSupplies: gasSupplies,
            transmitters: transmitters,
            pressureGaps: pressureGaps,
            derivations: derivations,
            equipmentConfigurations: equipmentConfigurations,
            weightChecks: weightChecks,
            diveSites: diveSites,
            people: people,
            operators: operators,
            trips: trips,
            labels: labels,
            overrides: overrides,
            aliases: aliases,
            tombstones: tombstones,
            settings: settingsTable.settings
        )
    }

    private func decodeTable<T: Decodable>(_ path: String, from archive: ZipArchive) throws -> T {
        guard let data = archive.entry(named: path) else {
            throw ArchiveError.missingEntry(path)
        }
        do {
            return try ArchiveJSON.decode(T.self, from: data)
        } catch {
            throw ArchiveError.invalidTable(path, reason: String(describing: error))
        }
    }

    /// Decodes an additive table that archives written before its ticket omit;
    /// an absent entry restores as an empty collection, a malformed one is
    /// still an error.
    private func decodeOptionalTable<T: Decodable>(
        _ path: String,
        from archive: ZipArchive
    ) throws -> [T] {
        guard archive.entry(named: path) != nil else { return [] }
        return try decodeTable(path, from: archive)
    }

    private func readExisting(from store: any GoodDiveStore) async throws -> ExistingSnapshot {
        let dives = try await store.allDives()
        let sourceRecords = try await store.allSourceRecords()
        var chunks: [SampleChunk] = []
        for record in sourceRecords {
            chunks.append(contentsOf: try await store.sampleChunks(sourceRecordID: record.id))
        }
        return ExistingSnapshot(
            dives: dives,
            sourceRecords: sourceRecords,
            diveComputers: try await store.allDiveComputers(),
            chunks: chunks,
            gasSupplies: try await store.allGasSupplies(),
            transmitters: try await store.allTransmitters(),
            pressureGaps: try await store.allPressureGaps(),
            derivations: try await store.allDiveDerivations(),
            equipmentConfigurations: try await store.allEquipmentConfigurations(),
            weightChecks: try await store.allWeightChecks(),
            diveSites: try await store.allDiveSites(),
            people: try await store.allPeople(),
            operators: try await store.allOperators(),
            trips: try await store.allTrips(),
            labels: try await store.allLabels(),
            overrides: try await store.allOverrides(),
            aliases: try await store.allAliases(),
            tombstones: try await store.allTombstones()
        )
    }

    private func makeDeletionPlan(
        existing: ExistingSnapshot,
        archived: DecodedArchive
    ) -> ArchiveDeletionPlan {
        ArchiveDeletionPlan(
            diveIDs: missingIDs(existing.dives.map(\.id), present: Set(archived.dives.map(\.id))),
            sourceRecordIDs: missingIDs(
                existing.sourceRecords.map(\.id),
                present: Set(archived.sourceRecords.map(\.id))
            ),
            sampleChunkIDs: missingIDs(
                existing.chunks.map(\.id),
                present: Set(archived.chunks.map(\.id))
            ),
            gasSupplyIDs: missingIDs(
                existing.gasSupplies.map(\.id),
                present: Set(archived.gasSupplies.map(\.id))
            ),
            transmitterIDs: missingIDs(
                existing.transmitters.map(\.id),
                present: Set(archived.transmitters.map(\.id))
            ),
            pressureGapIDs: missingIDs(
                existing.pressureGaps.map(\.id),
                present: Set(archived.pressureGaps.map(\.id))
            ),
            derivationIDs: missingIDs(
                existing.derivations.map(\.id),
                present: Set(archived.derivations.map(\.id))
            ),
            equipmentConfigurationIDs: missingIDs(
                existing.equipmentConfigurations.map(\.id),
                present: Set(archived.equipmentConfigurations.map(\.id))
            ),
            weightCheckIDs: missingIDs(
                existing.weightChecks.map(\.id),
                present: Set(archived.weightChecks.map(\.id))
            ),
            diveSiteIDs: missingIDs(
                existing.diveSites.map(\.id),
                present: Set(archived.diveSites.map(\.id))
            ),
            personIDs: missingIDs(
                existing.people.map(\.id),
                present: Set(archived.people.map(\.id))
            ),
            operatorIDs: missingIDs(
                existing.operators.map(\.id),
                present: Set(archived.operators.map(\.id))
            ),
            tripIDs: missingIDs(
                existing.trips.map(\.id),
                present: Set(archived.trips.map(\.id))
            ),
            labelIDs: missingIDs(
                existing.labels.map(\.id),
                present: Set(archived.labels.map(\.id))
            ),
            overrideIDs: missingIDs(
                existing.overrides.map(\.id),
                present: Set(archived.overrides.map(\.id))
            ),
            aliasSourceIdentities: missingIDs(
                existing.aliases.map(\.sourceIdentity),
                present: Set(archived.aliases.map(\.sourceIdentity))
            ),
            tombstoneAbsorbedDiveIDs: missingIDs(
                existing.tombstones.map(\.absorbedDiveID),
                present: Set(archived.tombstones.map(\.absorbedDiveID))
            ),
            diveComputerSerials: missingSerials(
                existing.diveComputers.map(\.serial),
                present: Set(archived.diveComputers.map(\.serial))
            )
        )
    }

    private func missingIDs(_ existingIDs: [UUID], present: Set<UUID>) -> [UUID] {
        Array(Set(existingIDs.filter { !present.contains($0) }))
            .sorted { $0.uuidString < $1.uuidString }
    }

    private func missingSerials(
        _ existingSerials: [DiveComputerSerial],
        present: Set<DiveComputerSerial>
    ) -> [DiveComputerSerial] {
        Array(Set(existingSerials.filter { !present.contains($0) }))
            .sorted { $0.rawValue < $1.rawValue }
    }

    private func delete(
        _ plan: ArchiveDeletionPlan,
        from store: any GoodDiveStore
    ) async throws {
        for id in plan.sampleChunkIDs {
            try await store.deleteSampleChunk(id: id)
        }
        for id in plan.pressureGapIDs {
            try await store.deletePressureGap(id: id)
        }
        for id in plan.gasSupplyIDs {
            try await store.deleteGasSupply(id: id)
        }
        for id in plan.transmitterIDs {
            try await store.deleteTransmitter(id: id)
        }
        for id in plan.derivationIDs {
            try await store.deleteDiveDerivation(id: id)
        }
        for id in plan.weightCheckIDs {
            try await store.deleteWeightCheck(id: id)
        }
        for id in plan.equipmentConfigurationIDs {
            try await store.deleteEquipmentConfiguration(id: id)
        }
        for id in plan.diveSiteIDs {
            try await store.deleteDiveSite(id: id)
        }
        for id in plan.personIDs {
            try await store.deletePerson(id: id)
        }
        for id in plan.operatorIDs {
            try await store.deleteOperator(id: id)
        }
        for id in plan.tripIDs {
            try await store.deleteTrip(id: id)
        }
        for id in plan.labelIDs {
            try await store.deleteLabel(id: id)
        }
        for id in plan.overrideIDs {
            try await store.deleteOverride(id: id)
        }
        for id in plan.aliasSourceIdentities {
            try await store.deleteAlias(sourceIdentity: id)
        }
        for id in plan.tombstoneAbsorbedDiveIDs {
            try await store.deleteTombstone(absorbedDiveID: id)
        }
        for serial in plan.diveComputerSerials {
            try await store.deleteDiveComputer(serial: serial)
        }
        for id in plan.sourceRecordIDs {
            try await store.deleteSourceRecord(id: id)
        }
        for id in plan.diveIDs {
            try await store.deleteDive(id: id)
        }
    }

    private func apply(
        _ archived: DecodedArchive,
        to store: any GoodDiveStore
    ) async throws {
        for site in archived.diveSites {
            try await store.saveDiveSite(site)
        }
        for person in archived.people {
            try await store.savePerson(person)
        }
        for operatorRecord in archived.operators {
            try await store.saveOperator(operatorRecord)
        }
        for trip in archived.trips {
            try await store.saveTrip(trip)
        }
        for computer in archived.diveComputers {
            try await store.saveDiveComputer(computer)
        }
        for label in archived.labels {
            try await store.saveLabel(label)
        }
        for configuration in archived.equipmentConfigurations {
            try await store.saveEquipmentConfiguration(configuration)
        }
        for transmitter in archived.transmitters {
            try await store.saveTransmitter(transmitter)
        }
        for supply in archived.gasSupplies {
            try await store.saveGasSupply(supply)
        }
        for gap in archived.pressureGaps {
            try await store.savePressureGap(gap)
        }
        for derivation in archived.derivations {
            try await store.saveDiveDerivation(derivation)
        }
        for check in archived.weightChecks {
            try await store.saveWeightCheck(check)
        }
        for record in archived.sourceRecords {
            try await store.saveSourceRecord(record)
        }
        for chunk in archived.chunks {
            try await store.saveSampleChunk(chunk)
        }
        for override in archived.overrides {
            try await store.saveOverride(override)
        }
        for alias in archived.aliases {
            try await store.saveAlias(alias)
        }
        for tombstone in archived.tombstones {
            try await store.saveTombstone(tombstone)
        }
        if let settings = archived.settings {
            try await store.saveSettings(settings)
        }
    }
}
