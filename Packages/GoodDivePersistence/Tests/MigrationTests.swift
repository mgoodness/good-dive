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
        let currentSchema = Schema(versionedSchema: GoodDiveSchemaV2.self)
        let localConfig = ModelConfiguration(
            "GoodDive",
            schema: currentSchema,
            url: storeURL,
            cloudKitDatabase: .none
        )
        let migratedContainer = try ModelContainer(
            for: currentSchema,
            migrationPlan: GoodDiveMigrationPlan.self,
            configurations: [localConfig]
        )
        let store = SwiftDataGoodDiveStore(container: migratedContainer)
        let reloadedDive = try await store.dive(id: diveID)
        #expect(reloadedDive?.name == "Migrated dive")
        #expect(reloadedDive?.diveSiteID == siteID)
        // The Operator override is a new additive attribute, so a store that
        // predates it reopens with it unset (ADR-0011).
        #expect(reloadedDive?.operatorOverrideID == nil)
        #expect(reloadedDive?.tripID == nil)
        #expect(try await store.diveSite(id: siteID)?.name == "Site")
        #expect(try await store.settings()?.teamSize == 2)
    }

    @Test("a v1 store's teammates and their dive links migrate forward as people")
    func v1TeammatesMigrateToPeople() async throws {
        let directory = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let storeURL = directory.appendingPathComponent("GoodDive.store")

        let diveID = UUID(uuidString: "33333333-3333-3333-3333-333333333333")!
        let personID = UUID(uuidString: "44444444-4444-4444-4444-444444444444")!
        let reference = Date(timeIntervalSince1970: 1_800_000_000)

        // A v1 store holds TeammateEntity rows; the dive references one by ID in
        // its teammateIDs JSON column, exactly as the v1 store wrote it.
        let v1Schema = Schema(versionedSchema: GoodDiveSchemaV1.self)
        let v1Config = ModelConfiguration(
            "GoodDive",
            schema: v1Schema,
            url: storeURL,
            cloudKitDatabase: .none
        )
        let v1Container = try ModelContainer(for: v1Schema, configurations: [v1Config])
        let v1Context = ModelContext(v1Container)
        let teammateRow = TeammateEntity()
        teammateRow.id = personID
        teammateRow.createdAt = reference
        teammateRow.name = "Sam"
        teammateRow.notes = "GUE-F"
        teammateRow.schemaVersion = 1
        v1Context.insert(teammateRow)
        let diveRow = DiveRecord()
        diveRow.id = diveID
        diveRow.createdAt = reference
        diveRow.startTime = reference
        diveRow.teammateIDsData = encodeJSON([personID])
        diveRow.schemaVersion = 1
        v1Context.insert(diveRow)
        try v1Context.save()

        // Reopen through the current schema and migration plan.
        let v2Schema = Schema(versionedSchema: GoodDiveSchemaV2.self)
        let config = ModelConfiguration(
            "GoodDive",
            schema: v2Schema,
            url: storeURL,
            cloudKitDatabase: .none
        )
        let migratedContainer = try ModelContainer(
            for: v2Schema,
            migrationPlan: GoodDiveMigrationPlan.self,
            configurations: [config]
        )
        let store = SwiftDataGoodDiveStore(container: migratedContainer)

        let people = try await store.allPeople()
        #expect(people.count == 1)
        #expect(people.first?.id == personID)
        #expect(people.first?.name == "Sam")
        #expect(people.first?.notes == "GUE-F")
        #expect(try await store.person(id: personID)?.name == "Sam")
        #expect(try await store.dive(id: diveID)?.teammateIDs == [personID])
    }

    @Test("a Dive Operator override and Trip link survive reopening through the migration plan")
    func operatorOverrideSurvivesReopen() async throws {
        let directory = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let storeURL = directory.appendingPathComponent("GoodDive.store")

        let diveID = UUID(uuidString: "55555555-5555-5555-5555-555555555555")!
        let operatorID = UUID(uuidString: "66666666-6666-6666-6666-666666666666")!
        let tripID = UUID(uuidString: "77777777-7777-7777-7777-777777777777")!
        let reference = Date(timeIntervalSince1970: 1_800_000_000)

        let schema = Schema(versionedSchema: GoodDiveSchemaV2.self)
        let config = ModelConfiguration(
            "GoodDive",
            schema: schema,
            url: storeURL,
            cloudKitDatabase: .none
        )
        do {
            let container = try ModelContainer(for: schema, configurations: [config])
            let store = SwiftDataGoodDiveStore(container: container)
            try await store.saveOperator(Operator(id: operatorID, createdAt: reference, name: "Shop"))
            try await store.saveTrip(Trip(
                id: tripID,
                createdAt: reference,
                name: "Baja 2026",
                operatorID: operatorID
            ))
            try await store.saveDive(Dive(
                id: diveID,
                createdAt: reference,
                tripID: tripID,
                operatorOverrideID: operatorID
            ))
        }

        let reopenedConfig = ModelConfiguration(
            "GoodDive",
            schema: schema,
            url: storeURL,
            cloudKitDatabase: .none
        )
        let container = try ModelContainer(
            for: schema,
            migrationPlan: GoodDiveMigrationPlan.self,
            configurations: [reopenedConfig]
        )
        let store = SwiftDataGoodDiveStore(container: container)
        #expect(try await store.dive(id: diveID)?.operatorOverrideID == operatorID)
        #expect(try await store.dive(id: diveID)?.tripID == tripID)
        #expect(try await store.trip(id: tripID)?.operatorID == operatorID)
        #expect(try await store.dives(matching: DiveQuery(operatorID: operatorID)).map(\.id) == [diveID])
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
