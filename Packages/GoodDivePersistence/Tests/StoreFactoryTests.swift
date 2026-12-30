#if canImport(SwiftData)
    import CoreData
    import Foundation
    import SwiftData
    import Testing
    import GoodDiveDomain
    @testable import GoodDivePersistence

    @Suite("App store factory")
    struct StoreFactoryTests {
        @Test("Without the CloudKit entitlement the factory opens the local on-disk store")
        func unentitledChoiceUsesLocalStore() async throws {
            let directory = FileManager.default.temporaryDirectory
                .appendingPathComponent("gooddive-factory-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: directory) }
            let url = directory.appendingPathComponent("GoodDive.store")
            let diveID = UUID(uuidString: "44444444-4444-4444-4444-444444444444")!
            let reference = Date(timeIntervalSince1970: 1_800_000_000)

            let resolved = await GoodDiveStoreFactory.make(
                cloudKitCapable: false,
                containerIdentifier: "iCloud.com.gooddive.test",
                storeURL: url
            )
            guard case .ready(let store, let usesCloudKit) = resolved else {
                Issue.record("the local store must open, got \(resolved)")
                return
            }
            #expect(!usesCloudKit)
            try await store.saveDive(
                Dive(
                    id: diveID,
                    createdAt: reference,
                    startDateTime: LocalDateTime(storedWallClock: reference),
                    name: "Local fallback"
                )
            )

            // Reopening the same on-disk URL sees the data: the local store is a
            // real persistent store, not the in-memory one.
            let reopened = try SwiftDataGoodDiveStore.local(url: url)
            #expect(try await reopened.dive(id: diveID)?.name == "Local fallback")
        }

        @Test("A fresh logbook opens with the current schema and is stamped with its version")
        func freshStoreOpensStampedWithCurrentVersion() async throws {
            let directory = FileManager.default.temporaryDirectory
                .appendingPathComponent("gooddive-fresh-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: directory) }
            let storeURL = directory.appendingPathComponent("GoodDive.store")
            let diveID = UUID(uuidString: "55555555-5555-4444-8888-555555555555")!
            let reference = Date(timeIntervalSince1970: 1_800_000_000)

            let resolved = await GoodDiveStoreFactory.make(
                cloudKitCapable: false,
                containerIdentifier: "iCloud.com.gooddive.test",
                storeURL: storeURL
            )
            guard case .ready(let store, _) = resolved else {
                Issue.record("a fresh logbook must open, got \(resolved)")
                return
            }
            try await store.saveDive(Dive(id: diveID, createdAt: reference, name: "Fresh dive"))

            #expect(
                try await SwiftDataGoodDiveStore.local(url: storeURL).dive(id: diveID)?.name
                    == "Fresh dive"
            )
            #expect(try versionIdentifiers(at: storeURL) == ["2.0.0"])
            // Nothing was kept aside and nothing was rebuilt: a fresh logbook opens
            // with the current schema alone.
            #expect(!(try directoryContents(directory)).contains { $0.contains("backup") || $0.hasSuffix(".zip") })
        }

        @Test("An unopenable logbook is reported as unavailable, never replaced by an in-memory store")
        func unopenableStoreReportsUnavailable() async throws {
            // A directory where the store file belongs cannot be opened as a store,
            // and no substitute may open in its place.
            let directory = FileManager.default.temporaryDirectory
                .appendingPathComponent("gooddive-unopenable-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: directory) }
            let storeURL = directory.appendingPathComponent("GoodDive.store")
            try FileManager.default.createDirectory(at: storeURL, withIntermediateDirectories: true)

            let resolved = await GoodDiveStoreFactory.make(
                cloudKitCapable: false,
                containerIdentifier: "iCloud.com.gooddive.test",
                storeURL: storeURL
            )
            guard case .unavailable(let reason) = resolved else {
                Issue.record("an unopenable logbook must report unavailable, got \(resolved)")
                return
            }
            #expect(!reason.isEmpty)
        }

        @Test("A logbook whose contents cannot be read is reported unavailable and left untouched")
        func unreadableLogbookIsReportedAndLeftAlone() async throws {
            let directory = FileManager.default.temporaryDirectory
                .appendingPathComponent("gooddive-unreadable-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: directory) }
            let storeURL = directory.appendingPathComponent("GoodDive.store")
            let garbage = Data(repeating: 0x42, count: 4_096)
            try garbage.write(to: storeURL)

            let resolved = await GoodDiveStoreFactory.make(
                cloudKitCapable: false,
                containerIdentifier: "iCloud.com.gooddive.test",
                storeURL: storeURL
            )
            guard case .unavailable(let reason) = resolved else {
                Issue.record("an unreadable logbook must report unavailable, got \(resolved)")
                return
            }
            #expect(reason.contains("could not be read"))
            // No substitute store, no backup and no write: the file is exactly as
            // it was, so a later launch can still recover it.
            #expect(try Data(contentsOf: storeURL) == garbage)
            #expect(try directoryContents(directory) == ["GoodDive.store"])
        }

        @Test("Another app's store is refused rather than opened as an empty logbook")
        func foreignStoreIsRefusedAndLeftUntouched() async throws {
            let directory = FileManager.default.temporaryDirectory
                .appendingPathComponent("gooddive-foreign-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: directory) }
            let storeURL = directory.appendingPathComponent("GoodDive.store")
            try writeForeignStore(at: storeURL)
            let before = try directoryContents(directory).filter { $0.hasPrefix("GoodDive.store") }

            let resolved = await GoodDiveStoreFactory.make(
                cloudKitCapable: false,
                containerIdentifier: "iCloud.com.gooddive.test",
                storeURL: storeURL
            )
            guard case .unavailable(let reason) = resolved else {
                Issue.record("another app's store must be refused, got \(resolved)")
                return
            }
            #expect(reason.contains("not a Good Dive logbook"))
            // Opening it would write into data this app does not own and then look
            // like an empty logbook. Refusing leaves it to its owner: the row is
            // still readable through the schema that wrote it, and no backup, no
            // archive and no substitute store appeared beside it.
            #expect(try foreignRows(at: storeURL).map(\.title) == ["Someone else's note"])
            #expect(try directoryContents(directory).filter { $0.hasPrefix("GoodDive.store") } == before)
        }

        // MARK: - Helpers

        /// Writes a store belonging to a different app: one entity this schema
        /// does not declare. Opening it with the current schema would not fail —
        /// it would drop the foreign entity and show an empty logbook.
        private func writeForeignStore(at storeURL: URL) throws {
            let schema = Schema([ForeignStoreRecord.self])
            let configuration = ModelConfiguration("Foreign", schema: schema, url: storeURL)
            let container = try ModelContainer(for: schema, configurations: [configuration])
            let context = ModelContext(container)
            let row = ForeignStoreRecord()
            row.title = "Someone else's note"
            context.insert(row)
            try context.save()
        }

        private func foreignRows(at storeURL: URL) throws -> [ForeignStoreRecord] {
            let schema = Schema([ForeignStoreRecord.self])
            let configuration = ModelConfiguration("Foreign", schema: schema, url: storeURL)
            let container = try ModelContainer(for: schema, configurations: [configuration])
            return try ModelContext(container).fetch(FetchDescriptor<ForeignStoreRecord>())
        }

        private func directoryContents(_ directory: URL) throws -> [String] {
            try FileManager.default.contentsOfDirectory(atPath: directory.path).sorted()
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

    /// A model from "another app", used only to write a store this schema must
    /// refuse.
    @Model
    final class ForeignStoreRecord {
        var id: UUID = UUID()
        var title: String = ""

        init() {}
    }
#endif
