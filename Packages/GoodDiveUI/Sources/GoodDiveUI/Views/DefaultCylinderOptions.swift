import GoodDiveDomain

extension DefaultCylinder {
    /// Display label using the app's shared Cylinder naming table.
    func displayLabel(unitSystem: UnitSystem) -> String {
        CylinderPresetCatalog.label(
            preset: preset,
            count: count,
            unitSystem: unitSystem
        )
    }
}
