import GoodDiveDomain

/// Imported Water type derivation and override detection for Dive detail.
enum WaterTypeOverride {
    /// The first Water type derivable from the Source records' densities.
    static func imported(from sourceRecords: [SourceRecord]) -> WaterType? {
        sourceRecords
            .compactMap(\.densityKilogramsPerCubicMetre)
            .lazy
            .compactMap { WaterType(densityKilogramsPerCubicMetre: $0) }
            .first
    }

    /// True when imported data exists and the dive's Water type differs from it.
    static func isOverridden(current: WaterType?, imported: WaterType?, hasSourceRecords: Bool) -> Bool {
        hasSourceRecords && current != imported
    }

    /// The draft's override: set only when the stored Water type differs from the imported one.
    static func draftOverride(current: WaterType?, imported: WaterType?) -> WaterType? {
        current != imported ? current : nil
    }

    /// The Water type to save: the diver's override, else the imported value.
    static func resolved(override: WaterType?, imported: WaterType?) -> WaterType? {
        override ?? imported
    }
}
