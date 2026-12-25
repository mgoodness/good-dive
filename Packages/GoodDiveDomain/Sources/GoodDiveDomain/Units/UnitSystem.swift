/// The unit system a display preference, dive or gas plan is evaluated in.
///
/// GUE calculations pin a unit system to the dive or gas plan (ADR-0004); GUE's
/// per-unit-system constants are defined independently for metric and imperial
/// and are never derived by converting one system's constant into the other.
public enum UnitSystem: String, Codable, Sendable, CaseIterable {
    case metric
    case imperial

    /// The preferred display unit for depths in this unit system.
    public var depthUnit: DepthUnit {
        switch self {
        case .metric: .metres
        case .imperial: .feet
        }
    }

    /// The preferred display unit for pressures in this unit system.
    public var pressureUnit: PressureUnit {
        switch self {
        case .metric: .bar
        case .imperial: .psi
        }
    }

    /// The preferred display unit for temperatures in this unit system.
    public var temperatureUnit: TemperatureUnit {
        switch self {
        case .metric: .celsius
        case .imperial: .fahrenheit
        }
    }

    /// The preferred display unit for volumes in this unit system.
    public var volumeUnit: VolumeUnit {
        switch self {
        case .metric: .litres
        case .imperial: .cubicFeet
        }
    }

    /// The preferred display unit for masses in this unit system.
    public var massUnit: MassUnit {
        switch self {
        case .metric: .kilograms
        case .imperial: .pounds
        }
    }

    /// SCR display unit symbol for this unit system (GUE-pinned, never
    /// converted).
    public var scrUnitSymbol: String {
        switch self {
        case .metric: "L/min"
        case .imperial: "ft³/min"
        }
    }
}
