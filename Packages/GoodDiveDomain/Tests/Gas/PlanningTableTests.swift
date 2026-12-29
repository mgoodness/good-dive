import Foundation
import Testing
import GoodDiveDomain

@Suite("Planning tables")
struct PlanningTableTests {
    private var tablesDirectory: URL {
        fixturesRoot.appendingPathComponent("tables")
    }

    private var fixturesRoot: URL {
        var url = URL(fileURLWithPath: #filePath)
        url.deleteLastPathComponent()  // Gas
        url.deleteLastPathComponent()  // Tests
        return url.appendingPathComponent("Fixtures")
    }

    private var shouldUpdateSnapshots: Bool {
        ProcessInfo.processInfo.environment["GOODDIVE_UPDATE_SNAPSHOTS"] == "1"
    }

    private func snapshotURL(preset: CylinderPreset, unitSystem: UnitSystem) -> URL {
        tablesDirectory
            .appendingPathComponent("\(preset.rawValue)-\(unitSystem.rawValue).json")
    }

    private func encodedTable(_ table: PlanningTable) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        var data = try encoder.encode(table)
        data.append(contentsOf: [0x0A])
        return data
    }

    @Test("row depths are 3-39 m by 3 m and 10-130 ft by 10 ft")
    func rowDepths() {
        #expect(PlanningTableGenerator.depths(unitSystem: .metric) == Array(stride(from: 3, through: 39, by: 3)))
        #expect(PlanningTableGenerator.depths(unitSystem: .imperial) == Array(stride(from: 10, through: 130, by: 10)))

        let d12 = CylinderPresetCatalog.cylinderSet(preset: .twelveLitre, count: .doubles)
        let metric = PlanningTableGenerator.generate(cylinderSet: d12, unitSystem: .metric)
        #expect(metric.rows.count == 13)
        #expect(metric.rows.first?.maxDepth == 3)
        #expect(metric.rows.last?.maxDepth == 39)
        #expect(metric.unitSystem == .metric)
        #expect(metric.planningSCR == Decimal(20))
        #expect(metric.ratedFillNative == Decimal(200))

        let al80 = CylinderPresetCatalog.cylinderSet(preset: .al80, count: .single)
        let imperial = PlanningTableGenerator.generate(cylinderSet: al80, unitSystem: .imperial)
        #expect(imperial.rows.count == 13)
        #expect(imperial.rows.first?.maxDepth == 10)
        #expect(imperial.rows.last?.maxDepth == 130)
        #expect(imperial.planningSCR == Decimal(string: "0.75")!)
        #expect(imperial.ratedFillNative == Decimal(3_000))
    }

    @Test("SPEC D12 at 30 m row: MG 50 bar, usable 150 bar, consumption 17 bar, max gas time 45 min, turns 50/130/150")
    func d12WorkedExampleRow() {
        let table = PlanningTableGenerator.generate(
            cylinderSet: CylinderPresetCatalog.cylinderSet(preset: .twelveLitre, count: .doubles),
            unitSystem: .metric
        )
        guard let row = table.row(atDepth: 30) else {
            Issue.record("Missing 30 m row")
            return
        }
        #expect(row.minimumGas == 50)
        #expect(row.usableGas == 150)
        #expect(row.consumptionPer5Minutes == 17)
        #expect(row.maxGasTimeMinutes == 45)
        #expect(row.turnPressureAllUsable == 50)
        #expect(row.turnPressureHalfUsable == 130)
        #expect(row.turnPressureThirds == 150)
        #expect(!row.insufficientGas)
        #expect(!row.floorApplied)
    }

    @Test(
        "SPEC AL80 at 100 ft row: MG 1700 psi, usable 1300 psi, consumption 600 psi, max gas time 10 min, turns 1700/2400/2600"
    )
    func al80WorkedExampleRow() {
        let table = PlanningTableGenerator.generate(
            cylinderSet: CylinderPresetCatalog.cylinderSet(preset: .al80, count: .single),
            unitSystem: .imperial
        )
        guard let row = table.row(atDepth: 100) else {
            Issue.record("Missing 100 ft row")
            return
        }
        #expect(row.minimumGas == 1_700)
        #expect(row.usableGas == 1_300)
        #expect(row.consumptionPer5Minutes == 600)
        #expect(row.maxGasTimeMinutes == 10)
        #expect(row.turnPressureAllUsable == 1_700)
        #expect(row.turnPressureHalfUsable == 2_400)
        #expect(row.turnPressureThirds == 2_600)
        #expect(!row.insufficientGas)
        #expect(!row.floorApplied)
    }

    @Test("row properties: rounded values are conservative, turns round up, usable non-negative")
    func rowPropertiesAcrossPresets() {
        for preset in CylinderPresetCatalog.presetOrder {
            for unitSystem in UnitSystem.allCases {
                let cylinderSet = CylinderPresetCatalog.cylinderSet(preset: preset, count: .single)
                let constants = GUEConstants.forUnitSystem(unitSystem)
                let table = PlanningTableGenerator.generate(cylinderSet: cylinderSet, unitSystem: unitSystem)
                let scr = constants.defaultPlanningSCR
                let mgStep = NSDecimalNumber(decimal: constants.minimumGasRoundingStep).intValue
                let turnStep = NSDecimalNumber(decimal: constants.turnPressureRoundingStep).intValue
                let floor = NSDecimalNumber(decimal: constants.minimumGasFloor).intValue
                let fill = CylinderGasConversion.fillPressureNative(
                    cylinderSet: cylinderSet,
                    unitSystem: unitSystem
                )
                let count = Decimal(cylinderSet.count.cylinderCount)
                let waterLitres =
                    UnitConversion.value(
                        of: cylinderSet.cylinder.waterCapacity,
                        in: .litres
                    ) * count
                let tankFactor = CylinderPresetCatalog.tankFactor(for: cylinderSet).value

                for row in table.rows {
                    let depth = UnitConversion.depth(Decimal(row.maxDepth), in: unitSystem.depthUnit)
                    let mg = MinimumGasCalculator.calculate(
                        maxDepth: depth,
                        cylinderSet: cylinderSet,
                        perDiverPlanningSCR: scr,
                        unitSystem: unitSystem
                    )
                    #expect(row.minimumGas % mgStep == 0)
                    #expect(row.minimumGas >= floor)
                    #expect(Decimal(row.minimumGas) >= mg.exactPressureNative)
                    #expect(row.floorApplied == mg.floorApplied)
                    #expect(row.usableGas >= 0)

                    let depthDecimal = Decimal(row.maxDepth)
                    let ata: Decimal =
                        unitSystem == .metric
                        ? depthDecimal / Decimal(10) + Decimal(1)
                        : depthDecimal / Decimal(33) + Decimal(1)
                    let raw5: Decimal
                    switch unitSystem {
                    case .metric:
                        raw5 = scr * ata * Decimal(5) / waterLitres
                        #expect(Decimal(row.consumptionPer5Minutes) >= raw5)
                        #expect(Decimal(row.consumptionPer5Minutes) - raw5 < Decimal(1))
                    case .imperial:
                        raw5 = scr * ata * Decimal(5) / tankFactor * Decimal(100)
                        #expect(row.consumptionPer5Minutes % 50 == 0)
                        let difference = Decimal(row.consumptionPer5Minutes) - raw5
                        #expect(difference >= Decimal(-25) && difference <= Decimal(25))
                    }

                    if row.insufficientGas {
                        #expect(row.usableGas == 0)
                        #expect(row.maxGasTimeMinutes == 0)
                        #expect(row.turnPressureAllUsable == nil)
                        #expect(row.turnPressureHalfUsable == nil)
                        #expect(row.turnPressureThirds == nil)
                    } else {
                        let usable = fill - Decimal(row.minimumGas)
                        let exactTime = usable * Decimal(5) / raw5
                        let timeDifference = exactTime - Decimal(row.maxGasTimeMinutes)
                        #expect(timeDifference >= Decimal(string: "-0.0001")!)
                        #expect(timeDifference < Decimal(string: "1.0001")!)
                        for rule in GasRule.allCases {
                            guard let turn = row.turnPressure(for: rule) else {
                                Issue.record("Missing turn pressure")
                                continue
                            }
                            #expect(turn % turnStep == 0)
                            let fraction: Decimal
                            switch rule {
                            case .allUsable: fraction = Decimal(1)
                            case .halfUsable: fraction = Decimal(1) / Decimal(2)
                            case .thirds: fraction = Decimal(1) / Decimal(3)
                            }
                            let exactTurn = fill - usable * fraction
                            #expect(Decimal(turn) + Decimal(string: "0.0001")! >= exactTurn)
                        }
                    }
                }
            }
        }
    }

    @Test("max gas time uses exact unrounded consumption, not the rounded column")
    func maxGasTimeIndependentOfRoundedColumn() {
        let table = PlanningTableGenerator.generate(
            cylinderSet: CylinderPresetCatalog.cylinderSet(preset: .twelveLitre, count: .doubles),
            unitSystem: .metric
        )
        guard let row = table.row(atDepth: 30) else {
            Issue.record("Missing 30 m row")
            return
        }
        // Using the rounded 17 bar/5 min column would give floor(150 / (17/5)) = 44,
        // while exact consumption gives 45 min (SPEC §5.3).
        #expect(row.consumptionPer5Minutes == 17)
        #expect(row.maxGasTimeMinutes == 45)
        #expect(row.maxGasTimeMinutes != 44)
    }

    @Test("golden planning-table snapshots per preset per unit system")
    func goldenTableSnapshots() throws {
        for preset in CylinderPresetCatalog.presetOrder {
            for unitSystem in UnitSystem.allCases {
                let cylinderSet = CylinderPresetCatalog.cylinderSet(preset: preset, count: .single)
                let table = PlanningTableGenerator.generate(
                    cylinderSet: cylinderSet,
                    unitSystem: unitSystem,
                    preset: preset
                )
                let data = try encodedTable(table)
                let url = snapshotURL(preset: preset, unitSystem: unitSystem)
                if shouldUpdateSnapshots {
                    try FileManager.default.createDirectory(
                        at: tablesDirectory,
                        withIntermediateDirectories: true
                    )
                    try data.write(to: url, options: .atomic)
                } else {
                    guard FileManager.default.fileExists(atPath: url.path) else {
                        Issue.record(
                            "Missing table snapshot \(url.lastPathComponent). Run GOODDIVE_UPDATE_SNAPSHOTS=1 swift test"
                        )
                        continue
                    }
                    let expectedData = try Data(contentsOf: url)
                    let decoder = JSONDecoder()
                    let expected = try decoder.decode(PlanningTable.self, from: expectedData)
                    if expected != table {
                        recordTableDiff(expected: expected, actual: table, file: url.lastPathComponent)
                    }
                    #expect(expected == table)
                }
            }
        }
    }

    private func recordTableDiff(expected: PlanningTable, actual: PlanningTable, file: String) {
        if expected.unitSystem != actual.unitSystem {
            Issue.record("\(file): unitSystem expected \(expected.unitSystem) actual \(actual.unitSystem)")
        }
        if expected.preset != actual.preset {
            Issue.record(
                "\(file): preset expected \(String(describing: expected.preset)) actual \(String(describing: actual.preset))"
            )
        }
        if expected.planningSCR != actual.planningSCR {
            Issue.record("\(file): planningSCR expected \(expected.planningSCR) actual \(actual.planningSCR)")
        }
        if expected.rows.count != actual.rows.count {
            Issue.record("\(file): row count expected \(expected.rows.count) actual \(actual.rows.count)")
            return
        }
        for (e, a) in zip(expected.rows, actual.rows) where e != a {
            Issue.record("\(file): row \(e.maxDepth) expected \(e) actual \(a)")
        }
    }
}
