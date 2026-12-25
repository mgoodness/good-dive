import GoodDiveDomain

extension DefaultCylinder {
    /// Every published Cylinder preset as Single and Doubles (excluding
    /// `.custom`), in the catalog's display order. Shared by Settings and the
    /// Dive detail Gas-supply chooser (SPEC §2.2).
    static var publishedOptions: [DefaultCylinder] {
        CylinderPresetCatalog.presetOrder.flatMap { preset in
            CylinderCount.allCases.map { count in
                DefaultCylinder(preset: preset, count: count)
            }
        }
    }

    /// Display label using the app's shared Cylinder naming table.
    func displayLabel(unitSystem: UnitSystem) -> String {
        CylinderPresetCatalog.label(
            preset: preset,
            count: count,
            unitSystem: unitSystem
        )
    }
}
