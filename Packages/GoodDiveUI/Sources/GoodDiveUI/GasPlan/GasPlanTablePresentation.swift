import Foundation
import GoodDiveDomain

/// A multi-line stacked column header (prototype variant 6 / Avery notecards).
struct GasPlanHeaderColumn: Hashable, Sendable {
    let lines: [String]

    init(_ lines: [String]) {
        self.lines = lines
    }

    init(_ lines: String...) {
        self.lines = lines
    }

    /// Single-line accessibility form.
    var text: String {
        lines.joined(separator: " ")
    }
}

/// One fully formatted planning-table row (all cells are display strings).
struct GasPlanRowPresentation: Hashable, Sendable {
    let maxDepth: String
    let minimumGas: String
    let usableGas: String
    let consumptionPer5Minutes: String
    let maxGasTimeMinutes: String
    let turnPressureAllUsable: String
    let turnPressureHalfUsable: String
    let turnPressureThirds: String
    let isInsufficientGas: Bool

    /// Cells in column order: depth, MG, usable, consumption, max time,
    /// turn all, turn ½, turn ⅓.
    var cells: [String] {
        [
            maxDepth,
            minimumGas,
            usableGas,
            consumptionPer5Minutes,
            maxGasTimeMinutes,
            turnPressureAllUsable,
            turnPressureHalfUsable,
            turnPressureThirds,
        ]
    }
}

/// Pure, testable presentation of one per-cylinder-set `PlanningTable` in the
/// notecard layout shared by the in-app table and printed cards (SPEC §5.3,
/// §6.3).
struct GasPlanTablePresentation: Hashable, Sendable {
    let unitSystem: UnitSystem
    let title: String
    let meta: String
    let leadingColumns: [GasPlanHeaderColumn]
    let turnPressureHeader: GasPlanHeaderColumn
    let turnColumns: [GasPlanHeaderColumn]
    let rows: [GasPlanRowPresentation]

    init(table: PlanningTable) {
        let unitSystem = table.unitSystem
        let pressure = GasPlanFormatting.pressureSymbol(for: unitSystem)
        let depthUnit = GasPlanFormatting.depthSymbol(for: unitSystem)
        let constants = GUEConstants.forUnitSystem(unitSystem)
        let fillText = GasPlanFormatting.wholeNumberText(table.ratedFillNative)

        self.unitSystem = unitSystem
        self.title = "\(table.cylinderSetLabel) · rated fill \(fillText) \(pressure)"
        self.meta = [
            GasPlanFormatting.unitSystemName(unitSystem),
            "SCR \(GasPlanFormatting.compactDecimalText(table.planningSCR)) \(GasPlanFormatting.scrSymbol(for: unitSystem))",
            "MG \(constants.diverCount) divers",
            "floor \(GasPlanFormatting.wholeNumberText(constants.minimumGasFloor)) \(pressure)",
        ].joined(separator: " · ")

        self.leadingColumns = [
            GasPlanHeaderColumn("Max", "depth"),
            GasPlanHeaderColumn("Minimum", "gas", "(\(pressure))"),
            GasPlanHeaderColumn("Usable", "gas", "(\(pressure))"),
            GasPlanHeaderColumn("Consumption", "(\(pressure) / 5 min)"),
            GasPlanHeaderColumn("Max gas", "time", "(min)"),
        ]
        self.turnPressureHeader = GasPlanHeaderColumn("Turn pressure", "(\(pressure))")
        self.turnColumns = [
            GasPlanHeaderColumn("All", "usable"),
            GasPlanHeaderColumn("½", "usable"),
            GasPlanHeaderColumn("⅓", "usable"),
        ]

        let dash = "—"
        self.rows = table.rows.map { row in
            GasPlanRowPresentation(
                maxDepth: "\(row.maxDepth) \(depthUnit)",
                minimumGas: String(row.minimumGas),
                usableGas: String(row.usableGas),
                consumptionPer5Minutes: String(row.consumptionPer5Minutes),
                maxGasTimeMinutes: String(row.maxGasTimeMinutes),
                turnPressureAllUsable: row.turnPressureAllUsable.map(String.init) ?? dash,
                turnPressureHalfUsable: row.turnPressureHalfUsable.map(String.init) ?? dash,
                turnPressureThirds: row.turnPressureThirds.map(String.init) ?? dash,
                isInsufficientGas: row.insufficientGas
            )
        }
    }
}
