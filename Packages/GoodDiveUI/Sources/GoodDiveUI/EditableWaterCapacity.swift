import Foundation
import GoodDiveDomain

/// Editing policy for an editable Cylinder's water capacity: water capacity is
/// always edited in litres in every display unit system, while imperial
/// tank-volume displays switch to nominal gas volume in ft³ (ADR-0009).
enum EditableWaterCapacity {
    static let unit: VolumeUnit = .litres

    static var unitSymbol: String {
        unit.symbol
    }

    /// Display text prefilled into an editable water capacity field.
    static func displayText(for volume: Volume) -> String {
        DiveDisplayFormat.volumeValue(volume, in: unit.unitSystem)
    }

    /// Parses a strictly positive editable water capacity text into canonical
    /// millilitres, or nil when blank, malformed or non-positive.
    static func parsePositiveVolume(_ text: String) -> Volume? {
        guard let value = StrictDecimal.parsePositiveInput(text) else { return nil }
        return UnitConversion.volume(value, in: unit)
    }
}
