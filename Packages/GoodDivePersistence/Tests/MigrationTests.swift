#if canImport(SwiftData)
import Foundation
import SwiftData
import Testing
import GoodDiveDomain
@testable import GoodDivePersistence

@Suite("SwiftData v1 schema migration")
struct MigrationTests {
    private func makeTempDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("gooddive-migration-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test("a store written with the v1 schema reopens through the migration plan with data intact")
    func v1StoreMigratesForwardWithDataIntact() async throws {
        let directory = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let storeURL = directory.appendingPathComponent("GoodDive.store")

        let schema = Schema(versionedSchema: GoodDiveSchemaV1.self)
        let diveID = UUID(uuidString: "11111111-1111-1111-1111-111111111111")!
        let siteID = UUID(uuidString: "22222222-2222-2222-2222-222222222222")!
        let reference = Date(timeIntervalSince1970: 1_800_000_000)

        // Build a v1 store at test time (no checked-in sqlite), without a
        // migration plan, then close it.
        try await writeV1Store(
            schema: schema,
            storeURL: storeURL,
            diveID: diveID,
            siteID: siteID,
            reference: reference
        )

        // Reopen with the current schema + migration plan.
        let localConfig = ModelConfiguration(
            "GoodDive",
            schema: schema,
            url: storeURL,
            cloudKitDatabase: .none
        )
        let migratedContainer = try ModelContainer(
            for: schema,
            migrationPlan: GoodDiveMigrationPlan.self,
            configurations: [localConfig]
        )
        let store = SwiftDataGoodDiveStore(container: migratedContainer)
        let reloadedDive = try await store.dive(id: diveID)
        #expect(reloadedDive?.name == "Migrated dive")
        #expect(reloadedDive?.diveSiteID == siteID)
        #expect(try await store.diveSite(id: siteID)?.name == "Site")
        #expect(try await store.settings()?.teamSize == 2)
    }

    private func writeV1Store(
        schema: Schema,
        storeURL: URL,
        diveID: UUID,
        siteID: UUID,
        reference: Date
    ) async throws {
        let v1Config = ModelConfiguration(
            "GoodDive",
            schema: schema,
            url: storeURL,
            cloudKitDatabase: .none
        )
        let v1Container = try ModelContainer(
            for: schema,
            configurations: [v1Config]
        )
        let store = SwiftDataGoodDiveStore(container: v1Container)
        try await store.saveDiveSite(DiveSite(id: siteID, createdAt: reference, name: "Site"))
        try await store.saveDive(
            Dive(
                id: diveID,
                createdAt: reference,
                startDateTime: LocalDateTime(storedWallClock: reference),
                name: "Migrated dive",
                diveSiteID: siteID
            )
        )
        try await store.saveSettings(AppSettings())
    }
}
#endif
