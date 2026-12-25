import Foundation
import Testing
import GoodDiveDomain

@Suite("Golden GUE fixtures")
struct GoldenFixtureTests {
    private let referenceDate = Date(timeIntervalSince1970: 1_800_000_000)

    private func makeSupply(cylinderSet: CylinderSet) -> GasSupply {
        GasSupply(
            role: .primary,
            gasMix: GasMixCatalog.mix(for: .nx32) ?? GasMix(oxygenPercent: 32, heliumPercent: 0),
            cylinderSet: cylinderSet,
            createdAt: referenceDate
        )
    }

    @Test("every manifest entry carries citation, pinned unit system, inputs, expected and basis")
    func manifestSchema() throws {
        let manifest = try GUEFixtureLoader.loadManifest()
        #expect(!manifest.source.isEmpty)
        #expect(!manifest.fixtures.isEmpty)
        for fixture in manifest.fixtures {
            #expect(!fixture.id.isEmpty)
            #expect(fixture.source.contains("[")) // cites a research [S] source id
            #expect(fixture.id.count > 0)
        }
        let ids = manifest.fixtures.map(\.id)
        #expect(Set(ids).count == ids.count)
        #expect(manifest.fixtures.contains { $0.id.contains("d12") })
        #expect(manifest.fixtures.contains { $0.id.contains("al80") })
        #expect(manifest.fixtures.contains { $0.basis == .gueStated })
        #expect(manifest.fixtures.contains { $0.basis == .goodDiveConvention })
        #expect(manifest.fixtures.contains { $0.kind == .scr })
        #expect(manifest.fixtures.contains { $0.kind == .minimumGas })
        #expect(manifest.fixtures.contains { $0.kind == .planningTableRow })
        #expect(manifest.fixtures.contains { $0.kind == .minimumFill })
        #expect(manifest.fixtures.contains { $0.kind == .gasMatching })
        #expect(manifest.fixtures.contains { $0.unitSystem == .metric })
        #expect(manifest.fixtures.contains { $0.unitSystem == .imperial })
    }

    @Test("golden fixtures match the GUE calculations")
    func allFixtures() throws {
        let manifest = try GUEFixtureLoader.loadManifest()
        for fixture in manifest.fixtures {
            switch fixture.kind {
            case .scr:
                try assertSCR(fixture)
            case .minimumGas, .planningTableRow:
                try assertMinimumGas(fixture)
            case .minimumFill:
                try assertMinimumFill(fixture)
            case .gasMatching:
                try assertGasMatching(fixture)
            }
        }
    }

    private func assertSCR(_ fixture: GUEFixture) throws {
        guard let spec = fixture.inputs.cylinder,
              let start = fixture.inputs.startPressure,
              let end = fixture.inputs.endPressure,
              let duration = fixture.inputs.durationSeconds,
              let averageDepth = fixture.inputs.averageDepth
        else {
            Issue.record("\(fixture.id): incomplete SCR inputs")
            return
        }
        let cylinderSet = GUEFixtureLoader.cylinderSet(from: spec, unitSystem: fixture.unitSystem)
        let depth = UnitConversion.depth(averageDepth, in: fixture.unitSystem.depthUnit)
        let startPressure = UnitConversion.pressure(start, in: fixture.unitSystem.pressureUnit)
        let endPressure = UnitConversion.pressure(end, in: fixture.unitSystem.pressureUnit)
        let samples = [
            DiveSample(
                timeMilliseconds: 0,
                depth: depth,
                gasSupplyPressures: [
                    GasSupplyPressureSample(tankSlot: .t1, reading: .pressure(startPressure, battery: .normal))
                ]
            ),
            DiveSample(
                timeMilliseconds: Int64(duration) * 1_000,
                depth: depth,
                gasSupplyPressures: [
                    GasSupplyPressureSample(tankSlot: .t1, reading: .pressure(endPressure, battery: .normal))
                ]
            ),
        ]
        let result = SCRCalculator.calculate(
            DiveSCRInputs(
                diveID: UUID(),
                unitSystem: fixture.unitSystem,
                supplies: [makeSupply(cylinderSet: cylinderSet)],
                samples: samples,
                inWaterWindow: InWaterWindow(segments: [.init(startSampleIndex: 0, endSampleIndex: 1)]),
                primaryTankSlot: .t1
            )
        )
        guard let scr = result.scr else {
            Issue.record("\(fixture.id): expected valid SCR, got \(result.unavailableReasons)")
            return
        }
        if let expectedDisplay = fixture.expected.scrDisplay {
            #expect(scr.displayString == expectedDisplay, "\(fixture.id)")
        }
        if let expectedValue = fixture.expected.scr {
            let difference = scr.value - expectedValue
            #expect(difference > Decimal(string: "-0.0001")! && difference < Decimal(string: "0.0001")!, "\(fixture.id)")
        }
    }

    private func assertMinimumGas(_ fixture: GUEFixture) throws {
        guard let spec = fixture.inputs.cylinder,
              let maxDepth = fixture.inputs.maxDepth
        else {
            Issue.record("\(fixture.id): incomplete Minimum Gas inputs")
            return
        }
        let cylinderSet = GUEFixtureLoader.cylinderSet(from: spec, unitSystem: fixture.unitSystem)
        let depth = UnitConversion.depth(maxDepth, in: fixture.unitSystem.depthUnit)
        let constants = GUEConstants.forUnitSystem(fixture.unitSystem)
        let scr = fixture.inputs.planningSCR ?? constants.defaultPlanningSCR
        let mg = MinimumGasCalculator.calculate(
            maxDepth: depth,
            cylinderSet: cylinderSet,
            perDiverPlanningSCR: scr,
            unitSystem: fixture.unitSystem
        )
        if let expected = fixture.expected.minimumGas {
            #expect(Decimal(mg.pressureNative) == expected, "\(fixture.id)")
        }
        if let expectedVolume = fixture.expected.minimumGasVolume {
            #expect(Decimal(mg.volumeNative) == expectedVolume, "\(fixture.id)")
        }
        if let floorApplied = fixture.expected.floorApplied {
            #expect(mg.floorApplied == floorApplied, "\(fixture.id)")
        }
        if fixture.kind == .planningTableRow {
            let table = PlanningTableGenerator.generate(
                cylinderSet: cylinderSet,
                unitSystem: fixture.unitSystem,
                planningSCR: scr
            )
            guard let row = table.row(atDepth: NSDecimalNumber(decimal: maxDepth).intValue) else {
                Issue.record("\(fixture.id): missing table row at depth \(maxDepth)")
                return
            }
            #expect(row.minimumGas == mg.pressureNative, "\(fixture.id)")
            if let expected = fixture.expected.usableGas {
                #expect(Decimal(row.usableGas) == expected, "\(fixture.id)")
            }
            if let expected = fixture.expected.consumptionPer5Minutes {
                #expect(Decimal(row.consumptionPer5Minutes) == expected, "\(fixture.id)")
            }
            if let expected = fixture.expected.maxGasTimeMinutes {
                #expect(row.maxGasTimeMinutes == expected, "\(fixture.id)")
            }
            if let expected = fixture.expected.turnPressureAll {
                #expect(row.turnPressureAllUsable.map { Decimal($0) } == expected, "\(fixture.id)")
            }
            if let expected = fixture.expected.turnPressureHalf {
                #expect(row.turnPressureHalfUsable.map { Decimal($0) } == expected, "\(fixture.id)")
            }
            if let expected = fixture.expected.turnPressureThirds {
                #expect(row.turnPressureThirds.map { Decimal($0) } == expected, "\(fixture.id)")
            }
            if let expected = fixture.expected.insufficientGas {
                #expect(row.insufficientGas == expected, "\(fixture.id)")
            }
            if let expected = fixture.expected.floorApplied {
                #expect(row.floorApplied == expected, "\(fixture.id)")
            }
        }
    }

    private func assertMinimumFill(_ fixture: GUEFixture) throws {
        guard let gasNeeded = fixture.inputs.gasNeeded,
              let minimumGas = fixture.inputs.minimumGas,
              let rule = fixture.inputs.rule
        else {
            Issue.record("\(fixture.id): incomplete minimum-fill inputs")
            return
        }
        let result = MinimumFillCalculator.calculate(
            gasNeeded: UnitConversion.pressure(gasNeeded, in: fixture.unitSystem.pressureUnit),
            minimumGas: UnitConversion.pressure(minimumGas, in: fixture.unitSystem.pressureUnit),
            rule: rule,
            unitSystem: fixture.unitSystem
        )
        if let expected = fixture.expected.minimumFillPressure {
            #expect(Decimal(result.roundedPressureNative) == expected, "\(fixture.id)")
        }
    }

    private func assertGasMatching(_ fixture: GUEFixture) throws {
        guard let memberSpecs = fixture.inputs.members,
              let rule = fixture.inputs.rule
        else {
            Issue.record("\(fixture.id): incomplete gas-matching inputs")
            return
        }
        let members = memberSpecs.map { spec in
            TeamGasMatchingMember(
                id: UUID(),
                name: spec.name,
                cylinderSet: GUEFixtureLoader.cylinderSet(
                    from: spec.cylinder,
                    unitSystem: fixture.unitSystem
                )
            )
        }
        let result = TeamGasMatching.match(
            members: members,
            rule: rule,
            unitSystem: fixture.unitSystem
        )
        if let expected = fixture.expected.limitingVolume {
            #expect(result.limitingVolumeNative == expected, "\(fixture.id)")
        }
        if let shares = fixture.expected.memberSharePressures {
            for (name, expected) in shares {
                guard let member = members.first(where: { $0.name == name }),
                      let outcome = result.member(id: member.id)
                else {
                    Issue.record("\(fixture.id): missing member \(name)")
                    continue
                }
                #expect(outcome.sharePressureNativeExact == expected, "\(fixture.id) \(name)")
            }
        }
        if let turns = fixture.expected.memberTurnPressures {
            for (name, expected) in turns {
                guard let member = members.first(where: { $0.name == name }),
                      let outcome = result.member(id: member.id)
                else {
                    Issue.record("\(fixture.id): missing member \(name)")
                    continue
                }
                #expect(outcome.turnPressureNative.map { Decimal($0) } == expected, "\(fixture.id) \(name)")
            }
        }
    }
}
