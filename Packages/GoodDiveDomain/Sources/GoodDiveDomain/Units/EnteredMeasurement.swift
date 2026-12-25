import Foundation

/// A user-entered value that keeps both the amount and unit the user entered
/// alongside its canonical fixed-point equivalent (ADR-0009).
///
/// Changing the display unit preference never rewrites `value`, `unit` or
/// `canonical`; display only converts and rounds `canonical` for presentation.
public struct EnteredMeasurement<Unit: MeasurementUnit>: Hashable, Sendable, Codable {
    /// The amount exactly as entered by the user in `unit`.
    public let value: Decimal

    /// The unit the user entered `value` in.
    public let unit: Unit

    /// The canonical fixed-point equivalent of the entered value.
    public let canonical: Unit.Quantity

    public init(value: Decimal, unit: Unit) {
        self.value = value
        self.unit = unit
        self.canonical = unit.canonical(from: value)
    }
}

public typealias EnteredDepth = EnteredMeasurement<DepthUnit>
public typealias EnteredPressure = EnteredMeasurement<PressureUnit>
public typealias EnteredTemperature = EnteredMeasurement<TemperatureUnit>
public typealias EnteredVolume = EnteredMeasurement<VolumeUnit>
public typealias EnteredMass = EnteredMeasurement<MassUnit>
