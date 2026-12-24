/// The water density class in which a dive or Weight check takes place
/// (GLOSSARY: Water type). Lives on the dive and the Weight check, not on the
/// Equipment configuration.
public enum WaterType: String, Codable, Sendable, CaseIterable {
    case fresh
    case en13319
    case salt
    case brackish

    /// The committed density class value in kg/m³ for the water types fixed by
    /// SPEC §2.3. Brackish has no committed numeric density yet; #36 owns
    /// choosing and citing it rather than inventing one here.
    public var densityKilogramsPerCubicMetre: Int? {
        switch self {
        case .fresh: 1_000
        case .en13319: 1_020
        case .salt: 1_030
        case .brackish: nil
        }
    }
}
