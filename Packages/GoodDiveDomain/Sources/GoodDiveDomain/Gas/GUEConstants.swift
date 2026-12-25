import Foundation

/// GUE's per-unit-system planning constants (SPEC §5.1; ADR-0004).
///
/// Each system's values are published independently by GUE and are never
/// derived by converting one system's constants into the other.
public struct GUEConstants: Hashable, Sendable {
    public let unitSystem: UnitSystem
    public let defaultPlanningSCR: Decimal
    public let ascentRate: Decimal
    public let minimumGasFloor: Decimal
    public let problemSolvingMinutes: Decimal
    public let diverCount: Int
    public let minimumGasRoundingStep: Decimal
    public let turnPressureRoundingStep: Decimal
    public let volumeRoundingStep: Decimal
    public let consumptionRoundingStep: Decimal
    public let recentDiveMinimumWindowSeconds: Int

    public static let metric = GUEConstants(
        unitSystem: .metric,
        defaultPlanningSCR: Decimal(20),
        ascentRate: Decimal(3),
        minimumGasFloor: Decimal(40),
        problemSolvingMinutes: Decimal(1),
        diverCount: 2,
        minimumGasRoundingStep: Decimal(10),
        turnPressureRoundingStep: Decimal(10),
        volumeRoundingStep: Decimal(10),
        consumptionRoundingStep: Decimal(1),
        recentDiveMinimumWindowSeconds: 300
    )

    public static let imperial = GUEConstants(
        unitSystem: .imperial,
        defaultPlanningSCR: Decimal(string: "0.75")!,
        ascentRate: Decimal(10),
        minimumGasFloor: Decimal(500),
        problemSolvingMinutes: Decimal(1),
        diverCount: 2,
        minimumGasRoundingStep: Decimal(100),
        turnPressureRoundingStep: Decimal(100),
        volumeRoundingStep: Decimal(1),
        consumptionRoundingStep: Decimal(50),
        recentDiveMinimumWindowSeconds: 300
    )

    public static func forUnitSystem(_ unitSystem: UnitSystem) -> GUEConstants {
        switch unitSystem {
        case .metric: metric
        case .imperial: imperial
        }
    }
}
