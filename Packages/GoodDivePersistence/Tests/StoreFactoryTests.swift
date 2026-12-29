#if canImport(SwiftData)
    import Foundation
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
                storeURL: url,
                now: reference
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
                storeURL: storeURL,
                now: Date(timeIntervalSince1970: 1_800_000_000)
            )
            guard case .unavailable(let reason) = resolved else {
                Issue.record("an unopenable logbook must report unavailable, got \(resolved)")
                return
            }
            #expect(!reason.isEmpty)
        }
    }
#endif
