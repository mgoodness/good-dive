import Foundation
import Testing
import GoodDiveDomain

private func roundTrip<T: Codable & Equatable>(_ value: T) throws -> T {
    let data = try JSONEncoder().encode(value)
    return try JSONDecoder().decode(T.self, from: data)
}

private let referenceDate = Date(timeIntervalSince1970: 1_800_000_000)

@Suite("Gas and planning model")
struct GasAndPlanningModelTests {
    @Test("gas mixes carry O2/He percentages and an optional preset")
    func gasMixCarriesCompositionAndPreset() throws {
        let nx32 = GasMix(oxygenPercent: Decimal(32), heliumPercent: Decimal(0), preset: .nx32)
        let triox = GasMix(oxygenPercent: Decimal(30), heliumPercent: Decimal(30), preset: .triox30_30)
        let custom = GasMix(oxygenPercent: Decimal(26), heliumPercent: Decimal(12), preset: nil)

        #expect(nx32.oxygenPercent == Decimal(32))
        #expect(nx32.heliumPercent == Decimal(0))
        #expect(nx32.preset == .nx32)
        #expect(triox.preset == .triox30_30)
        #expect(custom.preset == nil)
        #expect(GasMixPreset.normoxicTriox21_35.rawValue == "normoxicTriox21_35")
        #expect(try roundTrip(triox) == triox)
    }

    @Test("cylinders and cylinder sets carry capacity, rated fill, count and valves")
    func cylindersAndCylinderSets() throws {
        let cylinder = Cylinder(
            id: UUID(uuidString: "11111111-1111-1111-1111-111111111111")!,
            name: "AL80",
            waterCapacity: Volume(millilitres: 11_100),
            ratedPressure: Pressure(millibars: 206_843),
            nominalGasVolume: Volume(millilitres: 2_180_000),
            preset: .al80,
            gueTankFactor: GUETankFactor(hundredths: 250)
        )
        let cylinderSet = CylinderSet(
            id: UUID(uuidString: "22222222-2222-2222-2222-222222222222")!,
            label: "D12",
            cylinder: cylinder,
            count: .doubles,
            valveConfiguration: ValveConfiguration(connection: .din, hasIsolationManifold: true)
        )

        #expect(cylinder.gueTankFactor?.value == Decimal(string: "2.5"))
        #expect(cylinder.waterCapacity == Volume(millilitres: 11_100))
        #expect(cylinderSet.cylinder == cylinder)
        #expect(cylinderSet.count == .doubles)
        #expect(cylinderSet.count.cylinderCount == 2)
        #expect(cylinderSet.valveConfiguration.hasIsolationManifold)
        #expect(cylinderSet.valveConfiguration.connection == .din)
        #expect(try roundTrip(cylinderSet) == cylinderSet)
    }

    @Test("transmitters identify a six-digit sender and computer tank slot")
    func transmitterIdentifiesSerialAndSlot() throws {
        let transmitter = Transmitter(
            id: UUID(uuidString: "33333333-3333-3333-3333-333333333333")!,
            serialNumber: "123456",
            tankSlot: .t1,
            createdAt: referenceDate
        )
        #expect(transmitter.serialNumber == "123456")
        #expect(transmitter.tankSlot == .t1)
        #expect(TankSlot.t4.rawValue == 4)
        #expect(try roundTrip(transmitter) == transmitter)
    }

    @Test("gas supplies link a dive, cylinder set, gas mix and optional transmitter")
    func gasSupplyLinksComponents() throws {
        let cylinder = Cylinder(
            name: "11 L",
            waterCapacity: Volume(millilitres: 11_000),
            ratedPressure: Pressure(millibars: 200_000),
            preset: .elevenLitre
        )
        let supply = GasSupply(
            id: UUID(uuidString: "44444444-4444-4444-4444-444444444444")!,
            diveID: UUID(uuidString: "55555555-5555-5555-5555-555555555555")!,
            sourceRecordID: UUID(uuidString: "66666666-6666-6666-6666-666666666666")!,
            role: .primary,
            gasMix: GasMix(oxygenPercent: Decimal(32), heliumPercent: Decimal(0), preset: .nx32),
            cylinderSet: CylinderSet(
                cylinder: cylinder,
                count: .single,
                valveConfiguration: ValveConfiguration(connection: .din, hasIsolationManifold: false)
            ),
            transmitterID: UUID(uuidString: "33333333-3333-3333-3333-333333333333")!,
            createdAt: referenceDate
        )
        #expect(supply.role == .primary)
        #expect(supply.cylinderSet.cylinder == cylinder)
        #expect(supply.gasMix.preset == .nx32)
        #expect(try roundTrip(supply) == supply)
    }

    @Test("pressure gaps preserve the reason and sample range without interpolating")
    func pressureGapsPreserveReasonAndRange() throws {
        let gap = PressureGap(
            id: UUID(uuidString: "77777777-7777-7777-7777-777777777777")!,
            gasSupplyID: UUID(uuidString: "44444444-4444-4444-4444-444444444444")!,
            sourceRecordID: UUID(uuidString: "66666666-6666-6666-6666-666666666666")!,
            startSampleIndex: 120,
            endSampleIndex: 128,
            reason: .aiOff
        )
        #expect(gap.reason == .aiOff)
        #expect(gap.startSampleIndex == 120)
        #expect(gap.endSampleIndex == 128)
        #expect(try roundTrip(gap) == gap)
    }

    @Test("SCR, planning SCR and GUE planning result types are sendable values")
    func scrPlanningAndGasPlanValues() throws {
        let diveSCR = SCR(value: Decimal(string: "18.5")!, unitSystem: .metric)
        #expect(diveSCR.unitSystem == .metric)
        #expect(diveSCR.value == Decimal(string: "18.5")!)

        let planning = PlanningSCR(scr: diveSCR, origin: .recentDiveAggregate)
        #expect(planning.origin == .recentDiveAggregate)
        #expect(try roundTrip(planning) == planning)

        let minimumGas = MinimumGas(
            pressure: Pressure(millibars: 50_000),
            volume: Volume(millilitres: 1_100_000),
            unitSystem: .metric
        )
        let usableGas = UsableGas(
            pressure: Pressure(millibars: 150_000),
            gasRule: .allUsable,
            unitSystem: .metric
        )
        #expect(minimumGas.pressure == Pressure(millibars: 50_000))
        #expect(usableGas.gasRule == .allUsable)
        #expect(GasRule.allCases == [.allUsable, .halfUsable, .thirds])

        let averageDepth = AverageDepth(depth: Depth(millimetres: 18_000))
        let ascentAverage = AscentAverageDepth(depth: Depth(millimetres: 22_500))
        #expect(averageDepth.depth == Depth(millimetres: 18_000))
        #expect(ascentAverage.depth == Depth(millimetres: 22_500))

        let cylinder = Cylinder(
            name: "D12",
            waterCapacity: Volume(millilitres: 12_000),
            ratedPressure: Pressure(millibars: 200_000),
            preset: .twelveLitre
        )
        let plan = GasPlan(
            id: UUID(uuidString: "88888888-8888-8888-8888-888888888888")!,
            createdAt: referenceDate,
            unitSystem: .metric,
            cylinderSet: CylinderSet(
                cylinder: cylinder,
                count: .doubles,
                valveConfiguration: ValveConfiguration(connection: .din, hasIsolationManifold: true)
            ),
            planningSCR: planning,
            gasRule: .allUsable,
            teamSize: 2,
            minimumGas: minimumGas,
            usableGas: usableGas,
            turnPressures: [
                GasRuleTurnPressure(gasRule: .allUsable, pressure: Pressure(millibars: 50_000)),
                GasRuleTurnPressure(gasRule: .halfUsable, pressure: Pressure(millibars: 130_000)),
                GasRuleTurnPressure(gasRule: .thirds, pressure: Pressure(millibars: 150_000)),
            ],
            segments: [
                GasPlanSegment(
                    maxDepth: Depth(millimetres: 30_000),
                    duration: DeviceDuration(seconds: 1_800),
                    averageDepth: averageDepth
                )
            ]
        )
        #expect(plan.unitSystem == .metric)
        #expect(plan.turnPressures.count == 3)
        #expect(plan.segments.first?.averageDepth == averageDepth)
        #expect(try roundTrip(plan) == plan)
    }
}
