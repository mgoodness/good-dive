import Foundation

/// One row of a per-cylinder-set planning table (SPEC §5.3).
public struct PlanningTableRow: Hashable, Sendable, Codable {
    public let maxDepth: Int
    public let minimumGas: Int
    public let usableGas: Int
    public let consumptionPer5Minutes: Int
    public let maxGasTimeMinutes: Int
    public let turnPressureAllUsable: Int?
    public let turnPressureHalfUsable: Int?
    public let turnPressureThirds: Int?
    public let insufficientGas: Bool
    public let floorApplied: Bool

    public init(
        maxDepth: Int,
        minimumGas: Int,
        usableGas: Int,
        consumptionPer5Minutes: Int,
        maxGasTimeMinutes: Int,
        turnPressureAllUsable: Int?,
        turnPressureHalfUsable: Int?,
        turnPressureThirds: Int?,
        insufficientGas: Bool,
        floorApplied: Bool
    ) {
        self.maxDepth = maxDepth
        self.minimumGas = minimumGas
        self.usableGas = usableGas
        self.consumptionPer5Minutes = consumptionPer5Minutes
        self.maxGasTimeMinutes = maxGasTimeMinutes
        self.turnPressureAllUsable = turnPressureAllUsable
        self.turnPressureHalfUsable = turnPressureHalfUsable
        self.turnPressureThirds = turnPressureThirds
        self.insufficientGas = insufficientGas
        self.floorApplied = floorApplied
    }

    public func turnPressure(for rule: GasRule) -> Int? {
        switch rule {
        case .allUsable: turnPressureAllUsable
        case .halfUsable: turnPressureHalfUsable
        case .thirds: turnPressureThirds
        }
    }
}

/// A complete per-cylinder-set planning table for one pinned unit system.
public struct PlanningTable: Hashable, Sendable, Codable {
    public let unitSystem: UnitSystem
    public let preset: CylinderPreset?
    public let cylinderSetLabel: String
    public let ratedFillNative: Decimal
    public let planningSCR: Decimal
    public let rows: [PlanningTableRow]

    public init(
        unitSystem: UnitSystem,
        preset: CylinderPreset?,
        cylinderSetLabel: String,
        ratedFillNative: Decimal,
        planningSCR: Decimal,
        rows: [PlanningTableRow]
    ) {
        self.unitSystem = unitSystem
        self.preset = preset
        self.cylinderSetLabel = cylinderSetLabel
        self.ratedFillNative = ratedFillNative
        self.planningSCR = planningSCR
        self.rows = rows
    }

    public func row(atDepth depth: Int) -> PlanningTableRow? {
        rows.first { $0.maxDepth == depth }
    }
}

/// Generates the GUE per-cylinder-set planning table (SPEC §5.3):
/// 3–39 m in 3 m steps / 10–130 ft in 10 ft steps.
public enum PlanningTableGenerator {
    public static func depths(unitSystem: UnitSystem) -> [Int] {
        switch unitSystem {
        case .metric:
            return Array(stride(from: 3, through: 39, by: 3))
        case .imperial:
            return Array(stride(from: 10, through: 130, by: 10))
        }
    }

    public static func generate(
        cylinderSet: CylinderSet,
        unitSystem: UnitSystem,
        planningSCR: Decimal? = nil,
        preset: CylinderPreset? = nil,
        label: String? = nil
    ) -> PlanningTable {
        let constants = GUEConstants.forUnitSystem(unitSystem)
        let scr = planningSCR ?? constants.defaultPlanningSCR
        let scrRational = Rational(decimal: scr)
        let cylinder = NativeCylinderSet(cylinderSet: cylinderSet, unitSystem: unitSystem)
        let fill = cylinder.fill
        let oneBar = Rational(1)
        let fifty = Rational(50)
        let turnStep = Rational(decimal: constants.turnPressureRoundingStep)

        let rows = depths(unitSystem: unitSystem).map { depthValue -> PlanningTableRow in
            let depth = Rational(depthValue)
            let mg = cylinder.minimumGas(maxDepth: depth, perDiverSCR: scrRational)
            let insufficient = fill <= mg.roundedPressure
            let usable = insufficient ? Rational.zero : fill - mg.roundedPressure

            let ata = cylinder.ata(forDepth: depth)
            let volume5 = scrRational * ata * Rational(5)
            let rawConsumption5 = cylinder.pressure(forVolume: volume5)
            let consumption5: Rational
            switch unitSystem {
            case .metric:
                consumption5 = rawConsumption5.roundedUpToMultiple(of: oneBar)
            case .imperial:
                consumption5 = rawConsumption5.roundedToNearestMultipleHalfUp(of: fifty)
            }

            let maxGasTime: Int
            if insufficient || rawConsumption5.isZero {
                maxGasTime = 0
            } else {
                let perMinute = rawConsumption5 / Rational(5)
                maxGasTime = Int((usable / perMinute).floor())
            }

            func turn(for rule: GasRule) -> Int? {
                guard !insufficient else { return nil }
                let share = usable * rule.shareFraction
                let rawTurn = fill - share
                return Int(rawTurn.roundedUpToMultiple(of: turnStep).intValue)
            }

            return PlanningTableRow(
                maxDepth: depthValue,
                minimumGas: mg.roundedPressureNative,
                usableGas: insufficient ? 0 : Int(usable.rounded()),
                consumptionPer5Minutes: Int(consumption5.intValue),
                maxGasTimeMinutes: maxGasTime,
                turnPressureAllUsable: turn(for: .allUsable),
                turnPressureHalfUsable: turn(for: .halfUsable),
                turnPressureThirds: turn(for: .thirds),
                insufficientGas: insufficient,
                floorApplied: mg.floorApplied
            )
        }

        let resolvedPreset: CylinderPreset?
        if let preset {
            resolvedPreset = preset
        } else if cylinderSet.cylinder.preset == .custom {
            resolvedPreset = nil
        } else {
            resolvedPreset = cylinderSet.cylinder.preset
        }

        return PlanningTable(
            unitSystem: unitSystem,
            preset: resolvedPreset,
            cylinderSetLabel: label ?? cylinderSet.label ?? cylinderSet.cylinder.name,
            ratedFillNative: fill.decimal,
            planningSCR: scr,
            rows: rows
        )
    }
}
