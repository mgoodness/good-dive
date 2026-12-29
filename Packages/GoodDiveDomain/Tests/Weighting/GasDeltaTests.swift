import Foundation
import Testing
import GoodDiveDomain

@Suite("Weighting gas deltas")
struct GasDeltaTests {
    @Test("SPEC gas densities at 15 C")
    func gasDensitiesFromSpec() {
        #expect(
            WeightingDeltas.gasDensity(for: GasMix(oxygenPercent: 21, heliumPercent: 0, preset: .air))
                == Decimal(string: "1.225")
        )
        #expect(
            WeightingDeltas.gasDensity(for: GasMix(oxygenPercent: 32, heliumPercent: 0, preset: .nx32))
                == Decimal(string: "1.239")
        )
        #expect(
            WeightingDeltas.gasDensity(for: GasMix(oxygenPercent: 18, heliumPercent: 45, preset: .mix18_45))
                == Decimal(string: "0.758")
        )
        // Exact composition without a preset resolves to the same sourced density.
        #expect(
            WeightingDeltas.gasDensity(for: GasMix(oxygenPercent: 32, heliumPercent: 0))
                == Decimal(string: "1.239")
        )
    }

    @Test("ideal-mixing fallback uses O2/N2/He densities at 15 C")
    func idealMixingFallback() {
        #expect(
            WeightingDeltas.gasDensity(for: GasMix(oxygenPercent: 21, heliumPercent: 35, preset: .normoxicTriox21_35))
                == Decimal(string: "0.865")
        )
        #expect(
            WeightingDeltas.gasDensity(for: GasMix(oxygenPercent: 36, heliumPercent: 0, preset: nil))
                == Decimal(string: "1.246")
        )
        #expect(
            WeightingDeltas.gasDensity(for: GasMix(oxygenPercent: 100, heliumPercent: 0, preset: .oxygen))
                == Decimal(string: "1.354")
        )
    }

    @Test("gas mass is water capacity times pressure times density")
    func gasMassWorkedExamples() {
        let al80 = CylinderSet(
            label: "AL80",
            cylinder: Cylinder(
                name: "Catalina S80",
                waterCapacity: Volume(millilitres: 11_100),
                ratedPressure: Pressure(millibars: 207_000),
                preset: .al80
            ),
            count: .single,
            valveConfiguration: ValveConfiguration(connection: .din)
        )
        let air = GasMix(oxygenPercent: 21, heliumPercent: 0, preset: .air)
        let nx32 = GasMix(oxygenPercent: 32, heliumPercent: 0, preset: .nx32)
        let trimix = GasMix(oxygenPercent: 18, heliumPercent: 45, preset: .mix18_45)

        #expect(
            WeightingDeltas.gasMass(gasMix: air, cylinderSet: al80, pressure: Pressure(millibars: 207_000))
                == Mass(grams: 2_815))
        #expect(
            WeightingDeltas.gasMass(gasMix: nx32, cylinderSet: al80, pressure: Pressure(millibars: 207_000))
                == Mass(grams: 2_847))
        #expect(
            WeightingDeltas.gasMass(gasMix: trimix, cylinderSet: al80, pressure: Pressure(millibars: 207_000))
                == Mass(grams: 1_742))
        #expect(
            WeightingDeltas.gasMass(gasMix: air, cylinderSet: al80, pressure: Pressure(millibars: 50_000))
                == Mass(grams: 680))
        #expect(
            WeightingDeltas.gasMass(gasMix: air, cylinderSet: al80, pressure: Pressure(millibars: 34_474))
                == Mass(grams: 469))
        #expect(
            WeightingDeltas.gasMass(gasMix: air, cylinderSet: al80, pressure: Pressure(millibars: 0)) == Mass(grams: 0))
    }

    @Test("gas state resolves full, reserve, empty and explicit pressure")
    func resolvesGasStates() {
        let double = CylinderSet(
            label: "D12",
            cylinder: Cylinder(
                name: "D12",
                waterCapacity: Volume(millilitres: 12_000),
                ratedPressure: Pressure(millibars: 232_000),
                preset: .twelveLitre
            ),
            count: .doubles,
            valveConfiguration: ValveConfiguration(connection: .din, hasIsolationManifold: true)
        )
        let air = GasMix(oxygenPercent: 21, heliumPercent: 0, preset: .air)

        #expect(WeightingDeltas.resolvedPressure(for: .full, cylinderSet: double) == Pressure(millibars: 232_000))
        #expect(
            WeightingDeltas.resolvedPressure(for: .reserve, cylinderSet: double)
                == WeightingConstants.defaultReservePressure)
        #expect(WeightingDeltas.resolvedPressure(for: .empty, cylinderSet: double) == Pressure(millibars: 0))
        #expect(
            WeightingDeltas.resolvedPressure(for: .pressure(Pressure(millibars: 50_000)), cylinderSet: double)
                == Pressure(millibars: 50_000))

        let full = WeightingDeltas.gasMass(gasMix: air, cylinderSet: double, pressure: Pressure(millibars: 232_000))
        #expect(full == Mass(grams: 6_821))
        #expect(
            WeightingDeltas.gasStateDelta(
                gasMix: air,
                anchorGasState: .full,
                targetGasState: .reserve,
                anchorCylinderSet: double,
                targetCylinderSet: double
            ) == Mass(grams: 5_807))
        #expect(
            WeightingDeltas.gasStateDelta(
                gasMix: air,
                anchorGasState: .reserve,
                targetGasState: .full,
                anchorCylinderSet: double,
                targetCylinderSet: double
            ) == Mass(grams: -5_807))
    }

    @Test("gas state delta handles a missing cylinder on either side")
    func gasStateDeltaMissingCylinder() {
        let al80 = CylinderSet(
            label: "AL80",
            cylinder: Cylinder(
                name: "Catalina S80",
                waterCapacity: Volume(millilitres: 11_100),
                ratedPressure: Pressure(millibars: 207_000),
                preset: .al80
            ),
            count: .single,
            valveConfiguration: ValveConfiguration(connection: .din)
        )
        let air = GasMix(oxygenPercent: 21, heliumPercent: 0, preset: .air)
        #expect(
            WeightingDeltas.gasStateDelta(
                gasMix: air,
                anchorGasState: .full,
                targetGasState: .full,
                anchorCylinderSet: nil,
                targetCylinderSet: al80
            ) == Mass(grams: -2_815))
        #expect(
            WeightingDeltas.gasStateDelta(
                gasMix: air,
                anchorGasState: .full,
                targetGasState: .full,
                anchorCylinderSet: al80,
                targetCylinderSet: nil
            ) == Mass(grams: 2_815))
    }
}
