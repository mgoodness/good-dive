#if canImport(SwiftData)
    import CoreData
    import Foundation
    import Testing
    import GoodDiveDomain
    @testable import GoodDivePersistence

    /// Acceptance tests for the one-time archive rebaseline (#112; ADR-0019).
    ///
    /// Every test here opens the checked-in `Fixtures/Migration/LegacyV1Store.store`,
    /// a store written by a build from before the Teammate → Person rename (see its
    /// README for provenance). A store built in-process by today's model classes
    /// would carry today's model hashes and so prove nothing about a real upgrade —
    /// that false green is what shipped the empty-logbook bug this suite exists to
    /// catch.
    ///
    /// The clock is injected: backup names and archive stamps come from `now`, never
    /// from the wall clock.
    @Suite("Legacy store rebaseline")
    struct LegacyStoreRebaselineTests {
        /// IDs and bytes the fixture was written with (see `Fixtures/Migration/README.md`).
        private let siteID = UUID(uuidString: "AAAAAAAA-0000-4000-8000-000000000001")!
        private let personID = UUID(uuidString: "AAAAAAAA-0000-4000-8000-000000000002")!
        private let trainingLabelID = UUID(uuidString: "AAAAAAAA-0000-4000-8000-000000000003")!
        private let caveLabelID = UUID(uuidString: "AAAAAAAA-0000-4000-8000-000000000004")!
        private let reference = Date(timeIntervalSince1970: 1_700_000_000)
        private let now = Date(timeIntervalSince1970: 1_800_000_000)
        private let serial = DiveComputerSerial("LEGACY-0001")

        // MARK: - Rebaseline

        @Test("a store written before the rename is rebuilt through the archive with every row intact")
        func legacyStoreRebuildsThroughTheArchive() async throws {
            let directory = try makeTempDirectory()
            defer { try? FileManager.default.removeItem(at: directory) }
            let storeURL = try copyFixture(into: directory)

            let (store, usesCloudKit) = try ready(await makeSetup(storeURL))
            #expect(!usesCloudKit)

            // Dives and their effective data.
            let dives = try await store.allDives()
            #expect(dives.compactMap(\.name).sorted() == ["Legacy Dive 1", "Legacy Dive 2"])
            let dive1 = try #require(dives.first { $0.name == "Legacy Dive 1" })
            #expect(dive1.notes == "First legacy dive")
            #expect(dive1.waterType == .salt)
            #expect(dive1.entry == .boat)
            #expect(dive1.startDateTime == LocalDateTime(storedWallClock: reference))

            // The Teammate row is a Person with its ID, so the Dive link still
            // resolves without rewriting any Dive.
            let person = try await store.person(id: personID)
            #expect(person?.name == "Legacy Person")
            #expect(person?.notes == "Buddy")
            #expect(person?.createdAt == reference)
            #expect(try await store.allPeople().count == 1)
            #expect(dive1.teammateIDs == [personID])
            #expect(try await store.person(id: try #require(dive1.teammateIDs.first)) != nil)

            // The second dive carries links of its own, and loses none of them: a
            // rebuild that only preserved the first row would pass every assertion
            // above.
            let dive2 = try #require(dives.first { $0.name == "Legacy Dive 2" })
            #expect(dive2.notes == nil)
            #expect(dive2.teammateIDs == [personID])
            #expect(dive2.diveSiteID == siteID)
            #expect(Set(dive2.labelIDs) == Set([trainingLabelID, caveLabelID]))

            // Labels, site and dive computer registry.
            #expect(try await store.allLabels().map(\.name).sorted() == ["Cave", "Training"])
            #expect(dive1.labelIDs == [trainingLabelID])
            #expect(dive1.diveSiteID == siteID)
            #expect(try await store.diveSite(id: siteID)?.name == "Legacy Site")
            let computer = try await store.diveComputer(serial: serial)
            #expect(computer?.name == "Legacy Computer")
            #expect(computer?.model == "Peregrine TX")
            #expect(try await store.allDiveComputers().count == 1)

            // Settings survive the rebuild.
            let settings = try await store.settings()
            #expect(settings?.teamSize == 2)
            #expect(settings?.displayUnitSystem == .imperial)

            // Source records, raw PNF bytes and sample chunks survive byte for byte,
            // so the rebuilt Dive keeps its derived readings.
            let records = try await store.allSourceRecords()
            let record = try #require(records.first)
            #expect(records.count == 1)
            #expect(record.rawPNF == Data((0..<900).map { UInt8($0 % 251) }))
            #expect(record.sampleIntervalMilliseconds == 10_000)
            #expect(record.modelCode == 13)
            let chunks = try await store.sampleChunks(sourceRecordID: record.id)
            #expect(chunks.map(\.payload) == (0..<3).map { Data([UInt8($0), 0x0A, 0x0B, 0x0C]) })

            // The rebuilt store is stamped with the current schema version.
            #expect(try versionIdentifiers(at: storeURL) == ["2.0.0"])
        }

        @Test("the old store is kept aside as one timestamped backup and no archive is left behind")
        func rebuildKeepsOneBackupAndNoArchive() async throws {
            let directory = try makeTempDirectory()
            defer { try? FileManager.default.removeItem(at: directory) }
            let storeURL = try copyFixture(into: directory)
            #expect(try versionIdentifiers(at: storeURL) == ["1.0.0"])

            let expectedBackup = try Data(contentsOf: storeURL)

            _ = await makeSetup(storeURL)

            let names = try directoryContents(directory)
            let backups = try backupNames(in: directory)
            #expect(backups.count == 1)
            #expect(!names.contains { $0.hasSuffix(".zip") })
            #expect(names.contains("GoodDive.store"))

            // The backup is the untouched pre-rename store byte for byte, and still
            // readable by the migration-only schema: the safety net can
            // be restored by hand.
            let backupURL = directory.appendingPathComponent(try #require(backups.first))
            #expect(try Data(contentsOf: backupURL) == expectedBackup)
            #expect(StoreRebaseline.state(of: backupURL) == .preRename)
        }

        @Test("a second launch on a rebuilt store is a no-op")
        func secondLaunchIsANoOp() async throws {
            let directory = try makeTempDirectory()
            defer { try? FileManager.default.removeItem(at: directory) }
            let storeURL = try copyFixture(into: directory)

            _ = await makeSetup(storeURL)
            let backupsAfterFirstLaunch = try backupNames(in: directory)
            #expect(backupsAfterFirstLaunch.count == 1)

            // A store stamped with the current model hashes opens with the clean
            // schema alone: the rebuilt store carries today's model, not v1's.
            let reopened = try SwiftDataGoodDiveStore.local(url: storeURL)
            #expect(try await reopened.allDives().count == 2)

            let (store, _) = try ready(await makeSetup(storeURL))
            #expect(try await store.allDives().count == 2)
            #expect(try await store.allPeople().count == 1)
            #expect(try backupNames(in: directory) == backupsAfterFirstLaunch)
            #expect(!(try directoryContents(directory).contains { $0.hasSuffix(".zip") }))
        }

        // MARK: - Failure and fresh store

        @Test("a store that genuinely cannot be opened reports unavailable and is left untouched")
        func unopenableStoreIsReportedAndLeftAlone() async throws {
            let directory = try makeTempDirectory()
            defer { try? FileManager.default.removeItem(at: directory) }
            let storeURL = directory.appendingPathComponent("GoodDive.store")
            let garbage = Data(repeating: 0x42, count: 4_096)
            try garbage.write(to: storeURL)

            // Unreadable metadata is its own state, not "some other store": the
            // open path must refuse rather than let the current schema infer an
            // empty person table over a file it cannot account for.
            #expect(StoreRebaseline.state(of: storeURL) == .unknown)

            let reason = try unavailable(await makeSetup(storeURL))
            #expect(reason.contains("could not be read"))
            // No substitute store, no backup and no write: the file is exactly as
            // it was, so a later launch can still recover it.
            #expect(try Data(contentsOf: storeURL) == garbage)
            #expect(try backupNames(in: directory).isEmpty)
            #expect(try directoryContents(directory) == ["GoodDive.store"])
        }

        @Test("a fresh store opens with the current schema and needs no rebuild")
        func freshStoreOpensWithTheCurrentSchema() async throws {
            let directory = try makeTempDirectory()
            defer { try? FileManager.default.removeItem(at: directory) }
            let storeURL = directory.appendingPathComponent("GoodDive.store")
            let diveID = UUID(uuidString: "44444444-4444-4444-4444-444444444444")!

            let (store, _) = try ready(await makeSetup(storeURL))
            try await store.saveDive(Dive(id: diveID, createdAt: reference, name: "Fresh dive"))

            #expect(
                try await SwiftDataGoodDiveStore.local(url: storeURL).dive(id: diveID)?.name
                    == "Fresh dive"
            )
            #expect(try versionIdentifiers(at: storeURL) == ["2.0.0"])
            #expect(try backupNames(in: directory).isEmpty)
        }

        @Test("the checked-in fixture is still a store this build treats as pre-rename")
        func fixtureIsStillPreRename() async throws {
            let directory = try makeTempDirectory()
            defer { try? FileManager.default.removeItem(at: directory) }
            let storeURL = try copyFixture(into: directory)

            // The fixture's whole value is that it carries a `TeammateEntity` the
            // current schema does not map. If it ever stops doing so, the rebuild
            // tests above stop exercising the rebuild.
            #expect(StoreRebaseline.state(of: storeURL) == .preRename)
        }

        // MARK: - Helpers

        private func makeSetup(_ storeURL: URL) async -> GoodDiveStoreSetup {
            await GoodDiveStoreFactory.make(
                cloudKitCapable: false,
                containerIdentifier: "iCloud.com.gooddive.test",
                storeURL: storeURL,
                now: now
            )
        }

        private func ready(
            _ setup: GoodDiveStoreSetup
        ) throws -> (store: any GoodDiveStore, usesCloudKit: Bool) {
            guard case .ready(let store, let usesCloudKit) = setup else {
                throw UnexpectedSetup(expected: "an open logbook", actual: setup)
            }
            return (store, usesCloudKit)
        }

        private func unavailable(_ setup: GoodDiveStoreSetup) throws -> String {
            guard case .unavailable(let reason) = setup else {
                throw UnexpectedSetup(expected: "an unavailable logbook", actual: setup)
            }
            return reason
        }

        private func makeTempDirectory() throws -> URL {
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("gooddive-rebaseline-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            return url
        }

        private func copyFixture(into directory: URL) throws -> URL {
            guard let fixtures = Bundle.module.url(forResource: "Fixtures", withExtension: nil) else {
                throw FixtureError.missingFixturesDirectory
            }
            let destination = directory.appendingPathComponent("GoodDive.store")
            try FileManager.default.copyItem(
                at: fixtures.appendingPathComponent("Migration/LegacyV1Store.store"),
                to: destination
            )
            return destination
        }

        private func directoryContents(_ directory: URL) throws -> [String] {
            try FileManager.default.contentsOfDirectory(atPath: directory.path).sorted()
        }

        /// The timestamped backups of an older store, not their `-wal`/`-shm`
        /// siblings.
        private func backupNames(in directory: URL) throws -> [String] {
            try directoryContents(directory).filter {
                $0.contains(StoreRebaseline.backupMarker) && $0.hasSuffix(".store")
            }
        }

        /// The schema version identifier stamped in the store's own metadata.
        private func versionIdentifiers(at storeURL: URL) throws -> [String] {
            let metadata = try NSPersistentStoreCoordinator.metadataForPersistentStore(
                type: .sqlite,
                at: storeURL
            )
            return metadata[NSStoreModelVersionIdentifiersKey] as? [String] ?? []
        }
    }

    /// The classification the factory acts on, as a pure function over the entity
    /// names a store's metadata carries. Deciding wrongly is what emptied a logbook
    /// once: `current` must never be returned for a file whose contents are unknown.
    @Suite("Store state classification")
    struct StoreStateClassificationTests {
        @Test("a store still holding the retired teammate entity is pre-rename")
        func legacyEntityMeansPreRename() {
            #expect(
                StoreRebaseline.classify(
                    entityNames: [StoreRebaseline.legacyEntityName, "DiveRecord"]
                ) == .preRename
            )
        }

        @Test("a store carrying this app's entities is current")
        func knownEntitiesMeanCurrent() {
            #expect(StoreRebaseline.classify(entityNames: ["DiveRecord", "PersonEntity"]) == .current)
        }

        @Test("a store carrying none of this app's entities is foreign, not current")
        func unknownEntitiesMeanForeign() {
            #expect(
                StoreRebaseline.classify(entityNames: ["RemindersRecord", "NoteAttachment"]) == .foreign
            )
        }

        @Test("an initialised but empty store has nothing to lose")
        func emptyEntitySetMeansCurrent() {
            #expect(StoreRebaseline.classify(entityNames: []) == .current)
        }
    }

    /// A factory result the test did not expect; thrown so the failure names both.
    private struct UnexpectedSetup: Error, CustomStringConvertible {
        let expected: String
        let actual: GoodDiveStoreSetup

        var description: String { "expected \(expected), got \(actual)" }
    }

    private enum FixtureError: Error {
        case missingFixturesDirectory
    }
#endif
