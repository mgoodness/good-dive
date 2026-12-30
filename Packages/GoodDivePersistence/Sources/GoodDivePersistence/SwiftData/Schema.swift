#if canImport(SwiftData)
    import Foundation
    import SwiftData
    import GoodDiveDomain

    /// The app's SwiftData schema (SPEC §3; ADR-0008, ADR-0011, ADR-0019).
    ///
    /// Additive optional/defaulted attributes and entities land here: opening a
    /// store that predates them is SwiftData's own additive inference, so they need
    /// no migration stage. The `2.0.0` identifier is the version a Person-holding
    /// store is stamped with, after `TeammateEntity` became `PersonEntity`
    /// (ADR-0019).
    ///
    /// Deliberately paired with no `SchemaMigrationPlan`: `GoodDiveSchemaV1` was
    /// never frozen, so a store written by a shipped build carries per-entity model
    /// hashes that match no schema this build can declare, and a staged manager
    /// refuses to open it ("Cannot use staged migration with an unknown model
    /// version"). The one-time archive rebaseline that carried pre-rename stores
    /// over that gap has been retired (#119); `StoreIdentity` still refuses a file
    /// this schema would only appear to open.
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
