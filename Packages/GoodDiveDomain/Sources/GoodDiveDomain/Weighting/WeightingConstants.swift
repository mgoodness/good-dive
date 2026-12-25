import Foundation

/// Sourced constants for the deterministic Weighting model (SPEC §2.3, §7.2;
/// ADR-0006). Every number is attributed in the weighting fixtures under
/// `Tests/Fixtures/weighting/`.
public enum WeightingConstants {
    // Water densities in kg/m³ (SPEC §2.3; Brackish intentionally unresolved).
    public static let freshWaterDensity = 1_000
    public static let en13319Density = 1_020
    public static let saltWaterDensity = 1_030

    /// Lead density in kg/L (NIST 11.35 g/cm³), used for the ~10% lead
    /// self-displacement correction in the water-type delta.
    public static let leadDensityKilogramsPerLitre = Decimal(1_135) / Decimal(100)

    /// Gas densities in kg/m³ at 15 °C, 1.013 bar (SPEC §2.3).
    public static let airDensity = Decimal(1_225) / Decimal(1_000)
    public static let nx32Density = Decimal(1_239) / Decimal(1_000)
    public static let trimix18_45Density = Decimal(758) / Decimal(1_000)

    /// Element densities in kg/m³ at 15 °C (Air Liquide Gas Encyclopedia,
    /// cited in the research fact sheet) for ideal-mixture fallback.
    public static let oxygenDensity = Decimal(1_354) / Decimal(1_000)
    public static let nitrogenDensity = Decimal(11_848) / Decimal(10_000)
    public static let heliumDensity = Decimal(1_692) / Decimal(10_000)

    /// GUE reserve convention: 500 psi = 34.47378645 bar, rounded to canonical
    /// millibars. Stored as a pressure, not a bare label (research fact sheet).
    public static let defaultReservePressure = Pressure(millibars: 34_474)

    /// Tolerance for recognizing a duplicated cylinder component as the same
    /// part (documented convention in the weighting fixtures).
    public static let capacityToleranceMillilitres: Int64 = 100
    public static let pressureToleranceMillibars: Int64 = 1_000
}
