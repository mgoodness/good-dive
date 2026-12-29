import Foundation
import Testing
import GoodDiveDomain

private let restoreExportDate = Date(timeIntervalSince1970: 1_800_000_000)
private let restoreCreatedAt = Date(timeIntervalSince1970: 1_700_000_000)
private let restoreNow = Date(timeIntervalSince1970: 1_800_000_500)

private func restoreUUID(_ value: Int) -> UUID {
    UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", value))!
}

private func makeSourceRecord(
    serial: String = "ABC123",
    fingerprint: UInt32 = 0x0102_0304,
    rawPNF: Data = Data([0x10, 0x20, 0x30])
) -> SourceRecord {
    SourceRecord(
        computerSerial: DiveComputerSerial(serial),
        fingerprint: PNFFingerprint(rawValue: fingerprint),
        rawPNF: rawPNF,
        createdAt: restoreCreatedAt,
        sampleCount: 1
    )
}

private func rewriteEntries(
    _ data: Data,
    _ transform: ([ZipEntry]) throws -> [ZipEntry]
) throws -> Data {
    let archive = try ZipArchive.read(data)
    return try ZipArchive(entries: try transform(archive.entries)).encoded()
}

private func replacingEntry(_ data: Data, path: String, with newData: Data) throws -> Data {
    try rewriteEntries(data) { entries in
        entries.map { entry in
            entry.path == path ? ZipEntry(path: path, data: newData) : entry
        }
    }
}

private func removingEntry(_ data: Data, path: String) throws -> Data {
    try rewriteEntries(data) { entries in
        entries.filter { $0.path != path }
    }
}

private func addingUnknownField(
    toJSON data: Data,
    key: String,
    value: String
) throws -> Data {
    let object = try JSONSerialization.jsonObject(with: data)
    if var array = object as? [[String: Any]] {
        for index in array.indices {
            array[index][key] = value
        }
        return try JSONSerialization.data(withJSONObject: array, options: [.sortedKeys])
    }
    if var dictionary = object as? [String: Any] {
        dictionary[key] = value
        return try JSONSerialization.data(withJSONObject: dictionary, options: [.sortedKeys])
    }
    return data
}

private func expectArchiveError(
    _ expected: ArchiveError,
    _ body: () async throws -> Void
) async {
    do {
        try await body()
        Issue.record("Expected \(expected) to be thrown")
    } catch let error as ArchiveError {
        #expect(error == expected)
    } catch {
        Issue.record("Expected ArchiveError, got \(error)")
    }
}

@Suite("Archive restore validation and reconciliation")
struct ArchiveRestoreTests {
    @Test("restore rejects an unsupported manifest schema version without changing the store")
    func rejectsUnsupportedSchemaVersion() async throws {
        let source = InMemoryGoodDiveStore()
        try await source.saveDive(
            Dive(id: restoreUUID(1), identityKind: .manual, createdAt: restoreCreatedAt)
        )
        let data = try await ArchiveExporter().export(
            from: source,
            exportedAt: restoreExportDate,
            appVersion: "1.0.0"
        )
        let unsupportedManifest = try JSONEncoder().encode(
            ArchiveManifest(
                schemaVersion: ArchiveManifest.currentSchemaVersion + 1,
                exportDate: restoreExportDate,
                appVersion: "3.0.0"
            )
        )
        let unsupported = try replacingEntry(
            data,
            path: "manifest.json",
            with: unsupportedManifest
        )

        let target = InMemoryGoodDiveStore()
        try await target.saveDive(
            Dive(id: restoreUUID(2), identityKind: .manual, createdAt: restoreCreatedAt)
        )

        await expectArchiveError(
            .unsupportedSchemaVersion(
                found: ArchiveManifest.currentSchemaVersion + 1,
                supported: ArchiveManifest.currentSchemaVersion
            )
        ) {
            _ = try await ArchiveRestorer().restore(unsupported, into: target)
        }

        let tooOldManifest = try JSONEncoder().encode(
            ArchiveManifest(
                schemaVersion: ArchiveManifest.minimumSupportedSchemaVersion - 1,
                exportDate: restoreExportDate,
                appVersion: "0.1.0"
            )
        )
        let tooOld = try replacingEntry(data, path: "manifest.json", with: tooOldManifest)
        await expectArchiveError(
            .unsupportedSchemaVersion(
                found: ArchiveManifest.minimumSupportedSchemaVersion - 1,
                supported: ArchiveManifest.currentSchemaVersion
            )
        ) {
            _ = try await ArchiveRestorer().restore(tooOld, into: target)
        }
        #expect(try await target.allDives().map(\.id) == [restoreUUID(2)])
    }

    @Test("restore reports missing or malformed archive entries clearly")
    func rejectsMissingAndMalformedEntries() async throws {
        let source = InMemoryGoodDiveStore()
        let record = makeSourceRecord()
        try await source.saveSourceRecord(record)
        try await source.saveDive(
            Dive(
                id: record.id,
                identityKind: .computerSource,
                sourceRecordIDs: [record.id],
                createdAt: restoreCreatedAt
            )
        )
        let data = try await ArchiveExporter().export(
            from: source,
            exportedAt: restoreExportDate,
            appVersion: "1.0.0"
        )

        let missingManifest = try removingEntry(data, path: "manifest.json")
        await expectArchiveError(.missingEntry("manifest.json")) {
            _ = try await ArchiveRestorer().restore(missingManifest, into: InMemoryGoodDiveStore())
        }

        let missingDives = try removingEntry(data, path: "tables/dives.json")
        await expectArchiveError(.missingEntry("tables/dives.json")) {
            _ = try await ArchiveRestorer().restore(missingDives, into: InMemoryGoodDiveStore())
        }

        let badManifest = try replacingEntry(
            data,
            path: "manifest.json",
            with: Data("not-json".utf8)
        )
        do {
            _ = try await ArchiveRestorer().restore(badManifest, into: InMemoryGoodDiveStore())
            Issue.record("Expected invalid manifest error")
        } catch let error as ArchiveError {
            guard case .invalidManifest = error else {
                Issue.record("Expected invalidManifest, got \(error)")
                return
            }
        }

        let badDives = try replacingEntry(
            data,
            path: "tables/dives.json",
            with: Data("{".utf8)
        )
        do {
            _ = try await ArchiveRestorer().restore(badDives, into: InMemoryGoodDiveStore())
            Issue.record("Expected invalid table error")
        } catch let error as ArchiveError {
            guard case .invalidTable(let table, _) = error else {
                Issue.record("Expected invalidTable, got \(error)")
                return
            }
            #expect(table == "tables/dives.json")
        }

        let missingPNF = try removingEntry(
            data,
            path: "pnf/" + record.id.uuidString.lowercased() + ".pnf"
        )
        await expectArchiveError(
            .missingEntry("pnf/" + record.id.uuidString.lowercased() + ".pnf")
        ) {
            _ = try await ArchiveRestorer().restore(missingPNF, into: InMemoryGoodDiveStore())
        }
    }

    @Test("older clients tolerate unknown fields in newer archive JSON")
    func toleratesUnknownNewerJSONFields() async throws {
        let source = InMemoryGoodDiveStore()
        let record = makeSourceRecord(rawPNF: Data([0xAA, 0xBB, 0xCC]))
        let override = Override(
            id: restoreUUID(30),
            targetID: record.id,
            fieldKey: "scr",
            value: .number(Decimal(string: "18.5")!),
            recordedAt: restoreCreatedAt
        )
        let dive = Dive(
            id: record.id,
            identityKind: .computerSource,
            sourceRecordIDs: [record.id],
            createdAt: restoreCreatedAt,
            name: "Future field dive"
        )
        try await source.saveSourceRecord(record)
        try await source.saveDive(dive)
        try await source.saveOverride(override)

        var data = try await ArchiveExporter().export(
            from: source,
            exportedAt: restoreExportDate,
            appVersion: "1.0.0"
        )
        let archive = try ZipArchive.read(data)
        data = try rewriteEntries(data) { entries in
            try entries.map { entry in
                switch entry.path {
                case "manifest.json", "tables/dives.json", "tables/source-records.json":
                    return ZipEntry(
                        path: entry.path,
                        data: try addingUnknownField(
                            toJSON: entry.data,
                            key: "futureField",
                            value: "ignored"
                        )
                    )
                default:
                    return entry
                }
            }
        }
        #expect(try ZipArchive.read(data).paths == archive.paths)

        let target = InMemoryGoodDiveStore()
        let outcome = try await ArchiveRestorer().restore(data, into: target)
        guard case .restored = outcome else {
            Issue.record("Expected restore to tolerate newer fields")
            return
        }
        #expect(try await target.allDives() == [dive])
        #expect(try await target.allSourceRecords() == [record])
        #expect(try await target.allOverrides() == [override])
    }

    @Test("restore is idempotent and preserves existing overrides and records in merge mode")
    func idempotentMergePreservesOverridesAndExistingData() async throws {
        let record = makeSourceRecord(rawPNF: Data([0x01, 0x02, 0x03, 0x04]))
        let dive = Dive(
            id: record.id,
            identityKind: .computerSource,
            sourceRecordIDs: [record.id],
            createdAt: restoreCreatedAt,
            name: "Archive dive"
        )
        let archivedOverride = Override(
            id: restoreUUID(40),
            targetID: dive.id,
            fieldKey: "scr",
            value: .pressure(Pressure(millibars: 18_500)),
            recordedAt: restoreCreatedAt
        )
        let source = InMemoryGoodDiveStore()
        try await source.saveSourceRecord(record)
        try await source.saveDive(dive)
        try await source.saveOverride(archivedOverride)
        let data = try await ArchiveExporter().export(
            from: source,
            exportedAt: restoreExportDate,
            appVersion: "1.0.0"
        )

        let target = InMemoryGoodDiveStore()
        try await target.saveSourceRecord(record)
        try await target.saveDive(dive)
        let localOverride = Override(
            id: restoreUUID(41),
            targetID: dive.id,
            fieldKey: "notes",
            value: .text("local override"),
            recordedAt: restoreCreatedAt.addingTimeInterval(5)
        )
        let localDive = Dive(
            id: restoreUUID(42),
            identityKind: .manual,
            createdAt: restoreCreatedAt,
            name: "Local only"
        )
        try await target.saveOverride(localOverride)
        try await target.saveDive(localDive)

        let first = try await ArchiveRestorer().restore(
            data,
            into: target,
            options: ArchiveRestoreOptions(mode: .merge, now: restoreNow)
        )
        guard case .restored(let firstReport) = first else {
            Issue.record("Expected merge restore to complete")
            return
        }
        #expect(firstReport.deleted.isEmpty)
        #expect(
            try await target.allDives().map(\.id).sorted { $0.uuidString < $1.uuidString }
                == [dive.id, localDive.id].sorted { $0.uuidString < $1.uuidString })
        let overridesAfterFirst = try await target.allOverrides()
        #expect(overridesAfterFirst.contains(archivedOverride))
        #expect(overridesAfterFirst.contains(localOverride))

        let second = try await ArchiveRestorer().restore(
            data,
            into: target,
            options: ArchiveRestoreOptions(mode: .merge, now: restoreNow.addingTimeInterval(10))
        )
        guard case .restored(let secondReport) = second else {
            Issue.record("Expected second merge restore to complete")
            return
        }
        #expect(secondReport.removedDiveIDs.isEmpty)
        #expect(
            try await target.allDives().map(\.id).sorted { $0.uuidString < $1.uuidString }
                == [dive.id, localDive.id].sorted { $0.uuidString < $1.uuidString })
        #expect(try await target.allOverrides() == overridesAfterFirst)
        #expect(try await target.allSourceRecords() == [record])
    }

    @Test("restore reconciles archived duplicate dives by canonical identity with deterministic winner and unions")
    func reconcilesArchivedDuplicates() async throws {
        let record = makeSourceRecord()
        let winnerID = restoreUUID(50)
        let loserID = restoreUUID(51)
        let labelA = restoreUUID(60)
        let labelB = restoreUUID(61)
        let mateA = restoreUUID(62)
        let mateB = restoreUUID(63)

        let winner = Dive(
            id: winnerID,
            identityKind: .computerSource,
            sourceRecordIDs: [record.id],
            createdAt: restoreCreatedAt,
            name: "Earlier",
            teammateIDs: [mateA],
            labelIDs: [labelA]
        )
        let loser = Dive(
            id: loserID,
            identityKind: .computerSource,
            sourceRecordIDs: [record.id],
            createdAt: restoreCreatedAt.addingTimeInterval(60),
            name: "Later",
            teammateIDs: [mateB, mateA],
            labelIDs: [labelB, labelA]
        )
        let source = InMemoryGoodDiveStore()
        try await source.saveSourceRecord(record)
        try await source.saveDive(loser)
        try await source.saveDive(winner)
        let data = try await ArchiveExporter().export(
            from: source,
            exportedAt: restoreExportDate,
            appVersion: "1.0.0"
        )

        let target = InMemoryGoodDiveStore()
        let outcome = try await ArchiveRestorer().restore(
            data,
            into: target,
            options: ArchiveRestoreOptions(mode: .merge, now: restoreNow)
        )
        guard case .restored(let report) = outcome else {
            Issue.record("Expected restore to complete")
            return
        }
        #expect(report.removedDiveIDs == [loserID])
        let restoredDives = try await target.allDives()
        #expect(restoredDives.count == 1)
        let reconciled = try #require(restoredDives.first)
        #expect(reconciled.id == winnerID)
        #expect(reconciled.name == "Earlier")
        #expect(
            reconciled.labelIDs.sorted { $0.uuidString < $1.uuidString }
                == [labelA, labelB].sorted { $0.uuidString < $1.uuidString })
        #expect(
            reconciled.teammateIDs.sorted { $0.uuidString < $1.uuidString }
                == [mateA, mateB].sorted { $0.uuidString < $1.uuidString })
        #expect(try await target.alias(sourceIdentity: loserID)?.resolvedDiveIDs == [winnerID])
        #expect(try await target.tombstone(absorbedDiveID: loserID)?.mergedIntoDiveID == winnerID)
    }

    @Test("restore reconciles an archived dive with an existing canonical duplicate keeping the earlier winner")
    func reconcilesAgainstExistingCanonicalDuplicate() async throws {
        let record = makeSourceRecord()
        let existingID = restoreUUID(70)
        let archivedID = restoreUUID(71)
        let existingLabel = restoreUUID(72)
        let archivedLabel = restoreUUID(73)

        let archivedDive = Dive(
            id: archivedID,
            identityKind: .computerSource,
            sourceRecordIDs: [record.id],
            createdAt: restoreCreatedAt.addingTimeInterval(100),
            name: "Archived later",
            labelIDs: [archivedLabel]
        )
        let source = InMemoryGoodDiveStore()
        try await source.saveSourceRecord(record)
        try await source.saveDive(archivedDive)
        let data = try await ArchiveExporter().export(
            from: source,
            exportedAt: restoreExportDate,
            appVersion: "1.0.0"
        )

        let target = InMemoryGoodDiveStore()
        let existingDive = Dive(
            id: existingID,
            identityKind: .computerSource,
            sourceRecordIDs: [record.id],
            createdAt: restoreCreatedAt,
            name: "Existing earlier",
            labelIDs: [existingLabel]
        )
        try await target.saveDive(existingDive)

        let outcome = try await ArchiveRestorer().restore(
            data,
            into: target,
            options: ArchiveRestoreOptions(mode: .merge, now: restoreNow)
        )
        guard case .restored(let report) = outcome else {
            Issue.record("Expected restore to complete")
            return
        }
        #expect(report.removedDiveIDs == [archivedID])
        let restoredDives = try await target.allDives()
        #expect(restoredDives.count == 1)
        let reconciled = try #require(restoredDives.first)
        #expect(reconciled.id == existingID)
        #expect(reconciled.name == "Existing earlier")
        #expect(
            reconciled.labelIDs.sorted { $0.uuidString < $1.uuidString }
                == [existingLabel, archivedLabel].sorted { $0.uuidString < $1.uuidString })
        #expect(try await target.alias(sourceIdentity: archivedID)?.resolvedDiveIDs == [existingID])
    }

    @Test("restore never deletes existing data without confirmation and replace needs explicit confirmation")
    func replaceRequiresConfirmationBeforeDeletingExistingData() async throws {
        let archiveDive = Dive(
            id: restoreUUID(80),
            identityKind: .manual,
            createdAt: restoreCreatedAt,
            name: "Archived"
        )
        let archiveLabel = Label(
            id: restoreUUID(81),
            createdAt: restoreCreatedAt,
            name: "Archived label"
        )
        let source = InMemoryGoodDiveStore()
        try await source.saveDive(archiveDive)
        try await source.saveLabel(archiveLabel)
        let data = try await ArchiveExporter().export(
            from: source,
            exportedAt: restoreExportDate,
            appVersion: "1.0.0"
        )

        let extraDive = Dive(
            id: restoreUUID(90),
            identityKind: .manual,
            createdAt: restoreCreatedAt,
            name: "Local extra"
        )
        let extraLabel = Label(
            id: restoreUUID(91),
            createdAt: restoreCreatedAt,
            name: "Local label"
        )

        // Merge keeps everything local and adds the archive.
        let mergeTarget = InMemoryGoodDiveStore()
        try await mergeTarget.saveDive(archiveDive)
        try await mergeTarget.saveDive(extraDive)
        try await mergeTarget.saveLabel(extraLabel)
        let mergeOutcome = try await ArchiveRestorer().restore(
            data,
            into: mergeTarget,
            options: ArchiveRestoreOptions(mode: .merge, now: restoreNow)
        )
        guard case .restored(let mergeReport) = mergeOutcome else {
            Issue.record("Expected merge restore to complete")
            return
        }
        #expect(mergeReport.deleted.isEmpty)
        #expect(Set(try await mergeTarget.allDives().map(\.id)) == [archiveDive.id, extraDive.id])
        #expect(Set(try await mergeTarget.allLabels().map(\.id)) == [archiveLabel.id, extraLabel.id])

        // Replace without confirmation changes nothing and surfaces the plan.
        let replaceTarget = InMemoryGoodDiveStore()
        try await replaceTarget.saveDive(archiveDive)
        try await replaceTarget.saveDive(extraDive)
        try await replaceTarget.saveLabel(extraLabel)
        let blocked = try await ArchiveRestorer().restore(
            data,
            into: replaceTarget,
            options: ArchiveRestoreOptions(
                mode: .replace,
                confirmDeletions: false,
                now: restoreNow
            )
        )
        guard case .requiresConfirmation(let confirmation) = blocked else {
            Issue.record("Expected replace without confirmation to require confirmation")
            return
        }
        #expect(confirmation.schemaVersion == ArchiveManifest.currentSchemaVersion)
        #expect(confirmation.deletionPlan.diveIDs == [extraDive.id])
        #expect(confirmation.deletionPlan.labelIDs == [extraLabel.id])
        #expect(confirmation.deletionPlan.totalCount == 2)
        #expect(!confirmation.deletionPlan.isEmpty)
        #expect(Set(try await replaceTarget.allDives().map(\.id)) == [archiveDive.id, extraDive.id])
        #expect(Set(try await replaceTarget.allLabels().map(\.id)) == [extraLabel.id])

        // Confirming replace deletes only the existing records absent from the archive.
        let confirmed = try await ArchiveRestorer().restore(
            data,
            into: replaceTarget,
            options: ArchiveRestoreOptions(
                mode: .replace,
                confirmDeletions: true,
                now: restoreNow
            )
        )
        guard case .restored(let replaceReport) = confirmed else {
            Issue.record("Expected confirmed replace restore to complete")
            return
        }
        #expect(replaceReport.deleted.diveIDs == [extraDive.id])
        #expect(replaceReport.deleted.labelIDs == [extraLabel.id])
        #expect(try await replaceTarget.allDives() == [archiveDive])
        #expect(try await replaceTarget.allLabels() == [archiveLabel])

        // A second confirmed replace has nothing to delete.
        let again = try await ArchiveRestorer().restore(
            data,
            into: replaceTarget,
            options: ArchiveRestoreOptions(
                mode: .replace,
                confirmDeletions: true,
                now: restoreNow
            )
        )
        guard case .restored(let againReport) = again else {
            Issue.record("Expected idempotent replace restore to complete")
            return
        }
        #expect(againReport.deleted.isEmpty)
    }

    @Test("archive errors expose clear recovery-oriented descriptions")
    func errorDescriptions() {
        let cases: [(ArchiveError, String)] = [
            (
                .unsupportedSchemaVersion(found: 9, supported: ArchiveManifest.currentSchemaVersion),
                "schema version 9"
            ),
            (.missingEntry("manifest.json"), "manifest.json"),
            (.invalidManifest("bad json"), "bad json"),
            (.invalidTable("tables/dives.json", reason: "bad row"), "bad row"),
            (.invalidArchive("corrupt"), "corrupt"),
        ]
        for (error, fragment) in cases {
            #expect(error.errorDescription?.contains(fragment) == true)
        }
    }

    @Test("older archives without a default cylinder decode it as 12 L single")
    func olderArchiveWithoutDefaultCylinderUsesDefault() async throws {
        let record = makeSourceRecord()
        let dive = Dive(
            id: record.id,
            identityKind: .computerSource,
            sourceRecordIDs: [record.id],
            createdAt: restoreCreatedAt,
            name: "Archive dive"
        )
        let source = InMemoryGoodDiveStore()
        try await source.saveSourceRecord(record)
        try await source.saveDive(dive)
        try await source.saveSettings(
            AppSettings(
                displayUnitSystem: .imperial,
                teamSize: 3,
                defaultCylinder: DefaultCylinder(preset: .hp100, count: .doubles),
                hasExplicitDefaultCylinder: true
            )
        )
        let data = try await ArchiveExporter().export(
            from: source,
            exportedAt: restoreExportDate,
            appVersion: "1.0.0"
        )
        let settingsData = try #require(
            try ZipArchive.read(data).entry(named: "tables/settings.json")
        )
        var object = try #require(
            try JSONSerialization.jsonObject(with: settingsData) as? [String: Any]
        )
        var settings = try #require(object["settings"] as? [String: Any])
        #expect(settings["defaultCylinder"] != nil)
        #expect(settings["hasExplicitDefaultCylinder"] != nil)
        settings.removeValue(forKey: "defaultCylinder")
        settings.removeValue(forKey: "hasExplicitDefaultCylinder")
        object["settings"] = settings
        let legacySettings = try JSONSerialization.data(
            withJSONObject: object,
            options: [.sortedKeys]
        )
        let legacyArchive = try replacingEntry(
            data,
            path: "tables/settings.json",
            with: legacySettings
        )

        let target = InMemoryGoodDiveStore()
        let outcome = try await ArchiveRestorer().restore(legacyArchive, into: target)
        guard case .restored = outcome else {
            Issue.record("Expected restore to complete")
            return
        }
        let restored = try #require(try await target.settings())
        #expect(restored.defaultCylinder == DefaultCylinder(preset: .twelveLitre, count: .single))
        #expect(restored.hasExplicitDefaultCylinder == false)
        #expect(restored.displayUnitSystem == .imperial)
        #expect(restored.teamSize == 3)
    }

    @Test("confirmed replace deletes existing records from every entity table absent from the archive")
    func confirmedReplaceDeletesAllMissingEntityTypes() async throws {
        let archiveDive = Dive(
            id: restoreUUID(200),
            identityKind: .manual,
            createdAt: restoreCreatedAt,
            name: "Archived"
        )
        let source = InMemoryGoodDiveStore()
        try await source.saveDive(archiveDive)
        let data = try await ArchiveExporter().export(
            from: source,
            exportedAt: restoreExportDate,
            appVersion: "1.0.0"
        )

        let target = InMemoryGoodDiveStore()
        try await target.saveDive(archiveDive)

        let extraDive = Dive(
            id: restoreUUID(201),
            identityKind: .manual,
            createdAt: restoreCreatedAt,
            name: "Extra dive"
        )
        let extraRecord = SourceRecord(
            computerSerial: DiveComputerSerial("EXTRA1"),
            fingerprint: PNFFingerprint(rawValue: 0x9999_9999),
            rawPNF: Data([0x01, 0x02]),
            createdAt: restoreCreatedAt,
            sampleCount: 1
        )
        let extraChunk = SampleChunk(
            sourceRecordID: extraRecord.id,
            chunkIndex: 0,
            payload: Data([0x09])
        )
        let extraTransmitter = Transmitter(
            id: restoreUUID(202),
            serialNumber: "654321",
            tankSlot: .t2,
            createdAt: restoreCreatedAt
        )
        let cylinderSet = CylinderSet(
            id: restoreUUID(203),
            cylinder: Cylinder(
                id: restoreUUID(204),
                name: "AL80",
                waterCapacity: Volume(millilitres: 11_100),
                ratedPressure: Pressure(millibars: 206_843),
                preset: .al80
            ),
            count: .single,
            valveConfiguration: ValveConfiguration(connection: .din)
        )
        let extraGasSupply = GasSupply(
            id: restoreUUID(205),
            diveID: extraDive.id,
            sourceRecordID: extraRecord.id,
            gasMix: GasMix(oxygenPercent: Decimal(32), heliumPercent: Decimal(0), preset: .nx32),
            cylinderSet: cylinderSet,
            transmitterID: extraTransmitter.id,
            createdAt: restoreCreatedAt
        )
        let extraGap = PressureGap(
            id: restoreUUID(206),
            gasSupplyID: extraGasSupply.id,
            sourceRecordID: extraRecord.id,
            startSampleIndex: 1,
            endSampleIndex: 2,
            reason: .aiOff
        )
        let extraEquipment = EquipmentConfiguration(
            id: restoreUUID(208),
            createdAt: restoreCreatedAt,
            name: "Extra kit",
            cylinderSet: cylinderSet
        )
        let extraWeightCheck = WeightCheck(
            id: restoreUUID(209),
            createdAt: restoreCreatedAt,
            dateTime: restoreCreatedAt,
            equipmentConfigurationID: extraEquipment.id,
            waterType: .fresh,
            totalWeight: Mass(grams: 10_000),
            distribution: WeightDistribution(
                ditchable: Mass(grams: 10_000),
                backplate: Mass(grams: 0),
                trimPockets: Mass(grams: 0)
            ),
            tankGasState: .full,
            outcome: .neutral(stopDepth: nil, reserveGas: nil)
        )
        let extraSite = DiveSite(
            id: restoreUUID(210),
            createdAt: restoreCreatedAt,
            name: "Extra site"
        )
        let extraPerson = Person(
            id: restoreUUID(211),
            createdAt: restoreCreatedAt,
            name: "Extra person"
        )
        let extraOperator = Operator(
            id: restoreUUID(216),
            createdAt: restoreCreatedAt,
            name: "Extra operator"
        )
        let extraTrip = Trip(
            id: restoreUUID(217),
            createdAt: restoreCreatedAt,
            name: "Extra trip",
            operatorID: extraOperator.id
        )
        let extraLabel = Label(
            id: restoreUUID(212),
            createdAt: restoreCreatedAt,
            name: "Extra label"
        )
        let extraOverride = Override(
            id: restoreUUID(213),
            targetID: archiveDive.id,
            fieldKey: "scr",
            value: .text("extra"),
            recordedAt: restoreCreatedAt
        )
        let extraAlias = IdentityAlias(
            sourceIdentity: restoreUUID(214),
            resolvedDiveIDs: [archiveDive.id],
            kind: .mergedIntoPrimary,
            createdAt: restoreCreatedAt
        )
        let extraTombstone = DiveTombstone(
            absorbedDiveID: restoreUUID(215),
            mergedIntoDiveID: archiveDive.id,
            createdAt: restoreCreatedAt
        )
        let extraComputer = DiveComputer(
            serial: DiveComputerSerial("EXTRA2"),
            name: "Extra computer",
            model: "Peregrine TX",
            firmware: "V105",
            lastSeen: restoreCreatedAt
        )

        try await target.saveDive(extraDive)
        try await target.saveSourceRecord(extraRecord)
        try await target.saveSampleChunk(extraChunk)
        try await target.saveTransmitter(extraTransmitter)
        try await target.saveGasSupply(extraGasSupply)
        try await target.savePressureGap(extraGap)
        try await target.saveEquipmentConfiguration(extraEquipment)
        try await target.saveWeightCheck(extraWeightCheck)
        try await target.saveDiveSite(extraSite)
        try await target.savePerson(extraPerson)
        try await target.saveOperator(extraOperator)
        try await target.saveTrip(extraTrip)
        try await target.saveLabel(extraLabel)
        try await target.saveOverride(extraOverride)
        try await target.saveAlias(extraAlias)
        try await target.saveTombstone(extraTombstone)
        try await target.saveDiveComputer(extraComputer)

        let outcome = try await ArchiveRestorer().restore(
            data,
            into: target,
            options: ArchiveRestoreOptions(
                mode: .replace,
                confirmDeletions: true,
                now: restoreNow
            )
        )
        guard case .restored(let report) = outcome else {
            Issue.record("Expected confirmed replace to complete")
            return
        }
        #expect(report.deleted.diveIDs == [extraDive.id])
        #expect(report.deleted.sourceRecordIDs == [extraRecord.id])
        #expect(report.deleted.sampleChunkIDs == [extraChunk.id])
        #expect(report.deleted.gasSupplyIDs == [extraGasSupply.id])
        #expect(report.deleted.transmitterIDs == [extraTransmitter.id])
        #expect(report.deleted.pressureGapIDs == [extraGap.id])
        #expect(report.deleted.equipmentConfigurationIDs == [extraEquipment.id])
        #expect(report.deleted.weightCheckIDs == [extraWeightCheck.id])
        #expect(report.deleted.diveSiteIDs == [extraSite.id])
        #expect(report.deleted.personIDs == [extraPerson.id])
        #expect(report.deleted.operatorIDs == [extraOperator.id])
        #expect(report.deleted.tripIDs == [extraTrip.id])
        #expect(report.deleted.labelIDs == [extraLabel.id])
        #expect(report.deleted.overrideIDs == [extraOverride.id])
        #expect(report.deleted.aliasSourceIdentities == [extraAlias.sourceIdentity])
        #expect(report.deleted.tombstoneAbsorbedDiveIDs == [extraTombstone.absorbedDiveID])
        #expect(report.deleted.diveComputerSerials == [extraComputer.serial])
        #expect(report.deleted.totalCount == 17)

        #expect(try await target.allDives() == [archiveDive])
        #expect(try await target.allSourceRecords().isEmpty)
        #expect(try await target.allGasSupplies().isEmpty)
        #expect(try await target.allTransmitters().isEmpty)
        #expect(try await target.allPressureGaps().isEmpty)
        #expect(try await target.allDiveDerivations().isEmpty)
        #expect(try await target.allEquipmentConfigurations().isEmpty)
        #expect(try await target.allWeightChecks().isEmpty)
        #expect(try await target.allDiveSites().isEmpty)
        #expect(try await target.allPeople().isEmpty)
        #expect(try await target.allOperators().isEmpty)
        #expect(try await target.allTrips().isEmpty)
        #expect(try await target.allLabels().isEmpty)
        #expect(try await target.allOverrides().isEmpty)
        #expect(try await target.allAliases().isEmpty)
        #expect(try await target.allTombstones().isEmpty)
        #expect(try await target.allDiveComputers().isEmpty)
    }
}
