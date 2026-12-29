#if canImport(SwiftData)
    import Foundation
    import SwiftData
    import GoodDiveDomain

    // CloudKit-compatible SwiftData models (SPEC §3; ADR-0008).
    //
    // Rules enforced by `SchemaCompatibilityTests`:
    // - every stored attribute is optional or has a default value;
    // - every relationship is optional with an explicit inverse and no `.deny` rule;
    // - no unique constraints or `.unique` attributes;
    // - enums are stored as raw values (or small JSON blobs for associated values),
    //   never as Codable enum attributes;
    // - every root record carries `schemaVersion` for additive evolution.
    //
    // Additive-compatibility rule (ADR-0011): new optional/defaulted attributes may
    // be added without bumping `goodDiveCurrentSchemaVersion` — existing rows and
    // older archives decode them with their default. A change older clients cannot
    // safely ignore (a rename, a removal, a required non-defaulted field) bumps the
    // version and is carried by an archive rebaseline; there is no
    // `SchemaMigrationPlan` stage and none should be added — ADR-0019, #112.

    @Model
    final class DiveRecord {
        var id: UUID = UUID()
        var identityKindRaw: String = DiveIdentityKind.manual.rawValue
        var sourceRecordIDsData: Data = Data()
        var createdAt: Date = Date(timeIntervalSince1970: 0)
        var startTime: Date?
        var unitSystemRaw: String = UnitSystem.metric.rawValue
        var waterTypeRaw: String?
        var name: String?
        var diveNumber: Int?
        var diveSiteID: UUID?
        var teammateIDsData: Data = Data()
        var labelIDsData: Data = Data()
        var notes: String?
        var conditionsWeather: String?
        /// Legacy free-text visibility; no longer read or written (ADR-0009). Kept so
        /// the CloudKit schema stays additive.
        var conditionsVisibility: String?
        /// JSON-encoded canonical `Depth`; additive optional attribute (no schema bump).
        var conditionsVisibilityData: Data?
        var conditionsAirTemperatureData: Data?
        var entryRaw: String?
        /// JSON-encoded `WeightCarried`; additive optional attribute (no schema bump).
        var weightCarriedData: Data?
        var equipmentConfigurationID: UUID?
        var weightCheckID: UUID?
        /// Leadership role raw value plus its Person id; additive optional
        /// attributes (no schema bump). One optional relationship, so a Dive can
        /// never hold both a Dive leader and an Instructor (ADR-0019).
        var leadershipRoleRaw: String?
        var leadershipPersonID: UUID?
        var ownRoleRaw: String?
        /// The one optional Trip link; additive optional attribute (no schema bump).
        /// Nil when the dive is not grouped.
        var tripID: UUID?
        /// The Dive's own Operator override; additive optional attribute (no schema
        /// bump). Nil means the effective Operator is inherited from the Trip.
        var operatorOverrideID: UUID?
        var logbookRevision: Int = 0
        var schemaVersion: Int = 1

        init() {}
    }

    @Model
    final class SourceRecordEntity {
        var id: UUID = UUID()
        var computerSerialRaw: String = ""
        var fingerprintRaw: Int64 = 0
        var rawPNF: Data = Data()
        var createdAt: Date = Date(timeIntervalSince1970: 0)
        var startTime: Date?
        var modelCode: Int?
        var firmwareVersion: String?
        var firmwareNumber: Int?
        var logversion: Int?
        var sampleIntervalMilliseconds: Int?
        var sourceUnitSystemRaw: String?
        var densityKilogramsPerCubicMetre: Int?
        var deviceDurationSeconds: Int?
        var deviceMaxDepthMillimetres: Int64?
        var deviceAverageDepthMillimetres: Int64?
        var diveNumber: Int?
        var sampleCount: Int = 0
        var schemaVersion: Int = 1

        @Relationship(deleteRule: .cascade, inverse: \SampleChunkEntity.sourceRecord)
        var chunks: [SampleChunkEntity]? = []

        init() {}
    }

    @Model
    final class DiveComputerEntity {
        var id: UUID = UUID()
        var serialRaw: String = ""
        var name: String?
        var model: String?
        var firmware: String?
        var lastSeen: Date?
        var schemaVersion: Int = 1

        init() {}
    }

    @Model
    final class SampleChunkEntity {
        var id: UUID = UUID()
        var sourceRecordID: UUID = UUID()
        var chunkIndex: Int = 0
        var payload: Data = Data()
        var schemaVersion: Int = 1

        var sourceRecord: SourceRecordEntity?

        init() {}
    }

    @Model
    final class GasSupplyEntity {
        var id: UUID = UUID()
        var diveID: UUID?
        var sourceRecordID: UUID?
        var roleRaw: String = GasSupplyRole.primary.rawValue
        var gasMixData: Data = Data()
        var cylinderSetData: Data = Data()
        var transmitterID: UUID?
        var createdAt: Date = Date(timeIntervalSince1970: 0)
        var schemaVersion: Int = 1

        @Relationship(deleteRule: .cascade, inverse: \PressureGapEntity.gasSupply)
        var pressureGaps: [PressureGapEntity]? = []

        init() {}
    }

    @Model
    final class TransmitterEntity {
        var id: UUID = UUID()
        var serialNumber: String = ""
        var tankSlotRaw: Int = TankSlot.t1.rawValue
        var createdAt: Date = Date(timeIntervalSince1970: 0)
        var schemaVersion: Int = 1

        init() {}
    }

    @Model
    final class PressureGapEntity {
        var id: UUID = UUID()
        var gasSupplyID: UUID = UUID()
        var sourceRecordID: UUID?
        var startSampleIndex: Int = 0
        var endSampleIndex: Int = 0
        var reasonRaw: String = PressureGapReason.aiOff.rawValue
        var schemaVersion: Int = 1

        var gasSupply: GasSupplyEntity?

        init() {}
    }

    @Model
    final class DiveDerivationEntity {
        var id: UUID = UUID()
        var kindRaw: String = DiveUndoKind.merge.rawValue
        var payload: Data = Data()
        var createdAt: Date = Date(timeIntervalSince1970: 0)
        var schemaVersion: Int = 1

        init() {}
    }

    @Model
    final class EquipmentConfigurationEntity {
        var id: UUID = UUID()
        var createdAt: Date = Date(timeIntervalSince1970: 0)
        var name: String = ""
        var cylinderSetData: Data?
        var exposureSuitData: Data?
        var rigData: Data?
        var accessoriesData: Data = Data()
        var schemaVersion: Int = 1

        init() {}
    }

    @Model
    final class WeightCheckEntity {
        var id: UUID = UUID()
        var createdAt: Date = Date(timeIntervalSince1970: 0)
        var dateTime: Date = Date(timeIntervalSince1970: 0)
        var linkedDiveID: UUID?
        var notes: String?
        var equipmentConfigurationID: UUID = UUID()
        var waterTypeRaw: String = WaterType.fresh.rawValue
        var totalWeightGrams: Int64 = 0
        var distributionData: Data = Data()
        var tankGasStateData: Data = Data()
        var outcomeData: Data = Data()
        var provenanceRaw: String = WeightCheckProvenance.userEntered.rawValue
        var isConfirmed: Bool = false
        var isPinned: Bool = false
        var isExcluded: Bool = false
        var schemaVersion: Int = 1

        init() {}
    }

    @Model
    final class DiveSiteEntity {
        var id: UUID = UUID()
        var createdAt: Date = Date(timeIntervalSince1970: 0)
        var name: String = ""
        var location: String?
        var coordinatesData: Data?
        var schemaVersion: Int = 1

        init() {}
    }

    @Model
    final class PersonEntity {
        var id: UUID = UUID()
        var createdAt: Date = Date(timeIntervalSince1970: 0)
        var name: String = ""
        var notes: String?
        var schemaVersion: Int = 1

        init() {}
    }

    @Model
    final class OperatorEntity {
        var id: UUID = UUID()
        var createdAt: Date = Date(timeIntervalSince1970: 0)
        var name: String = ""
        /// Raw value of the optional closed `OperatorType`; nil when unset.
        var typeRawValue: String?
        var location: String?
        var notes: String?
        var schemaVersion: Int = 1

        init() {}
    }

    @Model
    final class TripEntity {
        var id: UUID = UUID()
        var createdAt: Date = Date(timeIntervalSince1970: 0)
        var name: String = ""
        /// JSON-encoded canonical `LocalDate`; additive optional attributes.
        var startDayData: Data?
        var endDayData: Data?
        /// One optional Operator reference by stable id.
        var operatorID: UUID?
        var location: String?
        var notes: String?
        var schemaVersion: Int = 1

        init() {}
    }

    @Model
    final class LabelEntity {
        var id: UUID = UUID()
        var createdAt: Date = Date(timeIntervalSince1970: 0)
        var name: String = ""
        var schemaVersion: Int = 1

        init() {}
    }

    @Model
    final class OverrideEntity {
        var id: UUID = UUID()
        var targetID: UUID = UUID()
        var fieldKey: String = ""
        var valueData: Data = Data()
        var sourceRaw: String = OverrideSource.userEntered.rawValue
        var recordedAt: Date = Date(timeIntervalSince1970: 0)
        var schemaVersion: Int = 1

        init() {}
    }

    @Model
    final class IdentityAliasEntity {
        var id: UUID = UUID()
        var sourceIdentity: UUID = UUID()
        var resolvedDiveIDsData: Data = Data()
        var kindRaw: String = AliasKind.mergedIntoPrimary.rawValue
        var createdAt: Date = Date(timeIntervalSince1970: 0)
        var schemaVersion: Int = 1

        init() {}
    }

    @Model
    final class DiveTombstoneEntity {
        var id: UUID = UUID()
        var absorbedDiveID: UUID = UUID()
        var mergedIntoDiveID: UUID = UUID()
        var createdAt: Date = Date(timeIntervalSince1970: 0)
        var schemaVersion: Int = 1

        init() {}
    }

    @Model
    final class AppSettingsEntity {
        var id: UUID = UUID()
        var displayUnitSystemRaw: String = UnitSystem.metric.rawValue
        var bodyMassData: Data?
        var defaultPlanningSCRData: Data?
        var teamSize: Int = 2
        var defaultCylinderPresetRaw: String = CylinderPreset.twelveLitre.rawValue
        var defaultCylinderCountRaw: Int = CylinderCount.single.rawValue
        /// True once the user explicitly picked a default cylinder in Settings;
        /// legacy rows default to `false` so the Gas plan keeps its unit default.
        var defaultCylinderExplicit: Bool = false
        /// Runs a **Clock sync** at the start of every import (#83); legacy rows are off.
        var syncComputerClockOnImport: Bool = false
        var schemaVersion: Int = 1

        init() {}
    }
#endif
