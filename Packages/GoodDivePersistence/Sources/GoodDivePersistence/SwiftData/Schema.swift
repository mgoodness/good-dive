#if canImport(SwiftData)
import Foundation
import SwiftData

/// Versioned SwiftData schema v1 (SPEC §3; ADR-0008, ADR-0011).
///
/// Additive optional/defaulted attributes stay on v1 until a breaking change
/// requires a new `VersionedSchema` and migration stage; CloudKit evolution is
/// additive only.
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

/// Migration plan from the v1 schema forward. Future additive schema versions
/// append `lightweight` stages here; CloudKit evolution is additive only.
public enum GoodDiveMigrationPlan: SchemaMigrationPlan {
    public static var schemas: [any VersionedSchema.Type] { [GoodDiveSchemaV1.self] }
    public static var stages: [MigrationStage] { [] }
}

/// CloudKit-specific container configuration kept in one place for the app,
/// while tests use the local/in-memory configurations below.
public enum GoodDivePersistenceConfiguration {
    /// Local in-memory configuration (tests, previews).
    public static func inMemory() -> ModelConfiguration {
        ModelConfiguration(
            "GoodDive-\(UUID().uuidString)",
            schema: Schema(versionedSchema: GoodDiveSchemaV1.self),
            isStoredInMemoryOnly: true,
            cloudKitDatabase: .none
        )
    }

    /// Local on-disk configuration with CloudKit disabled (tests, offline).
    public static func local(url: URL) -> ModelConfiguration {
        ModelConfiguration(
            "GoodDive",
            schema: Schema(versionedSchema: GoodDiveSchemaV1.self),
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
        let schema = Schema(versionedSchema: GoodDiveSchemaV1.self)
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
