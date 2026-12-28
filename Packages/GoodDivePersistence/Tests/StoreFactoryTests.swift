#if canImport(SwiftData)
import Foundation
import Testing
import GoodDiveDomain
@testable import GoodDivePersistence

@Suite("App store factory fallback chain")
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

        let resolved = GoodDiveStoreFactory.make(
            cloudKitCapable: false,
            containerIdentifier: "iCloud.com.gooddive.test",
            storeURL: url
        )
        #expect(!resolved.usesCloudKit)
        try await resolved.store.saveDive(
            Dive(id: diveID, createdAt: reference, startDateTime: LocalDateTime(storedWallClock: reference), name: "Local fallback")
        )

        // Reopening the same on-disk URL sees the data: the local fallback is
        // a real persistent store, not the in-memory store.
        let reopened = try SwiftDataGoodDiveStore.local(url: url)
        #expect(try await reopened.dive(id: diveID)?.name == "Local fallback")
    }

    @Test("When the on-disk store cannot open the factory falls back to the in-memory store")
    func unopenableStoreFallsBackToInMemory() async throws {
        let unwritableURL = URL(fileURLWithPath: "/dev/null/gooddive/GoodDive.store")
        let resolved = GoodDiveStoreFactory.make(
            cloudKitCapable: false,
            containerIdentifier: "iCloud.com.gooddive.test",
            storeURL: unwritableURL
        )
        #expect(!resolved.usesCloudKit)
        let diveID = UUID()
        try await resolved.store.saveDive(
            Dive(id: diveID, createdAt: Date(timeIntervalSince1970: 1_800_000_000), name: "In memory")
        )
        #expect(try await resolved.store.dive(id: diveID)?.name == "In memory")
    }
}
#endif
