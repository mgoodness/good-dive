import Foundation
import Testing
import GoodDiveDomain

@Suite("Team gas matching")
struct GasMatchingTests {
    private func customSet(
        name: String,
        waterLitres: Decimal,
        ratedPressure: Decimal,
        pressureUnit: PressureUnit,
        tankFactor: Decimal,
        count: CylinderCount = .single
    ) -> CylinderSet {
        CylinderSet(
            label: name,
            cylinder: Cylinder(
                name: name,
                waterCapacity: UnitConversion.volume(waterLitres, in: .litres),
                ratedPressure: UnitConversion.pressure(ratedPressure, in: pressureUnit),
                preset: .custom,
                gueTankFactor: GUETankFactor(
                    hundredths: NSDecimalNumber(decimal: tankFactor * Decimal(100)).intValue
                )
            ),
            count: count,
            valveConfiguration: ValveConfiguration(connection: .din)
        )
    }

    @Test("GUE imperial example: twin 95s limit twin 121s by volume")
    func imperialDissimilarMatching() {
        let twin95 = customSet(
            name: "Twin 95",
            waterLitres: Decimal(string: "11.1")!,
            ratedPressure: Decimal(3_600),
            pressureUnit: .psi,
            tankFactor: Decimal(string: "3.5")!,
            count: .doubles
        )
        let twin121 = customSet(
            name: "Twin 121",
            waterLitres: Decimal(string: "14.2")!,
            ratedPressure: Decimal(3_000),
            pressureUnit: .psi,
            tankFactor: Decimal(string: "4.5")!,
            count: .doubles
        )
        let memberA = TeamGasMatchingMember(
            id: UUID(uuidString: "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa")!,
            name: "A",
            cylinderSet: twin95
        )
        let memberB = TeamGasMatchingMember(
            id: UUID(uuidString: "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb")!,
            name: "B",
            cylinderSet: twin121
        )

        let result = TeamGasMatching.match(
            members: [memberA, memberB],
            rule: .thirds,
            unitSystem: .imperial
        )

        #expect(result.unitSystem == .imperial)
        #expect(result.limitingMemberID == memberA.id)
        #expect(result.limitingVolumeNative == Decimal(84))

        let resultA = result.member(id: memberA.id)
        let resultB = result.member(id: memberB.id)
        #expect(resultA?.sharePressureNativeExact == Decimal(1_200))
        #expect(resultA?.turnPressureNative == 2_400)
        #expect(resultB?.turnPressureNative == 2_100)
        if let share = resultB?.sharePressureNativeExact {
            #expect(share > Decimal(string: "933.33")!)
            #expect(share < Decimal(string: "933.34")!)
        } else {
            Issue.record("Missing member B share pressure")
        }
    }

    @Test("GUE metric example: 12 L @ 180 bar limits 15 L @ 150 bar by volume")
    func metricDissimilarMatching() {
        let twelve = customSet(
            name: "12 L",
            waterLitres: Decimal(12),
            ratedPressure: Decimal(180),
            pressureUnit: .bar,
            tankFactor: Decimal(1)
        )
        let fifteen = customSet(
            name: "15 L",
            waterLitres: Decimal(15),
            ratedPressure: Decimal(150),
            pressureUnit: .bar,
            tankFactor: Decimal(1)
        )
        let memberA = TeamGasMatchingMember(
            id: UUID(uuidString: "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa")!,
            name: "A",
            cylinderSet: twelve
        )
        let memberB = TeamGasMatchingMember(
            id: UUID(uuidString: "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb")!,
            name: "B",
            cylinderSet: fifteen
        )

        let result = TeamGasMatching.match(
            members: [memberA, memberB],
            rule: .thirds,
            unitSystem: .metric
        )

        #expect(result.limitingMemberID == memberA.id)
        #expect(result.limitingVolumeNative == Decimal(720))
        #expect(result.member(id: memberA.id)?.sharePressureNativeExact == Decimal(60))
        #expect(result.member(id: memberB.id)?.sharePressureNativeExact == Decimal(48))
        #expect(result.member(id: memberA.id)?.turnPressureNative == 120)
        #expect(result.member(id: memberB.id)?.turnPressureNative == 110)
    }

    @Test("GUE Fundamentals half-rule exercise with minimum gas per diver")
    func fundamentalsHalfRuleExercise() {
        let d12 = CylinderPresetCatalog.cylinderSet(preset: .twelveLitre, count: .doubles)
        let d15 = CylinderPresetCatalog.cylinderSet(preset: .fifteenLitre, count: .doubles)
        let memberA = TeamGasMatchingMember(
            id: UUID(uuidString: "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa")!,
            name: "A",
            cylinderSet: d12,
            minimumGas: UnitConversion.pressure(Decimal(50), in: .bar)
        )
        let memberB = TeamGasMatchingMember(
            id: UUID(uuidString: "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb")!,
            name: "B",
            cylinderSet: d15,
            minimumGas: UnitConversion.pressure(Decimal(40), in: .bar)
        )

        let result = TeamGasMatching.match(
            members: [memberA, memberB],
            rule: .halfUsable,
            unitSystem: .metric
        )

        #expect(result.limitingVolumeNative == Decimal(1_800))
        #expect(result.member(id: memberA.id)?.sharePressureNativeExact == Decimal(75))
        #expect(result.member(id: memberA.id)?.turnPressureNative == 130)
        #expect(result.member(id: memberB.id)?.sharePressureNativeExact == Decimal(60))
        #expect(result.member(id: memberB.id)?.turnPressureNative == 140)
    }

    @Test("equal-volume members break the limiting tie deterministically by id")
    func limitingTieBreak() {
        let cylinder = customSet(
            name: "12 L",
            waterLitres: Decimal(12),
            ratedPressure: Decimal(180),
            pressureUnit: .bar,
            tankFactor: Decimal(1)
        )
        let highID = TeamGasMatchingMember(
            id: UUID(uuidString: "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb")!,
            name: "high",
            cylinderSet: cylinder
        )
        let lowID = TeamGasMatchingMember(
            id: UUID(uuidString: "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa")!,
            name: "low",
            cylinderSet: cylinder
        )
        let result = TeamGasMatching.match(
            members: [highID, lowID],
            rule: .thirds,
            unitSystem: .metric
        )
        #expect(result.limitingMemberID == lowID.id)
        #expect(result.member(id: lowID.id)?.turnPressureNative == 120)
        #expect(result.member(id: highID.id)?.turnPressureNative == 120)
    }

    @Test("pressure and volume round-trip through cylinder conversion")
    func pressureVolumeRoundTrips() {
        let metricSets: [CylinderSet] = [
            CylinderPresetCatalog.cylinderSet(preset: .twelveLitre, count: .single),
            CylinderPresetCatalog.cylinderSet(preset: .twelveLitre, count: .doubles),
            CylinderPresetCatalog.cylinderSet(preset: .al80, count: .single),
        ]
        for set in metricSets {
            let pressure = set.cylinder.ratedPressure
            let volume = CylinderGasConversion.volume(
                forPressure: pressure,
                cylinderSet: set,
                unitSystem: .metric
            )
            let back = CylinderGasConversion.pressure(
                forVolume: volume,
                cylinderSet: set,
                unitSystem: .metric
            )
            #expect(back == pressure)
        }

        let imperialSets: [CylinderSet] = [
            CylinderPresetCatalog.cylinderSet(preset: .al80, count: .single),
            CylinderPresetCatalog.cylinderSet(preset: .al80, count: .doubles),
            CylinderPresetCatalog.cylinderSet(preset: .hp100, count: .single),
            CylinderPresetCatalog.cylinderSet(preset: .lp104, count: .doubles),
        ]
        for set in imperialSets {
            let pressure = set.cylinder.ratedPressure
            let volume = CylinderGasConversion.volume(
                forPressure: pressure,
                cylinderSet: set,
                unitSystem: .imperial
            )
            let back = CylinderGasConversion.pressure(
                forVolume: volume,
                cylinderSet: set,
                unitSystem: .imperial
            )
            #expect(back == pressure)
        }

        // D12 at 200 bar holds 4800 L free gas.
        let d12 = CylinderPresetCatalog.cylinderSet(preset: .twelveLitre, count: .doubles)
        let d12Volume = CylinderGasConversion.volume(
            forPressure: UnitConversion.pressure(Decimal(200), in: .bar),
            cylinderSet: d12,
            unitSystem: .metric
        )
        #expect(d12Volume == Volume(millilitres: 4_800_000))

        // AL80 at 3000 psi with GUE tank factor 2.5 holds 75 ft³.
        let al80 = CylinderPresetCatalog.cylinderSet(preset: .al80, count: .single)
        let al80Volume = CylinderGasConversion.volume(
            forPressure: UnitConversion.pressure(Decimal(3_000), in: .psi),
            cylinderSet: al80,
            unitSystem: .imperial
        )
        #expect(al80Volume == UnitConversion.volume(Decimal(75), in: .cubicFeet))
    }
}
