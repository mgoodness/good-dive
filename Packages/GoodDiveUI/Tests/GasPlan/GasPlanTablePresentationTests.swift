import Foundation
import Testing
import GoodDiveDomain
@testable import GoodDiveUI

@Suite("Gas plan notecard table presentation")
struct GasPlanTablePresentationTests {
    private func d12MetricTable() -> PlanningTable {
        let option = GasPlanCylinderCatalog.options(for: .metric)
            .first { $0.preset == .twelveLitre && $0.count == .doubles }!
        return PlanningTableGenerator.generate(
            cylinderSet: option.cylinderSet,
            unitSystem: .metric,
            label: option.name
        )
    }

    private func al80ImperialTable() -> PlanningTable {
        let option = GasPlanCylinderCatalog.options(for: .imperial)
            .first { $0.preset == .al80 && $0.count == .single }!
        return PlanningTableGenerator.generate(
            cylinderSet: option.cylinderSet,
            unitSystem: .imperial,
            label: option.name
        )
    }

    @Test("metric D12 presentation has the notecard header, stacked columns and 13 depth rows")
    func metricD12Presentation() {
        let presentation = GasPlanTablePresentation(table: d12MetricTable())

        #expect(presentation.title == "D12 (24 L) · rated fill 200 bar")
        #expect(presentation.meta == "Metric · SCR 20 L/min · MG 2 divers · floor 40 bar")
        #expect(
            presentation.leadingColumns.map(\.lines) == [
                ["Max", "depth"],
                ["Minimum", "gas", "(bar)"],
                ["Usable", "gas", "(bar)"],
                ["Consumption", "(bar / 5 min)"],
                ["Max gas", "time", "(min)"],
            ])
        #expect(presentation.turnPressureHeader.lines == ["Turn pressure", "(bar)"])
        #expect(
            presentation.turnColumns.map(\.lines) == [
                ["All", "usable"],
                ["½", "usable"],
                ["⅓", "usable"],
            ])
        #expect(presentation.rows.count == 13)
        #expect(presentation.rows.first?.maxDepth == "3 m")
        #expect(presentation.rows.last?.maxDepth == "39 m")

        let row30 = presentation.rows[9]
        #expect(row30.maxDepth == "30 m")
        #expect(row30.minimumGas == "50")
        #expect(row30.usableGas == "150")
        #expect(row30.consumptionPer5Minutes == "17")
        #expect(row30.maxGasTimeMinutes == "45")
        #expect(row30.turnPressureAllUsable == "50")
        #expect(row30.turnPressureHalfUsable == "130")
        #expect(row30.turnPressureThirds == "150")
        #expect(row30.isInsufficientGas == false)
    }

    @Test("imperial AL80 presentation uses psi, ft and 0.75 ft³/min")
    func imperialAl80Presentation() {
        let presentation = GasPlanTablePresentation(table: al80ImperialTable())

        #expect(presentation.title == "AL80 (80 ft³) · rated fill 3000 psi")
        #expect(presentation.meta == "Imperial · SCR 0.75 ft³/min · MG 2 divers · floor 500 psi")
        #expect(
            presentation.leadingColumns.map(\.lines) == [
                ["Max", "depth"],
                ["Minimum", "gas", "(psi)"],
                ["Usable", "gas", "(psi)"],
                ["Consumption", "(psi / 5 min)"],
                ["Max gas", "time", "(min)"],
            ])
        #expect(presentation.turnPressureHeader.lines == ["Turn pressure", "(psi)"])
        #expect(presentation.rows.count == 13)
        #expect(presentation.rows.first?.maxDepth == "10 ft")
        #expect(presentation.rows.last?.maxDepth == "130 ft")

        let row100 = presentation.rows[9]
        #expect(row100.maxDepth == "100 ft")
        #expect(row100.minimumGas == "1700")
        #expect(row100.usableGas == "1300")
        #expect(row100.consumptionPer5Minutes == "600")
        #expect(row100.maxGasTimeMinutes == "10")
        #expect(row100.turnPressureAllUsable == "1700")
        #expect(row100.turnPressureHalfUsable == "2400")
        #expect(row100.turnPressureThirds == "2600")
    }

    @Test("insufficient gas shows an em dash for turn pressures")
    func insufficientGasShowsDash() {
        let row = PlanningTableRow(
            maxDepth: 3,
            minimumGas: 200,
            usableGas: 0,
            consumptionPer5Minutes: 0,
            maxGasTimeMinutes: 0,
            turnPressureAllUsable: nil,
            turnPressureHalfUsable: nil,
            turnPressureThirds: nil,
            insufficientGas: true,
            floorApplied: true
        )
        let table = PlanningTable(
            unitSystem: .metric,
            preset: .twelveLitre,
            cylinderSetLabel: "12 L",
            ratedFillNative: 200,
            planningSCR: 20,
            rows: [row]
        )
        let presentation = GasPlanTablePresentation(table: table)
        let presentedRow = presentation.rows[0]
        #expect(presentedRow.isInsufficientGas)
        #expect(presentedRow.usableGas == "0")
        #expect(presentedRow.turnPressureAllUsable == "—")
        #expect(presentedRow.turnPressureHalfUsable == "—")
        #expect(presentedRow.turnPressureThirds == "—")
    }
}
