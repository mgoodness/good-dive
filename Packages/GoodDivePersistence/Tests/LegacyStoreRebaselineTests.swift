#if canImport(SwiftData)
import Foundation
import Testing
import GoodDiveDomain
@testable import GoodDivePersistence

/// Acceptance tests for the one-time archive rebaseline (#112; ADR-0019).
///
/// Every test opens the checked-in `Fixtures/Migration/LegacyV1Store.store`, a
/// store written by a build from before the Teammate → Person rename. A store
/// built in-process by today's model classes would carry today's model hashes
/// and so prove nothing about a real upgrade — that false green is what shipped
/// the empty-logbook bug this suite exists to catch.
@Suite("Legacy store rebaseline")
struct LegacyStoreRebaselineTests {
    /// IDs and bytes the fixture was written with (see `Fixtures/Migration/README.md`).
    private let siteID = UUID(uuidString: "AAAAAAAA-0000-4000-8000-000000000001")!
    private let personID = UUID(uuidString: "AAAAAAAA-0000-4000-8000-000000000002")!
    private let trainingLabelID = UUID(uuidString: "AAAAAAAA-0000-4000-8000-000000000003")!
    private let caveLabelID = UUID(uuidString: "AAAAAAAA-0000-4000-8000-000000000004")!
    private let reference = Date(timeIntervalSince1970: 1_700_000_000)
    private let serial = DiveComputerSerial("LEGACY-0001")

    // MARK: - Rebaseline

    @Test("a store written before the rename is rebuilt through the archive with every row intact")
    func legacyStoreRebuildsThroughTheArchive() async throws {
        let directory = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let storeURL = try copyFixture(into: directory)

        let setup = await GoodDiveStoreFactory.make(
            cloudKitCapable: false,
            containerIdentifier: "iCloud.com.gooddive.test",
            storeURL: storeURL
        )
        guard case .ready(let store, let usesCloudKit) = setup else {
            Issue.record("the legacy store must open through the rebaseline, got \(setup)")
            return
        }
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
        #expect(record.rawPNF == Data((0 ..< 900).map { UInt8($0 % 251) }))
        #expect(record.sampleIntervalMilliseconds == 10_000)
        #expect(record.modelCode == 13)
        let chunks = try await store.sampleChunks(sourceRecordID: record.id)
        #expect(chunks.map(\.payload) == (0 ..< 3).map { Data([UInt8($0), 0x0A, 0x0B, 0x0C]) })
    }

    @Test("the old store is kept aside as one timestamped backup and no archive is left behind")
    func rebuildKeepsOneBackupAndNoArchive() async throws {
        let directory = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let storeURL = try copyFixture(into: directory)

        let expectedBackup = try Data(contentsOf: storeURL)

        _ = await GoodDiveStoreFactory.make(
            cloudKitCapable: false,
            containerIdentifier: "iCloud.com.gooddive.test",
            storeURL: storeURL
        )

        let names = try directoryContents(directory)
        let backups = names.filter { $0.contains("pre-rebaseline") && $0.hasSuffix(".store") }
        #expect(backups.count == 1)
        #expect(!names.contains { $0.hasSuffix(".zip") })
        #expect(names.contains("GoodDive.store"))

        // The backup is the untouched pre-rename store byte for byte, and still
        // readable by the migration-only schema: the one-launch safety net can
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

        _ = await GoodDiveStoreFactory.make(
            cloudKitCapable: false,
            containerIdentifier: "iCloud.com.gooddive.test",
            storeURL: storeURL
        )
        let backupsAfterFirstLaunch = try directoryContents(directory)
            .filter { $0.contains("pre-rebaseline") && $0.hasSuffix(".store") }
        #expect(backupsAfterFirstLaunch.count == 1)

        // A store stamped with the current model hashes opens with the clean
        // schema alone: the rebuilt store carries today's dump, not v1's.
        let reopened = try SwiftDataGoodDiveStore.local(url: storeURL)
        #expect(try await reopened.allDives().count == 2)

        let second = await GoodDiveStoreFactory.make(
            cloudKitCapable: false,
            containerIdentifier: "iCloud.com.gooddive.test",
            storeURL: storeURL
        )
        guard case .ready(let store, _) = second else {
            Issue.record("the rebuilt store must reopen, got \(second)")
            return
        }
        #expect(try await store.allDives().count == 2)
        #expect(try await store.allPeople().count == 1)
        let names = try directoryContents(directory)
        #expect(
            names.filter { $0.contains("pre-rebaseline") && $0.hasSuffix(".store") }
                == backupsAfterFirstLaunch
        )
        #expect(!names.contains { $0.hasSuffix(".zip") })
    }

    // MARK: - Failure and fresh store

    @Test("a store that genuinely cannot be opened reports unavailable and is left untouched")
    func unopenableStoreIsReportedAndLeftAlone() async throws {
        let directory = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let storeURL = directory.appendingPathComponent("GoodDive.store")
        let garbage = Data(repeating: 0x42, count: 4_096)
        try garbage.write(to: storeURL)

        let setup = await GoodDiveStoreFactory.make(
            cloudKitCapable: false,
            containerIdentifier: "iCloud.com.gooddive.test",
            storeURL: storeURL
        )
        guard case .unavailable(let reason) = setup else {
            Issue.record("an unopenable store must report unavailable, got \(setup)")
            return
        }
        #expect(!reason.isEmpty)
        // No substitute store, no backup and no write: the file is exactly as
        // it was, so a later launch can still recover it.
        #expect(try Data(contentsOf: storeURL) == garbage)
        #expect(try directoryContents(directory).filter { $0.contains("pre-rebaseline") }.isEmpty)
        #expect(try directoryContents(directory) == ["GoodDive.store"])
    }

    @Test("a fresh store opens with the current schema and needs no rebuild")
    func freshStoreOpensWithTheCurrentSchema() async throws {
        let directory = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let storeURL = directory.appendingPathComponent("GoodDive.store")
        let diveID = UUID(uuidString: "44444444-4444-4444-4444-444444444444")!

        let setup = await GoodDiveStoreFactory.make(
            cloudKitCapable: false,
            containerIdentifier: "iCloud.com.gooddive.test",
            storeURL: storeURL
        )
        guard case .ready(let store, _) = setup else {
            Issue.record("a fresh store must open, got \(setup)")
            return
        }
        try await store.saveDive(
            Dive(id: diveID, createdAt: reference, name: "Fresh dive")
        )

        #expect(try await SwiftDataGoodDiveStore.local(url: storeURL).dive(id: diveID)?.name == "Fresh dive")
        #expect(try directoryContents(directory).filter { $0.contains("pre-rebaseline") }.isEmpty)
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

    private enum FixtureError: Error {
        case missingFixturesDirectory
    }
}
#endif
