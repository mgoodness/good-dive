#if canImport(SwiftData)
    import Foundation
    import SwiftData
    import Testing
    import GoodDiveDomain
    @testable import GoodDivePersistence

    @Suite("Persistence configuration and local store factory")
    struct ConfigurationTests {
        @Test("in-memory, local and CloudKit configurations are constructed without CloudKit in tests")
        func configurationFactories() throws {
            let inMemory = GoodDivePersistenceConfiguration.inMemory()
            #expect(inMemory.isStoredInMemoryOnly)
            #expect(inMemory.schema != nil)

            let url = FileManager.default.temporaryDirectory.appendingPathComponent(
                "gooddive-\(UUID().uuidString).store")
            let local = GoodDivePersistenceConfiguration.local(url: url)
            #expect(!local.isStoredInMemoryOnly)
            #expect(local.url == url)

            let cloud = GoodDivePersistenceConfiguration.cloudKit(containerIdentifier: "iCloud.com.gooddive.test")
            #expect(!cloud.isStoredInMemoryOnly)

            let cloudWithURL = GoodDivePersistenceConfiguration.cloudKit(
                containerIdentifier: "iCloud.com.gooddive.test",
                url: url
            )
            #expect(cloudWithURL.url == url)
        }

        @Test("local store factory persists data across container reopens")
        func localStorePersistsAcrossReopen() async throws {
            let directory = FileManager.default.temporaryDirectory
                .appendingPathComponent("gooddive-local-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: directory) }
            let url = directory.appendingPathComponent("GoodDive.store")
            let diveID = UUID(uuidString: "33333333-3333-3333-3333-333333333333")!
            let reference = Date(timeIntervalSince1970: 1_800_000_000)

            try await saveDive(url: url, diveID: diveID, reference: reference)
            let reopened = try SwiftDataGoodDiveStore.local(url: url)
            #expect(try await reopened.dive(id: diveID)?.name == "Persisted")
        }

        private func saveDive(url: URL, diveID: UUID, reference: Date) async throws {
            let store = try SwiftDataGoodDiveStore.local(url: url)
            try await store.saveDive(
                Dive(
                    id: diveID, createdAt: reference, startDateTime: LocalDateTime(storedWallClock: reference),
                    name: "Persisted")
            )
        }
    }
#endif
