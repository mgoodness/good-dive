import Foundation

/// Exports a `GoodDiveStore` as a versioned full-fidelity zip archive
/// (SPEC §3; ADR-0011).
///
/// The archive contains `manifest.json`, one JSON table per entity and the
/// raw source-record PNF files byte-for-byte. Recommendations and derived
/// values are not exported: they are computed from the restored inputs.
public struct ArchiveExporter: Sendable {
    public init() {}

    public func export(
        from store: any GoodDiveStore,
        exportedAt: Date,
        appVersion: String,
        includeCSVSummary: Bool = true
    ) async throws -> Data {
        let manifest = ArchiveManifest(exportDate: exportedAt, appVersion: appVersion)

        let dives = try await store.allDives()
        let sourceRecords = try await store.allSourceRecords()
        let diveComputers = try await store.allDiveComputers()
        var chunks: [SampleChunk] = []
        for record in sourceRecords {
            chunks.append(contentsOf: try await store.sampleChunks(sourceRecordID: record.id))
        }
        let gasSupplies = try await store.allGasSupplies()
        let transmitters = try await store.allTransmitters()
        let pressureGaps = try await store.allPressureGaps()
        let derivations = try await store.allDiveDerivations()
        let equipmentConfigurations = try await store.allEquipmentConfigurations()
        // Post-v1 (UI hidden, #69): the table stays in the format but is always
        // written empty so stale or re-synced checks never leave the device.
        // Write `store.allWeightChecks()` again when the feature returns.
        let weightChecks: [WeightCheck] = []
        let diveSites = try await store.allDiveSites()
        let people = try await store.allPeople()
        let operators = try await store.allOperators()
        let trips = try await store.allTrips()
        let labels = try await store.allLabels()
        let overrides = try await store.allOverrides()
        let aliases = try await store.allAliases()
        let tombstones = try await store.allTombstones()
        let settings = try await store.settings()

        var entries = [
            ZipEntry(path: ArchiveLayout.manifest, data: try ArchiveJSON.encode(manifest)),
            ZipEntry(path: ArchiveLayout.dives, data: try ArchiveJSON.encode(dives)),
            ZipEntry(
                path: ArchiveLayout.sourceRecords,
                data: try ArchiveJSON.encode(sourceRecords.map(ArchiveSourceRecord.init))
            ),
            ZipEntry(
                path: ArchiveLayout.diveComputers,
                data: try ArchiveJSON.encode(diveComputers)
            ),
            ZipEntry(path: ArchiveLayout.sampleChunks, data: try ArchiveJSON.encode(chunks)),
            ZipEntry(path: ArchiveLayout.gasSupplies, data: try ArchiveJSON.encode(gasSupplies)),
            ZipEntry(path: ArchiveLayout.transmitters, data: try ArchiveJSON.encode(transmitters)),
            ZipEntry(path: ArchiveLayout.pressureGaps, data: try ArchiveJSON.encode(pressureGaps)),
            ZipEntry(
                path: ArchiveLayout.diveDerivations,
                data: try ArchiveJSON.encode(derivations)
            ),
            ZipEntry(
                path: ArchiveLayout.equipmentConfigurations,
                data: try ArchiveJSON.encode(equipmentConfigurations)
            ),
            ZipEntry(path: ArchiveLayout.weightChecks, data: try ArchiveJSON.encode(weightChecks)),
            ZipEntry(path: ArchiveLayout.diveSites, data: try ArchiveJSON.encode(diveSites)),
            ZipEntry(path: ArchiveLayout.people, data: try ArchiveJSON.encode(people)),
            ZipEntry(path: ArchiveLayout.operators, data: try ArchiveJSON.encode(operators)),
            ZipEntry(path: ArchiveLayout.trips, data: try ArchiveJSON.encode(trips)),
            ZipEntry(path: ArchiveLayout.labels, data: try ArchiveJSON.encode(labels)),
            ZipEntry(path: ArchiveLayout.overrides, data: try ArchiveJSON.encode(overrides)),
            ZipEntry(path: ArchiveLayout.aliases, data: try ArchiveJSON.encode(aliases)),
            ZipEntry(path: ArchiveLayout.tombstones, data: try ArchiveJSON.encode(tombstones)),
            ZipEntry(
                path: ArchiveLayout.settings,
                data: try ArchiveJSON.encode(ArchiveSettingsTable(settings: settings))
            ),
        ]

        for record in sourceRecords {
            entries.append(
                ZipEntry(
                    path: ArchiveLayout.pnfPath(forSourceRecordID: record.id),
                    data: record.rawPNF
                )
            )
        }

        if includeCSVSummary {
            let visibleDives = try await store.dives()
            entries.append(
                ZipEntry(
                    path: ArchiveLayout.csvSummary,
                    data: ArchiveCSV.divesSummary(
                        dives: visibleDives,
                        sites: diveSites,
                        people: people,
                        labels: labels
                    )
                )
            )
        }

        return try ZipArchive(entries: entries).encoded()
    }
}
