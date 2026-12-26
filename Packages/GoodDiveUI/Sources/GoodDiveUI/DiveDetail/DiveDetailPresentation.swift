import Foundation
import GoodDiveDomain
import Observation

/// Fully loaded dive detail presentation. Views consume this non-optionally
/// through `LoadStateView`; no field content or field actions are available
/// while the initial load is in flight.
struct DiveDetailPresentation {
    let dive: Dive
    let displayName: String
    let siteSubtitle: String?
    let dateTimeText: String?
    let durationText: String
    let maxDepthText: String
    let derivedDuration: DeviceDuration?
    let derivedAverageDepth: Depth?
    let logbook: LogbookPresentation
    let equipment: EquipmentSummaryPresentation?
    let weightCheckSummary: WeightCheckSummaryPresentation?
    let derived: DerivedValuesPresentation
    let importedData: ImportedDataPresentation?
    let profile: DiveProfilePresentation
    let splitCandidates: [SplitCandidatePresentation]
    let undoKind: DiveUndoKind?
    let mergeChoices: [MergeDiveChoice]
    let allSites: [DiveSite]
    let allTeammates: [Teammate]
    let allLabels: [Label]
    let allEquipmentConfigurations: [EquipmentConfiguration]
    let allWeightChecks: [WeightCheck]
    let activeOverrides: [Override]
    let gasSupplies: [GasSupply]
    let linkedWeightCheck: WeightCheck?
    /// Water type the dive computer reported (density 1000/1020/1030), read-only.
    let importedWaterType: WaterType?
}

/// Provenance row for an Override applied to a dive, source record or supply.
struct OverrideProvenancePresentation: Identifiable, Hashable, Sendable {
    let id: UUID
    let fieldLabel: String
    let valueText: String
    let sourceText: String
    let recordedAtText: String
}

/// SCR eligibility and display state (SPEC §5.2).
struct SCRPresentation: Hashable, Sendable {
    let isAvailable: Bool
    let valueText: String?
    let unavailableReasons: [String]
    let isOverridden: Bool

    static let unavailable = SCRPresentation(
        isAvailable: false,
        valueText: nil,
        unavailableReasons: ["Derived values unavailable"],
        isOverridden: false
    )
}

/// Derived values over the in-water window (SPEC §2.1, §5.2).
struct DerivedValuesPresentation: Hashable, Sendable {
    let inWaterDurationText: String?
    /// Shown only when the device duration differs from in-water duration.
    let deviceDurationText: String?
    let deviceDurationDiffers: Bool
    let averageDepthText: String?
    let meanTemperatureText: String?
    let temperatureRangeText: String?
    let surfaceIntervalText: String?
    let gasSupplyStartPressureText: String?
    let gasSupplyEndPressureText: String?
    let scr: SCRPresentation
    let overrideProvenance: [OverrideProvenancePresentation]
}

/// Good Dive-owned metadata/logbook fields shown on the detail screen.
struct LogbookPresentation: Hashable, Sendable {
    let name: String?
    let diveNumberText: String?
    let diveNumberIsOverridden: Bool
    /// Original imported dive number, preserved on the Source record.
    let importedDiveNumberText: String?
    let siteName: String?
    let teammates: [String]
    let labels: [String]
    let notes: String?
    let weather: String?
    let visibility: String?
    let airTemperatureText: String?
    let entryText: String?
    let equipmentName: String?
    /// Weight carried total in the Display unit (GLOSSARY: Weight carried).
    let weightCarriedText: String?
    /// Distribution buckets and note for Weight carried, when entered.
    let weightCarriedDetailText: String?
    /// Effective Water type: the imported value unless the diver Overrode it.
    let waterTypeText: String?
    let waterTypeIsOverridden: Bool
    /// Imported Water type, shown beside an Override so the original is visible.
    let importedWaterTypeText: String?
}

struct EquipmentSummaryPresentation: Hashable, Sendable {
    let id: UUID
    let name: String
    let components: [String]
}

/// Linked Weight check summary shown on dive detail (SPEC §2.3).
struct WeightCheckSummaryPresentation: Hashable, Sendable {
    let id: UUID
    let configurationName: String
    let dateTimeText: String
    let waterTypeText: String
    let totalWeightText: String
    let distributionText: String
    let tankGasStateText: String
    let outcomeText: String
    let provenanceText: String?
    let notes: String?
}

/// One imported Source record rendered read-only with its provenance.
struct ImportedRecordPresentation: Identifiable, Hashable, Sendable {
    let id: UUID
    let modelText: String
    let serialText: String
    let firmwareText: String?
    let logversionText: String?
    let deviceDurationText: String?
    let deviceMaxDepthText: String?
    let readOnlyNote: String
}

/// Imported data section: immutable source records plus applied Overrides.
struct ImportedDataPresentation: Hashable, Sendable {
    let isReadOnly: Bool
    let records: [ImportedRecordPresentation]
    let overrides: [OverrideProvenancePresentation]
}

/// One valid detected split point offered on dive detail.
struct SplitCandidatePresentation: Identifiable, Hashable, Sendable {
    let candidate: DiveSplitCandidate
    let title: String
    let detailText: String

    var id: DiveSplitPoint { candidate.splitPoint }
}

/// A dive that can be selected into a merge operation.
struct MergeDiveChoice: Identifiable, Hashable, Sendable {
    let id: UUID
    let displayName: String
    let dateTimeText: String
    let isCurrentDive: Bool
}

/// Undo confirmation request shown when logbook edits would be discarded.
struct UndoConfirmationPresentation: Identifiable, Hashable, Sendable {
    let id = UUID()
    let kind: DiveUndoKind
    let message: String
}

/// Editable Good Dive-owned logbook fields plus dive pressure/SCR Override
/// inputs (SPEC §2.4, §5.2; ADR-0003, ADR-0007).
struct DiveLogbookDraft: Hashable, Sendable {
    var name: String = ""
    var diveNumber: String = ""
    var diveSiteID: UUID?
    var teammateIDs: Set<UUID> = []
    var labelIDs: Set<UUID> = []
    var notes: String = ""
    var weather: String = ""
    var visibility: String = ""
    var airTemperature: String = ""
    var entry: Entry?
    var equipmentConfigurationID: UUID?
    var weightCheckID: UUID?
    /// Weight carried inputs in `inputUnitSystem` (GLOSSARY: Weight carried).
    var weightCarriedTotal: String = ""
    var weightCarriedDitchable: String = ""
    var weightCarriedBackplate: String = ""
    var weightCarriedTrimPockets: String = ""
    var weightCarriedAnkleOther: String = ""
    var weightCarriedNote: String = ""
    /// The Display unit the draft's unit-bearing inputs (air temperature, weight
    /// carried) are expressed in; never stored (ADR-0009).
    var inputUnitSystem: UnitSystem = .metric
    /// The stored value the draft was prefilled from; unchanged text keeps its
    /// canonical grams so display rounding never rewrites stored values.
    var weightCarriedBaseline: WeightCarried?
    /// Diver-chosen Water type; nil keeps (or reverts to) the imported value.
    var waterTypeOverride: WaterType?
    var startPressureText: String = ""
    var endPressureText: String = ""
    var durationText: String = ""
    var averageDepthText: String = ""
    var scrOverrideText: String = ""

    init() {}
}

/// Editable cylinder capacity fields for a Gas supply (SPEC §2.2, §5.2).
struct DiveGasSupplyDraft: Hashable, Sendable, Identifiable {
    let id: UUID
    var name: String
    var preset: CylinderPreset
    var waterCapacityText: String
    var ratedPressureText: String
    var count: CylinderCount
}

extension GasSupply {
    /// User-facing name of this Gas supply's Cylinder.
    var cylinderDisplayName: String {
        cylinderSet.cylinder.name
    }
}
