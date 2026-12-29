#if canImport(SwiftData)
import Foundation
import SwiftData
import GoodDiveDomain

/// Frozen SwiftData schema v1 (SPEC §3; ADR-0008, ADR-0011).
///
/// Never edit this schema: it describes stores already written by shipped
/// builds. Additive optional/defaulted attributes stay on the current schema;
/// a rename or removal needs a new `VersionedSchema` and a migration stage.
public enum GoodDiveSchemaV1: VersionedSchema {
    public static var versionIdentifier: Schema.Version { Schema.Version(1, 0, 0) }

    public static var models: [any PersistentModel.Type] {
        [
            DiveRecord.self,
            SourceRecordEntity.self,
            DiveComputerEntity.self,
            SampleChunkEntity.self,
            GasSupplyEntity.self,
            TransmitterEntity.self,
            PressureGapEntity.self,
            DiveDerivationEntity.self,
            EquipmentConfigurationEntity.self,
            WeightCheckEntity.self,
            DiveSiteEntity.self,
            TeammateEntity.self,
            LabelEntity.self,
            OverrideEntity.self,
            IdentityAliasEntity.self,
            DiveTombstoneEntity.self,
            AppSettingsEntity.self,
        ]
    }
}

/// SwiftData schema v2 (SPEC §3; ADR-0019).
///
/// The one breaking change from v1: `TeammateEntity` became `PersonEntity`, so
/// a Person can hold the Teammate, Dive leader or Instructor role on a Dive.
/// Dive references are unchanged — `teammateIDsData` holds Person IDs.
///
/// Additive entities added after v1 stay on v2 (ADR-0011): `OperatorEntity`
/// (#107) and `TripEntity` (#108) are new optional root records that older
/// stores simply lack.
public enum GoodDiveSchemaV2: VersionedSchema {
    public static var versionIdentifier: Schema.Version { Schema.Version(2, 0, 0) }

    public static var models: [any PersistentModel.Type] {
        [
            DiveRecord.self,
            SourceRecordEntity.self,
            DiveComputerEntity.self,
            SampleChunkEntity.self,
            GasSupplyEntity.self,
            TransmitterEntity.self,
            PressureGapEntity.self,
            DiveDerivationEntity.self,
            EquipmentConfigurationEntity.self,
            WeightCheckEntity.self,
            DiveSiteEntity.self,
            PersonEntity.self,
            OperatorEntity.self,
            TripEntity.self,
            LabelEntity.self,
            OverrideEntity.self,
            IdentityAliasEntity.self,
            DiveTombstoneEntity.self,
            AppSettingsEntity.self,
        ]
    }
}

/// Carries detached v1 teammate rows from `willMigrate` to `didMigrate`.
private final class TeammateMigrationCarry: @unchecked Sendable {
    var rows: [LegacyTeammateRow] = []
}

/// Migration plan from the v1 schema forward. Future additive schema versions
/// append `lightweight` stages here; CloudKit evolution is additive only.
///
/// The v1 → v2 stage is `custom` because it moves rows between entities, which
/// CloudKit-backed containers cannot run: this rename must land before the
/// production CloudKit schema is fixed (ADR-0019). A store already synced to
/// production with `TeammateEntity` would need the additive alternative instead
/// — a new `PersonEntity` alongside it, migrated in a lightweight stage.
public enum GoodDiveMigrationPlan: SchemaMigrationPlan {
    public static var schemas: [any VersionedSchema.Type] {
        [GoodDiveSchemaV1.self, GoodDiveSchemaV2.self]
    }

    public static var stages: [MigrationStage] {
        [peopleReplaceTeammates]
    }

    /// v1 → v2: copy every v1 teammate row into a Person row.
    ///
    /// SwiftData has no entity rename, so the old rows are read from the v1
    /// context and reinserted under the new entity name. IDs are preserved,
    /// which keeps every Dive's `teammateIDsData` link pointing at the same
    /// person without rewriting the dive table.
    static var peopleReplaceTeammates: MigrationStage {
        let carry = TeammateMigrationCarry()
        return MigrationStage.custom(
            fromVersion: GoodDiveSchemaV1.self,
            toVersion: GoodDiveSchemaV2.self,
            willMigrate: { context in
                carry.rows = try context.fetch(FetchDescriptor<TeammateEntity>()).map {
                    LegacyTeammateRow(
                        id: $0.id,
                        createdAt: $0.createdAt,
                        name: $0.name,
                        notes: $0.notes
                    )
                }
            },
            didMigrate: { context in
                for row in carry.rows {
                    let entity = PersonEntity()
                    entity.apply(
                        Person(
                            id: row.id,
                            createdAt: row.createdAt,
                            name: row.name,
                            notes: row.notes
                        )
                    )
                    context.insert(entity)
                }
                try context.save()
                carry.rows = []
            }
        )
    }
}

/// CloudKit-specific container configuration kept in one place for the app,
/// while tests use the local/in-memory configurations below.
public enum GoodDivePersistenceConfiguration {
    /// Local in-memory configuration (tests, previews).
    public static func inMemory() -> ModelConfiguration {
        ModelConfiguration(
            "GoodDive-\(UUID().uuidString)",
            schema: Schema(versionedSchema: GoodDiveSchemaV2.self),
            isStoredInMemoryOnly: true,
            cloudKitDatabase: .none
        )
    }

    /// Local on-disk configuration with CloudKit disabled (tests, offline).
    public static func local(url: URL) -> ModelConfiguration {
        ModelConfiguration(
            "GoodDive",
            schema: Schema(versionedSchema: GoodDiveSchemaV2.self),
            url: url,
            cloudKitDatabase: .none
        )
    }

    /// Private CloudKit configuration for app builds. The app owns the
    /// container identifier and calls `SwiftDataGoodDiveStore.cloudKit(...)`.
    public static func cloudKit(
        containerIdentifier: String,
        url: URL? = nil
    ) -> ModelConfiguration {
        let schema = Schema(versionedSchema: GoodDiveSchemaV2.self)
        if let url {
            return ModelConfiguration(
                "GoodDive",
                schema: schema,
                url: url,
                cloudKitDatabase: .private(containerIdentifier)
            )
        }
        return ModelConfiguration(
            "GoodDive",
            schema: schema,
            isStoredInMemoryOnly: false,
            cloudKitDatabase: .private(containerIdentifier)
        )
    }
}
#endif
