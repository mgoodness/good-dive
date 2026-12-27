import Foundation

/// Wetsuit (by thickness) or drysuit with its undergarment (GLOSSARY:
/// Exposure suit).
public enum ExposureSuitKind: String, Codable, Sendable, CaseIterable {
    case wetsuit
    case drysuit
}

/// The undergarment worn under a drysuit.
public struct Undergarment: Hashable, Sendable, Codable {
    public var name: String?
    public var thicknessMillimetres: Int?

    public init(name: String? = nil, thicknessMillimetres: Int? = nil) {
        self.name = name
        self.thicknessMillimetres = thicknessMillimetres
    }
}

/// A wetsuit specified by thickness, or a drysuit with its undergarment
/// (GLOSSARY: Exposure suit).
public struct ExposureSuit: Hashable, Sendable, Codable {
    public var kind: ExposureSuitKind
    public var thicknessMillimetres: Int?
    public var undergarment: Undergarment?

    public init(
        kind: ExposureSuitKind,
        thicknessMillimetres: Int? = nil,
        undergarment: Undergarment? = nil
    ) {
        self.kind = kind
        self.thicknessMillimetres = thicknessMillimetres
        self.undergarment = undergarment
    }
}

/// Backplate material for a Rig.
public enum BackplateMaterial: String, Codable, Sendable, CaseIterable {
    case stainlessSteel
    case aluminium
}

/// The diver's backplate, BCD, wing and harness configuration (GLOSSARY: Rig).
/// Valves and manifold belong to the Cylinder set, not the Rig.
public struct Rig: Hashable, Sendable, Codable {
    public var name: String?
    public var backplateMaterial: BackplateMaterial?
    public var wing: String?
    public var harness: String?

    public init(
        name: String? = nil,
        backplateMaterial: BackplateMaterial? = nil,
        wing: String? = nil,
        harness: String? = nil
    ) {
        self.name = name
        self.backplateMaterial = backplateMaterial
        self.wing = wing
        self.harness = harness
    }
}

/// Optional buoyancy-affecting gear item category (GLOSSARY: Accessory).
public enum AccessoryCategory: String, Codable, Sendable, CaseIterable {
    case canisterLight
    case camera
    case other
}

/// An optional buoyancy-affecting gear item such as a canister light or
/// camera (GLOSSARY: Accessory).
public struct Accessory: Identifiable, Hashable, Sendable, Codable {
    public let id: UUID
    public var name: String
    public var category: AccessoryCategory

    public init(id: UUID = UUID(), name: String, category: AccessoryCategory = .other) {
        self.id = id
        self.name = name
        self.category = category
    }
}

/// A named reusable set of gear components — Cylinder set, Exposure suit, Rig
/// and Accessory items — attached to dives and Weight checks (GLOSSARY:
/// Equipment configuration).
public struct EquipmentConfiguration: Identifiable, Hashable, Sendable, Codable {
    public let id: UUID
    public var createdAt: Date
    public var name: String
    public var cylinderSet: CylinderSet?
    public var exposureSuit: ExposureSuit?
    public var rig: Rig?
    public var accessories: [Accessory]

    public init(
        id: UUID = UUID(),
        createdAt: Date,
        name: String,
        cylinderSet: CylinderSet? = nil,
        exposureSuit: ExposureSuit? = nil,
        rig: Rig? = nil,
        accessories: [Accessory] = []
    ) {
        self.id = id
        self.createdAt = createdAt
        self.name = name
        self.cylinderSet = cylinderSet
        self.exposureSuit = exposureSuit
        self.rig = rig
        self.accessories = accessories
    }
}

/// The four distribution buckets of a Weight check: ditchable, backplate /
/// P-weight, trim pockets, ankle/other (SPEC §2.3).
public struct WeightDistribution: Hashable, Sendable, Codable {
    /// A Distribution bucket (GLOSSARY), in display order. Weight carried code
    /// iterates `allCases`; a new case fails to compile until handled here and
    /// in each labelling `switch`.
    public enum Bucket: CaseIterable, Hashable, Sendable {
        case ditchable
        case backplate
        case trimPockets
        case ankleOther
    }

    public var ditchable: Mass
    public var backplate: Mass
    public var trimPockets: Mass
    public var ankleOther: Mass

    public init(
        ditchable: Mass,
        backplate: Mass,
        trimPockets: Mass,
        ankleOther: Mass
    ) {
        self.ditchable = ditchable
        self.backplate = backplate
        self.trimPockets = trimPockets
        self.ankleOther = ankleOther
    }

    /// Builds a distribution from one mass per bucket.
    public init(masses: (Bucket) -> Mass) {
        self.init(
            ditchable: masses(.ditchable),
            backplate: masses(.backplate),
            trimPockets: masses(.trimPockets),
            ankleOther: masses(.ankleOther)
        )
    }

    public subscript(bucket: Bucket) -> Mass {
        get {
            switch bucket {
            case .ditchable: ditchable
            case .backplate: backplate
            case .trimPockets: trimPockets
            case .ankleOther: ankleOther
            }
        }
        set {
            switch bucket {
            case .ditchable: ditchable = newValue
            case .backplate: backplate = newValue
            case .trimPockets: trimPockets = newValue
            case .ankleOther: ankleOther = newValue
            }
        }
    }

    /// Sum of the four buckets; Weight check validation requires this to equal
    /// the check's total weight (#36).
    public var total: Mass {
        Mass(grams: Bucket.allCases.reduce(0) { $0 + self[$1].grams })
    }
}

/// Tank gas state at the time of a Weight check: full, reserve, empty, or an
/// explicit pressure (which #36 can resolve to a state).
public enum TankGasState: Hashable, Sendable, Codable {
    case full
    case reserve
    case empty
    case pressure(Pressure)
}

/// Outcome of a Weight check (SPEC §2.3).
public enum WeightCheckOutcome: Hashable, Sendable, Codable {
    case neutral(stopDepth: Depth?, reserveGas: Pressure?)
    case overweighted(amount: Mass)
    case underweighted(amount: Mass)
}

/// Where a Weight check originated. Legacy imported weight values are not
/// anchor checks until confirmed (ADR-0006).
public enum WeightCheckProvenance: String, Codable, Sendable, CaseIterable {
    case userEntered
    case legacyImported
}

/// A logged observation of the weight carried in an Equipment configuration
/// and Water type, its distribution and tank gas state, and the resulting
/// buoyancy outcome (GLOSSARY: Weight check).
public struct WeightCheck: Identifiable, Hashable, Sendable, Codable {
    public let id: UUID
    public var createdAt: Date
    public var dateTime: Date
    /// Optional linked dive; a dive links at most one Weight check.
    public var linkedDiveID: UUID?
    public var notes: String?
    public var equipmentConfigurationID: UUID
    public var waterType: WaterType
    public var totalWeight: Mass
    public var distribution: WeightDistribution
    public var tankGasState: TankGasState
    public var outcome: WeightCheckOutcome
    public var provenance: WeightCheckProvenance
    public var isConfirmed: Bool
    /// User pin/exclude state for recommendation anchor selection (#36).
    public var isPinned: Bool
    public var isExcluded: Bool

    public init(
        id: UUID = UUID(),
        createdAt: Date,
        dateTime: Date,
        linkedDiveID: UUID? = nil,
        notes: String? = nil,
        equipmentConfigurationID: UUID,
        waterType: WaterType,
        totalWeight: Mass,
        distribution: WeightDistribution,
        tankGasState: TankGasState,
        outcome: WeightCheckOutcome,
        provenance: WeightCheckProvenance = .userEntered,
        isConfirmed: Bool = true,
        isPinned: Bool = false,
        isExcluded: Bool = false
    ) {
        self.id = id
        self.createdAt = createdAt
        self.dateTime = dateTime
        self.linkedDiveID = linkedDiveID
        self.notes = notes
        self.equipmentConfigurationID = equipmentConfigurationID
        self.waterType = waterType
        self.totalWeight = totalWeight
        self.distribution = distribution
        self.tankGasState = tankGasState
        self.outcome = outcome
        self.provenance = provenance
        self.isConfirmed = isConfirmed
        self.isPinned = isPinned
        self.isExcluded = isExcluded
    }
}

/// A neutral Weight check whose configuration and water type feed a Weight
/// recommendation (GLOSSARY: Anchor check). #36 computes which checks qualify
/// and applies pin/exclude/recency rules.
public struct AnchorCheck: Identifiable, Hashable, Sendable, Codable {
    public let weightCheckID: UUID
    public let equipmentConfigurationID: UUID
    public let waterType: WaterType
    public let totalWeight: Mass
    public let checkedAt: Date

    public var id: UUID { weightCheckID }

    public init(
        weightCheckID: UUID,
        equipmentConfigurationID: UUID,
        waterType: WaterType,
        totalWeight: Mass,
        checkedAt: Date
    ) {
        self.weightCheckID = weightCheckID
        self.equipmentConfigurationID = equipmentConfigurationID
        self.waterType = waterType
        self.totalWeight = totalWeight
        self.checkedAt = checkedAt
    }
}

/// Whether a Weight recommendation has a numeric value, is withheld, or has
/// no anchor yet (SPEC §2.3).
public enum WeightRecommendationStatus: String, Codable, Sendable, CaseIterable {
    case noAnchor
    case withheld
    case available
}

/// Why a numeric Weight recommendation is withheld.
public enum WeightRecommendationWithheldReason: String, Codable, Sendable, CaseIterable {
    case noAnchor
    case unknownComponentChange
    case missingBodyMass
    case unknownWaterDensity
}

/// Kind of delta contributing to a Weight recommendation.
public enum WeightDeltaKind: String, Codable, Sendable, CaseIterable {
    case waterType
    case gasState
    case componentChange
    case userOffset
}

/// One delta row shown in the recommendation breakdown.
public struct WeightDelta: Hashable, Sendable, Codable {
    public let kind: WeightDeltaKind
    public let label: String
    public let mass: Mass

    public init(kind: WeightDeltaKind, label: String, mass: Mass) {
        self.kind = kind
        self.label = label
        self.mass = mass
    }
}

/// The suggested total weight for an Equipment configuration and Water type,
/// derived from Anchor checks plus computed deltas (GLOSSARY: Weight
/// recommendation). Derived and recomputed, never exported (ADR-0011).
public struct WeightRecommendation: Identifiable, Hashable, Sendable, Codable {
    public let id: UUID
    public let equipmentConfigurationID: UUID
    public let waterType: WaterType
    public let status: WeightRecommendationStatus
    public let recommendedWeight: Mass?
    public let anchorCheckIDs: [UUID]
    public let isLowConfidence: Bool
    public let withheldReason: WeightRecommendationWithheldReason?
    public let deltas: [WeightDelta]

    public init(
        id: UUID = UUID(),
        equipmentConfigurationID: UUID,
        waterType: WaterType,
        status: WeightRecommendationStatus,
        recommendedWeight: Mass?,
        anchorCheckIDs: [UUID],
        isLowConfidence: Bool,
        withheldReason: WeightRecommendationWithheldReason?,
        deltas: [WeightDelta]
    ) {
        self.id = id
        self.equipmentConfigurationID = equipmentConfigurationID
        self.waterType = waterType
        self.status = status
        self.recommendedWeight = recommendedWeight
        self.anchorCheckIDs = anchorCheckIDs
        self.isLowConfidence = isLowConfidence
        self.withheldReason = withheldReason
        self.deltas = deltas
    }
}
