#if canImport(SwiftData)
    import Foundation
    import SwiftData

    // Frozen historical models (SPEC §3; ADR-0011, ADR-0019).
    //
    // These definitions exist only so the migration-only superset
    // (`GoodDiveMigrationSchema`) can read a store written before Teammate became
    // Person: SwiftData cannot rename an entity, so the historical name has to stay
    // addressable. The current schema (`GoodDiveSchemaV2`) and every store read and
    // write use `PersonEntity`. `GoodDiveMigrationSchema` and `StoreRebaseline` are
    // the only readers of this file, and nothing may edit it — its model hash is
    // what lets a real pre-rename store open. Delete it with the migration-only
    // schema once every device has passed through one launch (#112).

    /// A v1 store's reusable people record, still named for the Teammate role.
    @Model
    final class TeammateEntity {
        var id: UUID = UUID()
        var createdAt: Date = Date(timeIntervalSince1970: 0)
        var name: String = ""
        var notes: String?
        var schemaVersion: Int = 1

        init() {}
    }
#endif
