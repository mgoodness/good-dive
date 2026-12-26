/// The water density class in which a dive or Weight check takes place
/// (GLOSSARY: Water type). Lives on the dive and the Weight check, not on the
/// Equipment configuration.
public enum WaterType: String, Codable, Sendable, CaseIterable {
    case fresh
    case en13319
    case salt
    case brackish

    /// The water type a dive computer's density setting reports: 1000 / 1020 /
    /// 1030 kg/m³ map to Fresh / EN13319 / Salt; anything else is unknown.
    /// Brackish has no computer density, so it is only ever user-chosen.
    public init?(densityKilogramsPerCubicMetre density: Int) {
        switch density {
        case 1_000: self = .fresh
        case 1_020: self = .en13319
        case 1_030: self = .salt
        default: return nil
        }
    }

    /// The committed density class value in kg/m³ for the water types fixed by
    /// SPEC §2.3. Brackish has no committed numeric density: cross-water-type
    /// deltas withhold with `unknownWaterDensity` unless a documented value is
    /// supplied (documented in ADR-0006 and its weighting fixtures).
    public var densityKilogramsPerCubicMetre: Int? {
        switch self {
        case .fresh: 1_000
        case .en13319: 1_020
        case .salt: 1_030
        case .brackish: nil
        }
    }
}
