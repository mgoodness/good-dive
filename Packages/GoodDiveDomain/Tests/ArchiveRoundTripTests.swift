import Foundation
import Testing
import GoodDiveDomain

private let archiveExportDate = Date(timeIntervalSince1970: 1_800_000_000)
private let archiveCreatedAt = Date(timeIntervalSince1970: 1_700_000_000)
private let archiveStartTime = Date(timeIntervalSince1970: 1_700_100_000)

private func archiveUUID(_ value: Int) -> UUID {
    UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", value))!
}

@Suite("Archive export and restore")
struct ArchiveRoundTripTests {
    @Test("export writes a manifest and restore into a fresh store reproduces a dive")
    func diveRoundTrip() async throws {
        let store = InMemoryGoodDiveStore()
        let dive = Dive(
            id: archiveUUID(1),
            identityKind: .manual,
            createdAt: archiveCreatedAt,
            startDateTime: LocalDateTime(storedWallClock: archiveStartTime),
            unitSystem: .imperial,
            waterType: .salt,
            name: "Garden Wall",
            diveNumber: 7,
            notes: "Clear water",
            entry: .boat,
            logbookRevision: 2
        )
        try await store.saveDive(dive)

        let data = try await ArchiveExporter().export(
            from: store,
            exportedAt: archiveExportDate,
            appVersion: "1.2.3"
        )

        let zip = try ZipArchive.read(data)
        let manifestData = try #require(zip.entry(named: "manifest.json"))
        let manifest = try JSONDecoder().decode(ArchiveManifest.self, from: manifestData)
        #expect(manifest.schemaVersion == ArchiveManifest.currentSchemaVersion)
        #expect(manifest.exportDate == archiveExportDate)
        #expect(manifest.appVersion == "1.2.3")

        let freshStore = InMemoryGoodDiveStore()
        let outcome = try await ArchiveRestorer().restore(data, into: freshStore)
        guard case .restored(let report) = outcome else {
            Issue.record("Expected restore to complete without confirmation")
            return
        }
        #expect(report.schemaVersion == ArchiveManifest.currentSchemaVersion)
        #expect(report.exportDate == archiveExportDate)
        #expect(report.appVersion == "1.2.3")

        let restored = try await freshStore.allDives()
        #expect(restored == [dive])
    }

    @Test("full-fidelity export restores every entity, raw PNF bytes, overrides and CSV summary")
    func fullEntityRoundTrip() async throws {
        let fixture = try makeFullFixture()
        let store = InMemoryGoodDiveStore()
        try await populate(store, with: fixture)

        let data = try await ArchiveExporter().export(
            from: store,
            exportedAt: archiveExportDate,
            appVersion: "2.0.0"
        )
        let zip = try ZipArchive.read(data)

        #expect(zip.entry(named: ArchiveLayoutForTests.sourceRecords) != nil)
        #expect(zip.entry(named: ArchiveLayoutForTests.sampleChunks) != nil)
        #expect(
            zip.entry(named: ArchiveLayoutForTests.pnfPath(for: fixture.sourceRecord.id)) == fixture.sourceRecord.rawPNF
        )
        #expect(zip.entry(named: "tables/dive-computers.json") != nil)

        #expect(zip.entry(named: "tables/gas-plans.json") == nil)
        // Post-v1 (UI hidden, #69): the table stays in the format but is always empty.
        let weightChecksEntry = try #require(zip.entry(named: "tables/weight-checks.json"))
        #expect(try JSONDecoder().decode([WeightCheck].self, from: weightChecksEntry).isEmpty)
        #expect(zip.entry(named: "tables/dive-derivations.json") != nil)

        let csv = try #require(zip.entry(named: "dives.csv"))
        let csvText = String(decoding: csv, as: UTF8.self)
        #expect(
            csvText.hasPrefix(
                "id,dive_number,start_time,name,site,teammates,labels,water_type,unit_system,entry,notes,weight_carried_kg,weight_carried_ditchable_kg,weight_carried_backplate_kg,weight_carried_trim_pockets_kg,weight_carried_note\n"
            ))
        #expect(csvText.contains(fixture.dive.id.uuidString.lowercased()))
        #expect(csvText.contains("Garden Wall"))
        #expect(csvText.contains("Breakwater"))
        #expect(csvText.contains("Sam"))
        #expect(csvText.contains("Training"))
        #expect(csvText.contains("\"Clear water, \"\"very\"\" clear\""))

        let freshStore = InMemoryGoodDiveStore()
        let outcome = try await ArchiveRestorer().restore(data, into: freshStore)
        guard case .restored = outcome else {
            Issue.record("Expected restore to complete")
            return
        }

        #expect(try await freshStore.allDives() == [fixture.dive])
        #expect(try await freshStore.allSourceRecords() == [fixture.sourceRecord])
        #expect(
            try await freshStore.sampleChunks(sourceRecordID: fixture.sourceRecord.id)
                == fixture.chunks.sorted { $0.chunkIndex < $1.chunkIndex })
        #expect(try await freshStore.allGasSupplies() == [fixture.gasSupply])
        #expect(try await freshStore.allTransmitters() == [fixture.transmitter])
        #expect(try await freshStore.allPressureGaps() == [fixture.pressureGap])
        #expect(try await freshStore.allEquipmentConfigurations() == [fixture.equipmentConfiguration])
        #expect(try await freshStore.allWeightChecks().isEmpty)
        #expect(try await freshStore.allDiveSites() == [fixture.site])
        #expect(try await freshStore.allPeople() == [fixture.person])
        #expect(try await freshStore.allLabels() == [fixture.label])
        #expect(try await freshStore.allOverrides() == [fixture.override])
        #expect(try await freshStore.allAliases() == [fixture.alias])
        #expect(try await freshStore.allTombstones() == [fixture.tombstone])
        #expect(try await freshStore.allDiveComputers() == [fixture.diveComputer])
        #expect(try await freshStore.settings() == fixture.settings)
    }

    @Test("export omits the optional CSV summary when disabled")
    func csvSummaryOptional() async throws {
        let store = InMemoryGoodDiveStore()
        try await store.saveDive(
            Dive(id: archiveUUID(9), identityKind: .manual, createdAt: archiveCreatedAt)
        )
        let data = try await ArchiveExporter().export(
            from: store,
            exportedAt: archiveExportDate,
            appVersion: "1.0.0",
            includeCSVSummary: false
        )
        let zip = try ZipArchive.read(data)
        #expect(zip.entry(named: "dives.csv") == nil)
        #expect(zip.entry(named: "tables/dives.json") != nil)
    }

    @Test("derivation records export and restore so split/merge undo survives archive restore")
    func derivationRecordsRoundTrip() async throws {
        let store = InMemoryGoodDiveStore()
        let primary = Dive(
            id: archiveUUID(30), createdAt: archiveCreatedAt,
            startDateTime: LocalDateTime(storedWallClock: archiveStartTime))
        let absorbed = Dive(
            id: archiveUUID(31),
            createdAt: archiveCreatedAt,
            startDateTime: LocalDateTime(storedWallClock: archiveStartTime.addingTimeInterval(120))
        )
        let plan = try #require(DiveMetadataInheritance.planMerge(of: [primary, absorbed]))
        let record = DiveDerivationRecord(
            mergeRecord: DiveMergeRecord(
                mergedDiveID: primary.id,
                orderedSourceDives: [primary, absorbed],
                metadataPlan: plan,
                mergedRevision: 0,
                aliasSourceIdentities: [absorbed.id],
                createdAt: archiveCreatedAt
            )
        )
        try await store.saveDiveDerivation(record)
        let data = try await ArchiveExporter().export(
            from: store,
            exportedAt: archiveExportDate,
            appVersion: "1.0.0"
        )
        let freshStore = InMemoryGoodDiveStore()
        let outcome = try await ArchiveRestorer().restore(data, into: freshStore)
        guard case .restored = outcome else {
            Issue.record("Expected restore to complete")
            return
        }
        #expect(try await freshStore.allDiveDerivations() == [record])
    }

    @Test("leadership, Own role and their undo plan survive archive export and restore")
    func leadershipRoundTrip() async throws {
        let store = InMemoryGoodDiveStore()
        let guide = Person(id: archiveUUID(50), createdAt: archiveCreatedAt, name: "Guide")
        try await store.savePerson(guide)

        let leaderLeadership = DiveLeadership(role: .diveLeader, personID: guide.id)
        let instructorLeadership = DiveLeadership(role: .instructor, personID: guide.id)
        let primary = Dive(
            id: archiveUUID(51),
            createdAt: archiveCreatedAt,
            startDateTime: LocalDateTime(storedWallClock: archiveStartTime),
            teammateIDs: [guide.id],
            leadership: leaderLeadership,
            ownRole: .instructor
        )
        let absorbed = Dive(
            id: archiveUUID(52),
            createdAt: archiveCreatedAt,
            startDateTime: LocalDateTime(storedWallClock: archiveStartTime.addingTimeInterval(120)),
            leadership: instructorLeadership,
            ownRole: .student
        )
        try await store.saveDive(primary)
        try await store.saveDive(absorbed)
        let plan = try #require(DiveMetadataInheritance.planMerge(of: [primary, absorbed]))
        let record = DiveDerivationRecord(
            mergeRecord: DiveMergeRecord(
                mergedDiveID: primary.id,
                orderedSourceDives: [primary, absorbed],
                metadataPlan: plan,
                mergedRevision: 0,
                aliasSourceIdentities: [],
                createdAt: archiveCreatedAt
            )
        )
        try await store.saveDiveDerivation(record)

        let data = try await ArchiveExporter().export(
            from: store,
            exportedAt: archiveExportDate,
            appVersion: "4.0.0"
        )
        let freshStore = InMemoryGoodDiveStore()
        let outcome = try await ArchiveRestorer().restore(data, into: freshStore)
        guard case .restored = outcome else {
            Issue.record("Expected restore to complete")
            return
        }

        #expect(try await freshStore.dive(id: primary.id)?.leadership == leaderLeadership)
        #expect(try await freshStore.dive(id: primary.id)?.ownRole == .instructor)
        #expect(try await freshStore.dive(id: absorbed.id)?.leadership == instructorLeadership)
        #expect(try await freshStore.dive(id: absorbed.id)?.ownRole == .student)
        #expect(try await freshStore.allDiveDerivations() == [record])
    }

    @Test("an archive written before leadership existed restores with both Dive fields unset")
    func olderArchiveWithoutLeadershipRestores() async throws {
        let store = InMemoryGoodDiveStore()
        let dive = Dive(
            id: archiveUUID(60),
            createdAt: archiveCreatedAt,
            startDateTime: LocalDateTime(storedWallClock: archiveStartTime),
            leadership: DiveLeadership(role: .instructor, personID: archiveUUID(61)),
            ownRole: .student
        )
        try await store.saveDive(dive)
        let data = try await ArchiveExporter().export(
            from: store,
            exportedAt: archiveExportDate,
            appVersion: "4.0.0"
        )

        // Simulate a build that predates the fields by dropping the keys the
        // current writer emits.
        let zip = try ZipArchive.read(data)
        let divesEntry = try #require(zip.entry(named: "tables/dives.json"))
        let rows = try #require(
            JSONSerialization.jsonObject(with: divesEntry) as? [[String: Any]]
        )
        let strippedRows = rows.map { row -> [String: Any] in
            var stripped = row
            stripped.removeValue(forKey: "leadership")
            stripped.removeValue(forKey: "ownRole")
            return stripped
        }
        let legacy = try replacingArchiveEntry(
            data,
            path: "tables/dives.json",
            with: try JSONSerialization.data(withJSONObject: strippedRows, options: [.sortedKeys])
        )

        let freshStore = InMemoryGoodDiveStore()
        let outcome = try await ArchiveRestorer().restore(legacy, into: freshStore)
        guard case .restored = outcome else {
            Issue.record("Expected the older archive to restore")
            return
        }
        #expect(try await freshStore.dive(id: dive.id)?.leadership == nil)
        #expect(try await freshStore.dive(id: dive.id)?.ownRole == nil)
    }

    @Test("operator records export and restore with their type, location and notes")
    func operatorRecordsRoundTrip() async throws {
        let store = InMemoryGoodDiveStore()
        let shop = Operator(
            id: archiveUUID(50),
            createdAt: archiveCreatedAt,
            name: "Monterey Dive Shop",
            type: .diveShop,
            location: "Monterey, CA",
            notes: "Fills Nitrox"
        )
        let bare = Operator(id: archiveUUID(51), createdAt: archiveCreatedAt, name: "Blue Water")
        try await store.saveOperator(shop)
        try await store.saveOperator(bare)

        let data = try await ArchiveExporter().export(
            from: store,
            exportedAt: archiveExportDate,
            appVersion: "3.0.0"
        )
        let zip = try ZipArchive.read(data)
        #expect(zip.entry(named: "tables/operators.json") != nil)

        let freshStore = InMemoryGoodDiveStore()
        let outcome = try await ArchiveRestorer().restore(data, into: freshStore)
        guard case .restored = outcome else {
            Issue.record("Expected restore to complete")
            return
        }
        #expect(try await freshStore.allOperators() == [shop, bare])
    }

    @Test("an archive written before the operators table restores with no operators")
    func archiveWithoutOperatorTableRestores() async throws {
        let store = InMemoryGoodDiveStore()
        let dive = Dive(id: archiveUUID(52), createdAt: archiveCreatedAt)
        try await store.saveDive(dive)
        let data = try await ArchiveExporter().export(
            from: store,
            exportedAt: archiveExportDate,
            appVersion: "3.0.0"
        )
        let withoutOperators = try removingArchiveEntry(data, path: "tables/operators.json")

        let target = InMemoryGoodDiveStore()
        let outcome = try await ArchiveRestorer().restore(withoutOperators, into: target)
        guard case .restored = outcome else {
            Issue.record("Expected the older archive to restore")
            return
        }
        #expect(try await target.allOperators().isEmpty)
        #expect(try await target.allDives() == [dive])
    }

    @Test("trip records and their dive links export and restore")
    func tripRecordsRoundTrip() async throws {
        let store = InMemoryGoodDiveStore()
        let shop = Operator(id: archiveUUID(59), createdAt: archiveCreatedAt, name: "Sea of Cortez Divers")
        try await store.saveOperator(shop)
        let start = LocalDate(year: 2026, month: 1, day: 15)
        let end = LocalDate(year: 2026, month: 1, day: 22)
        let trip = Trip(
            id: archiveUUID(60),
            createdAt: archiveCreatedAt,
            name: "Baja 2026",
            startDay: start,
            endDay: end,
            operatorID: shop.id,
            location: "Sea of Cortez",
            notes: "Liveaboard week"
        )
        let bare = Trip(id: archiveUUID(61), createdAt: archiveCreatedAt, name: "Weekend")
        let linked = Dive(id: archiveUUID(62), createdAt: archiveCreatedAt, tripID: trip.id)
        try await store.saveTrip(trip)
        try await store.saveTrip(bare)
        try await store.saveDive(linked)

        let data = try await ArchiveExporter().export(
            from: store,
            exportedAt: archiveExportDate,
            appVersion: "3.0.0"
        )
        let zip = try ZipArchive.read(data)
        #expect(zip.entry(named: "tables/trips.json") != nil)

        let freshStore = InMemoryGoodDiveStore()
        let outcome = try await ArchiveRestorer().restore(data, into: freshStore)
        guard case .restored = outcome else {
            Issue.record("Expected restore to complete")
            return
        }
        #expect(try await freshStore.allTrips() == [trip, bare])
        #expect(try await freshStore.dive(id: linked.id)?.tripID == trip.id)
    }

    @Test("a Dive Operator override and the inherited Trip Operator export and restore")
    func operatorOverrideRoundTrip() async throws {
        let store = InMemoryGoodDiveStore()
        let tripOperator = Operator(
            id: archiveUUID(65),
            createdAt: archiveCreatedAt,
            name: "Sea of Cortez Divers",
            type: .liveaboard
        )
        let diveOperator = Operator(
            id: archiveUUID(66),
            createdAt: archiveCreatedAt,
            name: "Cabo Day Boats"
        )
        let trip = Trip(
            id: archiveUUID(67),
            createdAt: archiveCreatedAt,
            name: "Baja 2026",
            operatorID: tripOperator.id
        )
        let inheriting = Dive(id: archiveUUID(68), createdAt: archiveCreatedAt, tripID: trip.id)
        let overridden = Dive(
            id: archiveUUID(69),
            createdAt: archiveCreatedAt,
            tripID: trip.id,
            operatorOverrideID: diveOperator.id
        )
        try await store.saveOperator(tripOperator)
        try await store.saveOperator(diveOperator)
        try await store.saveTrip(trip)
        try await store.saveDive(inheriting)
        try await store.saveDive(overridden)

        let data = try await ArchiveExporter().export(
            from: store,
            exportedAt: archiveExportDate,
            appVersion: "3.0.0"
        )

        let freshStore = InMemoryGoodDiveStore()
        let outcome = try await ArchiveRestorer().restore(data, into: freshStore)
        guard case .restored = outcome else {
            Issue.record("Expected restore to complete")
            return
        }
        #expect(try await freshStore.dive(id: overridden.id)?.operatorOverrideID == diveOperator.id)
        #expect(try await freshStore.dive(id: inheriting.id)?.operatorOverrideID == nil)

        // The effective Operator resolves after restore without being copied.
        #expect(
            try await freshStore.dives(matching: DiveQuery(operatorID: tripOperator.id)).map(\.id) == [inheriting.id])
        #expect(
            try await freshStore.dives(matching: DiveQuery(operatorID: diveOperator.id)).map(\.id) == [overridden.id])
    }

    @Test("an archive whose dive rows predate the Operator override restores it as unset")
    func archiveWithoutOperatorOverrideRestores() async throws {
        let store = InMemoryGoodDiveStore()
        let dive = Dive(
            id: archiveUUID(70),
            createdAt: archiveCreatedAt,
            tripID: archiveUUID(71),
            operatorOverrideID: archiveUUID(72)
        )
        let trip = Trip(
            id: archiveUUID(71),
            createdAt: archiveCreatedAt,
            name: "Baja 2026",
            operatorID: archiveUUID(73)
        )
        try await store.saveTrip(trip)
        try await store.saveDive(dive)
        let data = try await ArchiveExporter().export(
            from: store,
            exportedAt: archiveExportDate,
            appVersion: "2.9.0"
        )

        // Strip the key an archive written before Operator inheritance never held.
        let archive = try ZipArchive.read(data)
        let diveData = try #require(archive.entry(named: "tables/dives.json"))
        let rows = try #require(JSONSerialization.jsonObject(with: diveData) as? [[String: Any]])
        let legacyRows = rows.map { row in
            var stripped = row
            stripped.removeValue(forKey: "operatorOverrideID")
            return stripped
        }
        let legacyDives = try JSONSerialization.data(withJSONObject: legacyRows)
        let legacyArchive = try replacingArchiveEntry(
            data,
            path: "tables/dives.json",
            with: legacyDives
        )

        let target = InMemoryGoodDiveStore()
        let outcome = try await ArchiveRestorer().restore(legacyArchive, into: target)
        guard case .restored = outcome else {
            Issue.record("Expected the older archive to restore")
            return
        }
        #expect(try await target.dive(id: dive.id)?.operatorOverrideID == nil)
        #expect(try await target.dive(id: dive.id)?.tripID == trip.id)
        // The Trip's Operator still inherits into the restored Dive.
        #expect(try await target.dives(matching: DiveQuery(operatorID: trip.operatorID)).map(\.id) == [dive.id])
    }

    @Test("an archive written before the trips table restores with no trips and unlinked dives")
    func archiveWithoutTripTableRestores() async throws {
        let store = InMemoryGoodDiveStore()
        let trip = Trip(id: archiveUUID(63), createdAt: archiveCreatedAt, name: "Baja 2026")
        let dive = Dive(id: archiveUUID(64), createdAt: archiveCreatedAt, tripID: trip.id)
        try await store.saveTrip(trip)
        try await store.saveDive(dive)
        let data = try await ArchiveExporter().export(
            from: store,
            exportedAt: archiveExportDate,
            appVersion: "3.0.0"
        )
        let withoutTrips = try removingArchiveEntry(data, path: "tables/trips.json")

        let target = InMemoryGoodDiveStore()
        let outcome = try await ArchiveRestorer().restore(withoutTrips, into: target)
        guard case .restored = outcome else {
            Issue.record("Expected the older archive to restore")
            return
        }
        #expect(try await target.allTrips().isEmpty)
        #expect(try await target.allDives() == [dive])
    }

    @Test("export writes the people table under the current schema version")
    func exportWritesPeopleTable() async throws {
        let store = InMemoryGoodDiveStore()
        let person = Person(id: archiveUUID(20), createdAt: archiveCreatedAt, name: "Sam")
        try await store.savePerson(person)
        let data = try await ArchiveExporter().export(
            from: store,
            exportedAt: archiveExportDate,
            appVersion: "3.0.0"
        )
        let zip = try ZipArchive.read(data)
        #expect(zip.entry(named: "tables/people.json") != nil)
        #expect(zip.entry(named: "tables/teammates.json") == nil)

        let manifestData = try #require(zip.entry(named: "manifest.json"))
        let manifest = try JSONDecoder().decode(ArchiveManifest.self, from: manifestData)
        #expect(manifest.schemaVersion == 3)
        #expect(ArchiveManifest.currentSchemaVersion == 3)
    }

    @Test("a pre-Person archive restores its teammates table as people with dive links intact")
    func legacyTeammatesTableRestoresAsPeople() async throws {
        let personID = archiveUUID(40)
        let diveID = archiveUUID(41)
        let source = InMemoryGoodDiveStore()
        let person = Person(id: personID, createdAt: archiveCreatedAt, name: "Sam", notes: "GUE-F")
        try await source.savePerson(person)
        try await source.saveDive(
            Dive(
                id: diveID,
                createdAt: archiveCreatedAt,
                startDateTime: LocalDateTime(storedWallClock: archiveStartTime),
                teammateIDs: [personID]
            )
        )
        let data = try await ArchiveExporter().export(
            from: source,
            exportedAt: archiveExportDate,
            appVersion: "2.0.0"
        )
        let legacy = try rewriteArchiveEntries(data) { entries in
            try entries.map { entry in
                if entry.path == "tables/people.json" {
                    return ZipEntry(path: "tables/teammates.json", data: entry.data)
                }
                if entry.path == "manifest.json" {
                    let manifest = try JSONDecoder().decode(ArchiveManifest.self, from: entry.data)
                    let legacyManifest = ArchiveManifest(
                        schemaVersion: 2,
                        exportDate: manifest.exportDate,
                        appVersion: manifest.appVersion
                    )
                    return ZipEntry(path: entry.path, data: try JSONEncoder().encode(legacyManifest))
                }
                return entry
            }
        }

        let freshStore = InMemoryGoodDiveStore()
        let outcome = try await ArchiveRestorer().restore(legacy, into: freshStore)
        guard case .restored(let report) = outcome else {
            Issue.record("Expected the legacy archive to restore")
            return
        }
        #expect(report.schemaVersion == 2)
        #expect(try await freshStore.allPeople() == [person])
        #expect(try await freshStore.dive(id: diveID)?.teammateIDs == [personID])
    }
}

private func rewriteArchiveEntries(
    _ data: Data,
    _ transform: ([ZipEntry]) throws -> [ZipEntry]
) throws -> Data {
    let archive = try ZipArchive.read(data)
    return try ZipArchive(entries: try transform(archive.entries)).encoded()
}

private func removingArchiveEntry(_ data: Data, path: String) throws -> Data {
    try rewriteArchiveEntries(data) { entries in
        entries.filter { $0.path != path }
    }
}

private func renamingArchiveEntry(_ data: Data, path: String, to newPath: String) throws -> Data {
    try rewriteArchiveEntries(data) { entries in
        entries.map { entry in
            entry.path == path ? ZipEntry(path: newPath, data: entry.data) : entry
        }
    }
}

private func replacingArchiveEntry(_ data: Data, path: String, with newData: Data) throws -> Data {
    try rewriteArchiveEntries(data) { entries in
        entries.map { entry in
            entry.path == path ? ZipEntry(path: path, data: newData) : entry
        }
    }
}

/// Mirrors the archive layout paths used by the production writer.
private enum ArchiveLayoutForTests {
    static let sourceRecords = "tables/source-records.json"
    static let sampleChunks = "tables/sample-chunks.json"
    static func pnfPath(for id: UUID) -> String {
        "pnf/" + id.uuidString.lowercased() + ".pnf"
    }
}

private struct FullArchiveFixture {
    let sourceRecord: SourceRecord
    let chunks: [SampleChunk]
    let dive: Dive
    let transmitter: Transmitter
    let gasSupply: GasSupply
    let pressureGap: PressureGap
    let equipmentConfiguration: EquipmentConfiguration
    let weightCheck: WeightCheck
    let site: DiveSite
    let person: Person
    let label: Label
    let override: Override
    let alias: IdentityAlias
    let tombstone: DiveTombstone
    let diveComputer: DiveComputer
    let settings: AppSettings
}

private func makeFullFixture() throws -> FullArchiveFixture {
    let siteID = archiveUUID(10)
    let personID = archiveUUID(11)
    let labelID = archiveUUID(12)
    let configID = archiveUUID(13)
    let weightCheckID = archiveUUID(14)
    let transmitterID = archiveUUID(15)
    let gasSupplyID = archiveUUID(16)
    let absorptionID = archiveUUID(17)

    let site = DiveSite(
        id: siteID,
        createdAt: archiveCreatedAt,
        name: "Breakwater",
        location: "Monterey, CA",
        coordinates: GeoCoordinates(
            latitude: Decimal(string: "36.6094")!,
            longitude: Decimal(string: "-121.8830")!
        )
    )
    let person = Person(id: personID, createdAt: archiveCreatedAt, name: "Sam", notes: "GUE-F")
    let label = Label(id: labelID, createdAt: archiveCreatedAt, name: "Training")

    let cylinder = Cylinder(
        id: archiveUUID(18),
        name: "D12",
        waterCapacity: Volume(millilitres: 12_000),
        ratedPressure: Pressure(millibars: 200_000),
        nominalGasVolume: Volume(millilitres: 2_400_000),
        preset: .twelveLitre,
        gueTankFactor: GUETankFactor(hundredths: 300)
    )
    let cylinderSet = CylinderSet(
        id: archiveUUID(19),
        label: "D12 (24 L)",
        cylinder: cylinder,
        count: .doubles,
        valveConfiguration: ValveConfiguration(connection: .din, hasIsolationManifold: true)
    )
    let equipmentConfiguration = EquipmentConfiguration(
        id: configID,
        createdAt: archiveCreatedAt,
        name: "Cold water doubles",
        cylinderSet: cylinderSet,
        exposureSuit: ExposureSuit(
            kind: .drysuit,
            undergarment: Undergarment(name: "Heavyweight", thicknessMillimetres: 250)
        ),
        rig: Rig(name: "BPW", backplateMaterial: .stainlessSteel, wing: "Eclipse 40", harness: "DIR"),
        accessories: [Accessory(id: archiveUUID(20), name: "Canister light", category: .canisterLight)]
    )

    let rawPNF = Data([0x10, 0x00, 0xFF, 0x7F, 0x80, 0x01, 0x02, 0x03, 0x04])
    let sourceRecord = SourceRecord(
        computerSerial: DiveComputerSerial("abc123"),
        fingerprint: PNFFingerprint(rawValue: 0x0102_0304),
        rawPNF: rawPNF,
        createdAt: archiveCreatedAt,
        startDateTime: LocalDateTime(storedWallClock: archiveStartTime),
        modelCode: 13,
        firmwareVersion: "V105",
        firmwareNumber: 105,
        logversion: 17,
        sampleIntervalMilliseconds: 10_000,
        sourceUnitSystem: .imperial,
        densityKilogramsPerCubicMetre: 1_030,
        deviceDuration: DeviceDuration(seconds: 1_800),
        deviceMaxDepth: Depth(millimetres: 30_000),
        deviceAverageDepth: Depth(millimetres: 18_000),
        diveNumber: 7,
        sampleCount: 180
    )
    let diveComputer = DiveComputer(
        serial: sourceRecord.computerSerial,
        name: "My Peregrine TX",
        model: "Peregrine TX",
        firmware: "V105",
        lastSeen: archiveStartTime
    )
    let chunks = [
        SampleChunk(sourceRecordID: sourceRecord.id, chunkIndex: 1, payload: Data([0xAA, 0xBB])),
        SampleChunk(sourceRecordID: sourceRecord.id, chunkIndex: 0, payload: Data([0xCC, 0xDD])),
    ]
    let dive = Dive(
        id: sourceRecord.id,
        identityKind: .computerSource,
        sourceRecordIDs: [sourceRecord.id],
        createdAt: archiveCreatedAt,
        startDateTime: LocalDateTime(storedWallClock: archiveStartTime),
        unitSystem: .imperial,
        waterType: .salt,
        name: "Garden Wall",
        diveNumber: 7,
        diveSiteID: siteID,
        teammateIDs: [personID],
        labelIDs: [labelID],
        notes: "Clear water, \"very\" clear",
        conditions: DiveConditions(
            weather: "Sunny",
            visibility: UnitConversion.depth(15, in: .metres),
            airTemperature: UnitConversion.temperature(Decimal(18), in: .celsius)
        ),
        entry: .boat,
        equipmentConfigurationID: configID,
        weightCheckID: weightCheckID,
        logbookRevision: 3
    )

    let transmitter = Transmitter(
        id: transmitterID,
        serialNumber: "123456",
        tankSlot: .t1,
        createdAt: archiveCreatedAt
    )
    let gasSupply = GasSupply(
        id: gasSupplyID,
        diveID: dive.id,
        sourceRecordID: sourceRecord.id,
        role: .primary,
        gasMix: GasMix(oxygenPercent: Decimal(32), heliumPercent: Decimal(0), preset: .nx32),
        cylinderSet: cylinderSet,
        transmitterID: transmitterID,
        createdAt: archiveCreatedAt
    )
    let pressureGap = PressureGap(
        id: archiveUUID(21),
        gasSupplyID: gasSupplyID,
        sourceRecordID: sourceRecord.id,
        startSampleIndex: 100,
        endSampleIndex: 104,
        reason: .noSignal30Seconds
    )
    let distribution = WeightDistribution(
        ditchable: Mass(grams: 4_000),
        backplate: Mass(grams: 4_000),
        trimPockets: Mass(grams: 6_000)
    )
    let weightCheck = WeightCheck(
        id: weightCheckID,
        createdAt: archiveCreatedAt,
        dateTime: archiveStartTime,
        linkedDiveID: dive.id,
        notes: "Neutral at 3 m",
        equipmentConfigurationID: configID,
        waterType: .salt,
        totalWeight: Mass(grams: 14_000),
        distribution: distribution,
        tankGasState: .pressure(Pressure(millibars: 5_000_000)),
        outcome: .neutral(
            stopDepth: Depth(millimetres: 3_000),
            reserveGas: Pressure(millibars: 5_000_000)
        ),
        provenance: .userEntered,
        isConfirmed: true,
        isPinned: true,
        isExcluded: false
    )

    let override = Override(
        id: archiveUUID(23),
        targetID: dive.id,
        fieldKey: "scr",
        value: .pressure(Pressure(millibars: 18_500)),
        source: .userEntered,
        recordedAt: archiveStartTime
    )
    let alias = IdentityAlias(
        sourceIdentity: absorptionID,
        resolvedDiveIDs: [dive.id],
        kind: .mergedIntoPrimary,
        createdAt: archiveCreatedAt
    )
    let tombstone = DiveTombstone(
        absorbedDiveID: absorptionID,
        mergedIntoDiveID: dive.id,
        createdAt: archiveCreatedAt
    )
    let settings = AppSettings(
        displayUnitSystem: .imperial,
        bodyMass: UnitConversion.mass(Decimal(180), in: .pounds),
        defaultPlanningSCR: SCR(value: Decimal(string: "0.75")!, unitSystem: .imperial),
        teamSize: 3,
        defaultCylinder: DefaultCylinder(preset: .hp100, count: .doubles),
        hasExplicitDefaultCylinder: true,
        syncComputerClockOnImport: true
    )

    return FullArchiveFixture(
        sourceRecord: sourceRecord,
        chunks: chunks,
        dive: dive,
        transmitter: transmitter,
        gasSupply: gasSupply,
        pressureGap: pressureGap,
        equipmentConfiguration: equipmentConfiguration,
        weightCheck: weightCheck,
        site: site,
        person: person,
        label: label,
        override: override,
        alias: alias,
        tombstone: tombstone,
        diveComputer: diveComputer,
        settings: settings
    )
}

private func populate(_ store: InMemoryGoodDiveStore, with fixture: FullArchiveFixture) async throws {
    try await store.saveDive(fixture.dive)
    try await store.saveSourceRecord(fixture.sourceRecord)
    for chunk in fixture.chunks {
        try await store.saveSampleChunk(chunk)
    }
    try await store.saveTransmitter(fixture.transmitter)
    try await store.saveGasSupply(fixture.gasSupply)
    try await store.savePressureGap(fixture.pressureGap)
    try await store.saveEquipmentConfiguration(fixture.equipmentConfiguration)
    try await store.saveWeightCheck(fixture.weightCheck)
    try await store.saveDiveSite(fixture.site)
    try await store.savePerson(fixture.person)
    try await store.saveLabel(fixture.label)
    try await store.saveOverride(fixture.override)
    try await store.saveAlias(fixture.alias)
    try await store.saveTombstone(fixture.tombstone)
    try await store.saveDiveComputer(fixture.diveComputer)
    try await store.saveSettings(fixture.settings)
}

@Suite("Archive dive computer registry")
struct ArchiveDiveComputerTests {
    @Test("naming and clearing a computer persists and round-trips through export and restore")
    func namingAndClearingRoundTrip() async throws {
        let serial = DiveComputerSerial("ABC123")
        let lastSeen = Date(timeIntervalSince1970: 1_700_200_000)
        let store = InMemoryGoodDiveStore()
        try await store.upsertDiveComputerMetadata(
            serial: serial,
            model: "Peregrine TX",
            firmware: "V105",
            lastSeen: lastSeen
        )
        try await store.setDiveComputerName("Backplate baby", for: serial)

        let namedArchive = try await ArchiveExporter().export(
            from: store,
            exportedAt: archiveExportDate,
            appVersion: "2.0.0"
        )
        let namedStore = InMemoryGoodDiveStore()
        let namedOutcome = try await ArchiveRestorer().restore(namedArchive, into: namedStore)
        guard case .restored = namedOutcome else {
            Issue.record("Expected named-computer restore to complete")
            return
        }
        let restoredNamed = try #require(try await namedStore.diveComputer(serial: serial))
        #expect(restoredNamed.name == "Backplate baby")
        #expect(restoredNamed.model == "Peregrine TX")
        #expect(restoredNamed.firmware == "V105")
        #expect(restoredNamed.lastSeen == lastSeen)
        #expect(restoredNamed.id == DeterministicUUID.diveComputer(serial: serial))

        // Clearing the name (forget) keeps the record and metadata.
        try await store.clearDiveComputerName(for: serial)
        let forgottenArchive = try await ArchiveExporter().export(
            from: store,
            exportedAt: archiveExportDate,
            appVersion: "2.0.0"
        )
        let forgottenStore = InMemoryGoodDiveStore()
        let forgottenOutcome = try await ArchiveRestorer().restore(forgottenArchive, into: forgottenStore)
        guard case .restored = forgottenOutcome else {
            Issue.record("Expected forgotten-computer restore to complete")
            return
        }
        let restoredForgotten = try #require(try await forgottenStore.diveComputer(serial: serial))
        #expect(restoredForgotten.name == nil)
        #expect(restoredForgotten.model == "Peregrine TX")
        #expect(restoredForgotten.firmware == "V105")
        #expect(restoredForgotten.lastSeen == lastSeen)
    }

    @Test("pre-bump archives restore with an empty registry, then backfill applies")
    func preBumpArchiveRestoresEmptyRegistryThenBackfillApplies() async throws {
        let firstSerial = DiveComputerSerial("ABC123")
        let secondSerial = DiveComputerSerial("ZZ999")
        let firstRecord = SourceRecord(
            computerSerial: firstSerial,
            fingerprint: PNFFingerprint(rawValue: 0x0000_0001),
            rawPNF: Data([0x01]),
            createdAt: archiveStartTime,
            startDateTime: LocalDateTime(storedWallClock: archiveStartTime),
            sampleCount: 1
        )
        let laterFirstRecord = SourceRecord(
            computerSerial: firstSerial,
            fingerprint: PNFFingerprint(rawValue: 0x0000_0002),
            rawPNF: Data([0x02]),
            createdAt: archiveStartTime,
            startDateTime: LocalDateTime(storedWallClock: archiveStartTime.addingTimeInterval(600)),
            sampleCount: 1
        )
        let secondRecord = SourceRecord(
            computerSerial: secondSerial,
            fingerprint: PNFFingerprint(rawValue: 0x0000_0003),
            rawPNF: Data([0x03]),
            createdAt: archiveStartTime,
            startDateTime: LocalDateTime(storedWallClock: archiveStartTime.addingTimeInterval(300)),
            sampleCount: 1
        )
        let source = InMemoryGoodDiveStore()
        for record in [firstRecord, laterFirstRecord, secondRecord] {
            try await source.saveSourceRecord(record)
            try await source.saveDive(
                Dive(
                    id: record.id,
                    identityKind: .computerSource,
                    sourceRecordIDs: [record.id],
                    createdAt: archiveStartTime,
                    startDateTime: record.startDateTime
                )
            )
        }

        let currentArchive = try await ArchiveExporter().export(
            from: source,
            exportedAt: archiveExportDate,
            appVersion: "1.0.0"
        )
        // Simulate an archive written before the dive-computers table existed
        // and before Teammate became Person.
        let withoutRegistry = try renamingArchiveEntry(
            try removingArchiveEntry(currentArchive, path: "tables/dive-computers.json"),
            path: "tables/people.json",
            to: "tables/teammates.json"
        )
        let v1Manifest = try JSONEncoder().encode(
            ArchiveManifest(
                schemaVersion: 1,
                exportDate: archiveExportDate,
                appVersion: "1.0.0"
            )
        )
        let preBumpArchive = try replacingArchiveEntry(
            withoutRegistry,
            path: "manifest.json",
            with: v1Manifest
        )

        let target = InMemoryGoodDiveStore()
        let outcome = try await ArchiveRestorer().restore(preBumpArchive, into: target)
        guard case .restored = outcome else {
            Issue.record("Expected pre-bump restore to complete")
            return
        }
        #expect(try await target.allDiveComputers().isEmpty)
        #expect(try await target.allSourceRecords().count == 3)

        let created = try await DiveComputerBackfill.backfill(on: target)
        #expect(created.count == 2)
        let computers = try await target.allDiveComputers()
        #expect(computers.count == 2)
        let first = try #require(try await target.diveComputer(serial: firstSerial))
        #expect(first.name == nil)
        #expect(first.model == nil)
        #expect(first.firmware == nil)
        #expect(first.lastSeen == archiveStartTime.addingTimeInterval(600))
        let second = try #require(try await target.diveComputer(serial: secondSerial))
        #expect(second.name == nil)
        #expect(second.model == nil)
        #expect(second.firmware == nil)
        #expect(second.lastSeen == archiveStartTime.addingTimeInterval(300))

        // Running backfill again adds nothing and preserves the records.
        let again = try await DiveComputerBackfill.backfill(on: target)
        #expect(again.isEmpty)
        #expect(try await target.allDiveComputers() == computers)
    }
}

@Suite("Archive Weight carried")
struct ArchiveWeightCarriedTests {
    @Test("Weight carried round-trips through the archive and appears in the CSV summary")
    func weightCarriedRoundTripAndCSV() async throws {
        let store = InMemoryGoodDiveStore()
        let dive = Dive(
            id: archiveUUID(1),
            identityKind: .manual,
            createdAt: archiveCreatedAt,
            startDateTime: LocalDateTime(storedWallClock: archiveStartTime),
            waterType: .brackish,
            weightCarried: WeightCarried(
                total: Mass(grams: 8_500),
                distribution: WeightDistribution(
                    ditchable: Mass(grams: 4_000),
                    backplate: Mass(grams: 2_500),
                    trimPockets: Mass(grams: 2_000)
                ),
                note: "Steel, \"plate\""
            )
        )
        let bare = Dive(id: archiveUUID(2), identityKind: .manual, createdAt: archiveCreatedAt)
        try await store.saveDive(dive)
        try await store.saveDive(bare)

        let data = try await ArchiveExporter().export(from: store, exportedAt: archiveExportDate, appVersion: "1")
        let zip = try ZipArchive.read(data)
        let csv = String(decoding: try #require(zip.entry(named: "dives.csv")), as: UTF8.self)
        #expect(csv.contains(",8.5,4,2.5,2,\"Steel, \"\"plate\"\"\"\n"))
        #expect(csv.contains("\(archiveUUID(2).uuidString.lowercased()),,,,,,,,metric,,,,,,,\n"))

        let fresh = InMemoryGoodDiveStore()
        _ = try await ArchiveRestorer().restore(data, into: fresh)
        let restored = try await fresh.allDives().sorted { $0.id.uuidString < $1.id.uuidString }
        #expect(restored == [dive, bare])
    }
}
