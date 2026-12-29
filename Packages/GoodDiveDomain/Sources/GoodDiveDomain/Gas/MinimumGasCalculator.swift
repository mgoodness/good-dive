import Foundation

/// A cylinder set expressed in the pinned unit system for exact GUE arithmetic.
struct NativeCylinderSet: Sendable {
    let unitSystem: UnitSystem
    let constants: GUEConstants
    /// Rated fill pressure in bar (metric) or psi (imperial).
    let fill: Rational
    /// Water capacity in litres, summed across the set (metric).
    let waterCapacityLitres: Rational
    /// GUE tank factor in ft³ per 100 psi, summed across the set (imperial).
    let tankFactor: Rational

    init(cylinderSet: CylinderSet, unitSystem: UnitSystem) {
        self.unitSystem = unitSystem
        self.constants = GUEConstants.forUnitSystem(unitSystem)
        let count = Rational(cylinderSet.count.cylinderCount)
        let cylinder = cylinderSet.cylinder
        self.waterCapacityLitres = GUENativeUnits.volumeLitres(cylinder.waterCapacity) * count
        let singleFactor = CylinderPresetCatalog.gueTankFactor(for: cylinder)
        self.tankFactor = Rational(Int128(singleFactor.hundredths), 100) * count
        self.fill = GUENativeUnits.pressure(cylinder.ratedPressure, unitSystem: unitSystem)
    }

    func ata(forDepth depth: Rational) -> Rational {
        switch unitSystem {
        case .metric:
            return depth / Rational(10) + Rational(1)
        case .imperial:
            return depth / Rational(33) + Rational(1)
        }
    }

    func volume(forPressure pressure: Rational) -> Rational {
        switch unitSystem {
        case .metric:
            return pressure * waterCapacityLitres
        case .imperial:
            return pressure / Rational(100) * tankFactor
        }
    }

    func pressure(forVolume volume: Rational) -> Rational {
        switch unitSystem {
        case .metric:
            return volume / waterCapacityLitres
        case .imperial:
            return volume / tankFactor * Rational(100)
        }
    }
}

struct MinimumGasComputation: Sendable {
    let rawVolume: Rational
    let roundedVolume: Rational
    let rawPressure: Rational
    let roundedPressure: Rational
    let floorApplied: Bool
    let roundedVolumeNative: Int
    let roundedPressureNative: Int
}

extension NativeCylinderSet {
    func minimumGas(maxDepth: Rational, perDiverSCR: Rational) -> MinimumGasComputation {
        let c = Rational(constants.diverCount) * perDiverSCR
        let a = (ata(forDepth: maxDepth) + Rational(1)) / Rational(2)
        let t =
            maxDepth / Rational(decimal: constants.ascentRate)
            + Rational(decimal: constants.problemSolvingMinutes)
        let rawVolume = c * a * t
        let volumeStep = Rational(decimal: constants.volumeRoundingStep)
        let roundedVolume = rawVolume.roundedUpToMultiple(of: volumeStep)
        let rawPressure = pressure(forVolume: rawVolume)
        let pressureStep = Rational(decimal: constants.minimumGasRoundingStep)
        let stepped = rawPressure.roundedUpToMultiple(of: pressureStep)
        let floor = Rational(decimal: constants.minimumGasFloor)
        let roundedPressure = stepped < floor ? floor : stepped

        return MinimumGasComputation(
            rawVolume: rawVolume,
            roundedVolume: roundedVolume,
            rawPressure: rawPressure,
            roundedPressure: roundedPressure,
            floorApplied: rawPressure < floor,
            roundedVolumeNative: Int(roundedVolume.intValue),
            roundedPressureNative: Int(roundedPressure.intValue)
        )
    }
}

/// Result of a GUE CAT Minimum Gas calculation with exact and rounded values.
public struct MinimumGasResult: Hashable, Sendable {
    public let pressure: Pressure
    public let volume: Volume
    public let unitSystem: UnitSystem
    public let pressureNative: Int
    public let volumeNative: Int
    public let exactPressureNative: Decimal
    public let exactVolumeNative: Decimal
    public let floorApplied: Bool

    public var minimumGas: MinimumGas {
        MinimumGas(pressure: pressure, volume: volume, unitSystem: unitSystem)
    }

    public init(
        pressure: Pressure,
        volume: Volume,
        unitSystem: UnitSystem,
        pressureNative: Int,
        volumeNative: Int,
        exactPressureNative: Decimal,
        exactVolumeNative: Decimal,
        floorApplied: Bool
    ) {
        self.pressure = pressure
        self.volume = volume
        self.unitSystem = unitSystem
        self.pressureNative = pressureNative
        self.volumeNative = volumeNative
        self.exactPressureNative = exactPressureNative
        self.exactVolumeNative = exactVolumeNative
        self.floorApplied = floorApplied
    }
}

/// GUE CAT Minimum Gas (`MG = C × A × T`) for open-circuit minimum-deco
/// dives (SPEC §5.3; SOP v3.0).
public enum MinimumGasCalculator {
    public static func calculate(
        maxDepth: Depth,
        cylinderSet: CylinderSet,
        perDiverPlanningSCR: Decimal,
        unitSystem: UnitSystem
    ) -> MinimumGasResult {
        let nativeCylinder = NativeCylinderSet(cylinderSet: cylinderSet, unitSystem: unitSystem)
        let nativeDepth = GUENativeUnits.depth(maxDepth, unitSystem: unitSystem)
        let scr = Rational(decimal: perDiverPlanningSCR)
        let computation = nativeCylinder.minimumGas(maxDepth: nativeDepth, perDiverSCR: scr)
        return MinimumGasResult(
            pressure: GUENativeUnits.canonicalPressure(computation.roundedPressure, unitSystem: unitSystem),
            volume: GUENativeUnits.canonicalVolume(computation.roundedVolume, unitSystem: unitSystem),
            unitSystem: unitSystem,
            pressureNative: computation.roundedPressureNative,
            volumeNative: computation.roundedVolumeNative,
            exactPressureNative: computation.rawPressure.decimal,
            exactVolumeNative: computation.rawVolume.decimal,
            floorApplied: computation.floorApplied
        )
    }

    public static func calculate(
        maxDepth: Depth,
        cylinderSet: CylinderSet,
        planningSCR: PlanningSCR,
        unitSystem: UnitSystem
    ) -> MinimumGasResult {
        calculate(
            maxDepth: maxDepth,
            cylinderSet: cylinderSet,
            perDiverPlanningSCR: planningSCR.scr.value,
            unitSystem: unitSystem
        )
    }
}
