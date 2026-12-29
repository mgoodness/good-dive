import Foundation
import Testing
import GoodDiveDomain

@Suite("SCR")
struct ScrTests {
    private let referenceDate = Date(timeIntervalSince1970: 1_800_000_000)

    private func supply(
        preset: CylinderPreset = .twelveLitre,
        count: CylinderCount = .single,
        role: GasSupplyRole = .primary
    ) -> GasSupply {
        GasSupply(
            role: role,
            gasMix: GasMixCatalog.mix(for: .nx32) ?? GasMix(oxygenPercent: 32, heliumPercent: 0),
            cylinderSet: CylinderSet(
                cylinder: CylinderPresetCatalog.cylinder(for: preset),
                count: count,
                valveConfiguration: ValveConfiguration(connection: .din)
            ),
            createdAt: referenceDate
        )
    }

    private func pressureSample(
        timeMilliseconds: Int64,
        depthMetres: Int = 20,
        pressureBar: Int? = nil,
        gap: PressureGapReason? = nil,
        slot: TankSlot = .t1
    ) -> DiveSample {
        let reading: PressureReading
        if let gap {
            reading = .gap(gap)
        } else if let pressureBar {
            reading = .pressure(
                UnitConversion.pressure(Decimal(pressureBar), in: .bar),
                battery: .normal
            )
        } else {
            reading = .gap(.aiOff)
        }
        return DiveSample(
            timeMilliseconds: timeMilliseconds,
            depth: UnitConversion.depth(Decimal(depthMetres), in: .metres),
            gasSupplyPressures: [GasSupplyPressureSample(tankSlot: slot, reading: reading)]
        )
    }

    @Test("metric GUE worked example: 100 bar in 20 min at 20 m on a 12 L cylinder is 20 L/min")
    func metricWorkedExample() {
        let samples = [
            pressureSample(timeMilliseconds: 0, pressureBar: 200),
            pressureSample(timeMilliseconds: 1_200_000, pressureBar: 100),
        ]
        let result = SCRCalculator.calculate(
            DiveSCRInputs(
                diveID: UUID(),
                unitSystem: .metric,
                supplies: [supply()],
                samples: samples,
                inWaterWindow: InWaterWindow(segments: [.init(startSampleIndex: 0, endSampleIndex: 1)]),
                primaryTankSlot: .t1
            )
        )

        #expect(result.isValid)
        #expect(result.scr?.value == Decimal(20))
        #expect(result.scr?.unitSystem == .metric)
        #expect(result.averageDepth == Depth(millimetres: 20_000))
        #expect(result.duration == DeviceDuration(seconds: 1_200))
        #expect(result.averageATA == Decimal(3))
        #expect(result.unavailableReasons.isEmpty)
        #expect(result.appliedOverrides.isEmpty)
    }

    @Test("imperial GUE example: 2500 psi in 30 min at 60 ft on an AL80 follows depth/33 + 1")
    func imperialWorkedExample() {
        let start = UnitConversion.pressure(Decimal(3_000), in: .psi)
        let end = UnitConversion.pressure(Decimal(500), in: .psi)
        let depth = UnitConversion.depth(Decimal(60), in: .feet)
        let samples = [
            DiveSample(
                timeMilliseconds: 0,
                depth: depth,
                gasSupplyPressures: [
                    GasSupplyPressureSample(tankSlot: .t1, reading: .pressure(start, battery: .normal))
                ]
            ),
            DiveSample(
                timeMilliseconds: 1_800_000,
                depth: depth,
                gasSupplyPressures: [GasSupplyPressureSample(tankSlot: .t1, reading: .pressure(end, battery: .normal))]
            ),
        ]
        let result = SCRCalculator.calculate(
            DiveSCRInputs(
                diveID: UUID(),
                unitSystem: .imperial,
                supplies: [supply(preset: .al80)],
                samples: samples,
                inWaterWindow: InWaterWindow(segments: [.init(startSampleIndex: 0, endSampleIndex: 1)]),
                primaryTankSlot: .t1
            )
        )
        guard let scr = result.scr else {
            Issue.record("Expected a valid SCR")
            return
        }
        #expect(scr.unitSystem == .imperial)
        // GUE's card rounds 60 ft to 3 ATA (0.69 ft³/min); SPEC's exact
        // depth/33 + 1 gives 2.818 ATA and 0.739 ft³/min (display 0.74).
        #expect(scr.displayString == "0.74")
        #expect(scr.value > Decimal(string: "0.739")! && scr.value < Decimal(string: "0.740")!)
    }

    @Test("metric equivalent: 135 bar in 30 min at 20 m on a 12 L cylinder is 18 L/min")
    func metricEquivalentExample() {
        let samples = [
            pressureSample(timeMilliseconds: 0, pressureBar: 200),
            pressureSample(timeMilliseconds: 1_800_000, pressureBar: 65),
        ]
        let result = SCRCalculator.calculate(
            DiveSCRInputs(
                diveID: UUID(),
                unitSystem: .metric,
                supplies: [supply()],
                samples: samples,
                inWaterWindow: InWaterWindow(segments: [.init(startSampleIndex: 0, endSampleIndex: 1)]),
                primaryTankSlot: .t1
            )
        )
        #expect(result.scr?.value == Decimal(18))
        #expect(result.scr?.displayString == "18.0")
    }

    @Test("in-water window ignores surface samples and pressure gaps, and averages in-water depths")
    func inWaterWindowAndPressureGaps() {
        let samples = [
            // Surface sample outside the in-water window.
            pressureSample(timeMilliseconds: 0, depthMetres: 0, pressureBar: 210),
            pressureSample(timeMilliseconds: 100_000, depthMetres: 10, pressureBar: 200),
            // Gap inside the window: no pressure reading, depth still averaged.
            pressureSample(timeMilliseconds: 400_000, depthMetres: 20, gap: .aiOff),
            pressureSample(timeMilliseconds: 700_000, depthMetres: 30, pressureBar: 170),
            // Surface sample after the window.
            pressureSample(timeMilliseconds: 900_000, depthMetres: 0, pressureBar: 150),
        ]
        let result = SCRCalculator.calculate(
            DiveSCRInputs(
                diveID: UUID(),
                unitSystem: .metric,
                supplies: [supply()],
                samples: samples,
                inWaterWindow: InWaterWindow(segments: [.init(startSampleIndex: 1, endSampleIndex: 3)]),
                primaryTankSlot: .t1
            )
        )
        guard let scr = result.scr else {
            Issue.record("Expected valid SCR")
            return
        }
        // Window: 100 s..700 s = 600 s = 10 min, average depth = (10+20+30)/3 = 20 m.
        #expect(result.duration == DeviceDuration(seconds: 600))
        #expect(result.startPressure == UnitConversion.pressure(Decimal(200), in: .bar))
        #expect(result.endPressure == UnitConversion.pressure(Decimal(170), in: .bar))
        #expect(result.averageDepth == Depth(millimetres: 20_000))
        // 30 bar x 12 L = 360 L; / (10 min x 3 ATA) = 12 L/min.
        #expect(scr.value == Decimal(12))
    }

    @Test("multiple in-water segments sum their elapsed time")
    func multipleInWaterSegments() {
        let samples = [
            pressureSample(timeMilliseconds: 0, depthMetres: 10, pressureBar: 200),
            pressureSample(timeMilliseconds: 300_000, depthMetres: 10, pressureBar: 190),
            pressureSample(timeMilliseconds: 600_000, depthMetres: 0, gap: .aiOff),
            pressureSample(timeMilliseconds: 900_000, depthMetres: 10, pressureBar: 180),
            pressureSample(timeMilliseconds: 1_200_000, depthMetres: 10, pressureBar: 170),
        ]
        let result = SCRCalculator.calculate(
            DiveSCRInputs(
                diveID: UUID(),
                unitSystem: .metric,
                supplies: [supply()],
                samples: samples,
                inWaterWindow: InWaterWindow(segments: [
                    .init(startSampleIndex: 0, endSampleIndex: 1),
                    .init(startSampleIndex: 3, endSampleIndex: 4),
                ]),
                primaryTankSlot: .t1
            )
        )
        #expect(result.duration == DeviceDuration(seconds: 600))
        #expect(result.averageDepth == Depth(millimetres: 10_000))
        #expect(result.startPressure == UnitConversion.pressure(Decimal(200), in: .bar))
        #expect(result.endPressure == UnitConversion.pressure(Decimal(170), in: .bar))
    }

    @Test("fallback imported summary average depth is used when there are no depth samples")
    func fallbackAverageDepth() {
        let result = SCRCalculator.calculate(
            DiveSCRInputs(
                diveID: UUID(),
                unitSystem: .metric,
                supplies: [supply()],
                fallbackAverageDepth: Depth(millimetres: 20_000),
                enteredStartPressure: UnitConversion.pressure(Decimal(180), in: .bar),
                enteredEndPressure: UnitConversion.pressure(Decimal(80), in: .bar),
                enteredDuration: DeviceDuration(seconds: 1_200)
            )
        )
        #expect(result.isValid)
        #expect(result.scr?.value == Decimal(20))
        #expect(result.averageDepth == Depth(millimetres: 20_000))
    }

    @Test("manually created dives with entered pressures are eligible")
    func manualDiveEligible() {
        let result = SCRCalculator.calculate(
            DiveSCRInputs(
                diveID: UUID(),
                unitSystem: .metric,
                supplies: [supply()],
                enteredStartPressure: UnitConversion.pressure(Decimal(200), in: .bar),
                enteredEndPressure: UnitConversion.pressure(Decimal(140), in: .bar),
                enteredDuration: DeviceDuration(seconds: 1_800),
                enteredAverageDepth: Depth(millimetres: 30_000)
            )
        )
        #expect(result.isValid)
        // 60 bar x 12 L = 720 L / (30 min x 4 ATA) = 6 L/min.
        #expect(result.scr?.value == Decimal(6))
    }

    @Test("eligibility rejects no primary supply, multiple supplies, non-positive drop and missing data")
    func eligibilityRejections() {
        let baseSamples = [
            pressureSample(timeMilliseconds: 0, pressureBar: 200),
            pressureSample(timeMilliseconds: 600_000, pressureBar: 190),
        ]
        let window = InWaterWindow(segments: [.init(startSampleIndex: 0, endSampleIndex: 1)])

        let noSupply = SCRCalculator.calculate(
            DiveSCRInputs(
                diveID: UUID(),
                unitSystem: .metric,
                supplies: [],
                samples: baseSamples,
                inWaterWindow: window
            )
        )
        #expect(!noSupply.isValid)
        #expect(noSupply.unavailableReasons.contains(.noPrimaryGasSupply))

        let stageOnly = SCRCalculator.calculate(
            DiveSCRInputs(
                diveID: UUID(),
                unitSystem: .metric,
                supplies: [supply(role: .stage)],
                samples: baseSamples,
                inWaterWindow: window
            )
        )
        #expect(!stageOnly.isValid)
        #expect(stageOnly.unavailableReasons.contains(.noPrimaryGasSupply))

        let multiple = SCRCalculator.calculate(
            DiveSCRInputs(
                diveID: UUID(),
                unitSystem: .metric,
                supplies: [supply(), supply(role: .stage)],
                samples: baseSamples,
                inWaterWindow: window
            )
        )
        #expect(!multiple.isValid)
        #expect(multiple.unavailableReasons.contains(.multipleGasSupplies))

        let nonPositiveDropSamples = [
            pressureSample(timeMilliseconds: 0, pressureBar: 100),
            pressureSample(timeMilliseconds: 600_000, pressureBar: 100),
        ]
        let flat = SCRCalculator.calculate(
            DiveSCRInputs(
                diveID: UUID(),
                unitSystem: .metric,
                supplies: [supply()],
                samples: nonPositiveDropSamples,
                inWaterWindow: window
            )
        )
        #expect(!flat.isValid)
        #expect(flat.unavailableReasons.contains(.nonPositivePressureDrop))

        let risingSamples = [
            pressureSample(timeMilliseconds: 0, pressureBar: 100),
            pressureSample(timeMilliseconds: 600_000, pressureBar: 150),
        ]
        let rising = SCRCalculator.calculate(
            DiveSCRInputs(
                diveID: UUID(),
                unitSystem: .metric,
                supplies: [supply()],
                samples: risingSamples,
                inWaterWindow: window
            )
        )
        #expect(rising.unavailableReasons.contains(.nonPositivePressureDrop))

        let noDuration = SCRCalculator.calculate(
            DiveSCRInputs(
                diveID: UUID(),
                unitSystem: .metric,
                supplies: [supply()],
                enteredStartPressure: UnitConversion.pressure(Decimal(200), in: .bar),
                enteredEndPressure: UnitConversion.pressure(Decimal(100), in: .bar),
                enteredAverageDepth: Depth(millimetres: 20_000)
            )
        )
        #expect(!noDuration.isValid)
        #expect(noDuration.unavailableReasons.contains(.missingDuration))

        let zeroDuration = SCRCalculator.calculate(
            DiveSCRInputs(
                diveID: UUID(),
                unitSystem: .metric,
                supplies: [supply()],
                enteredStartPressure: UnitConversion.pressure(Decimal(200), in: .bar),
                enteredEndPressure: UnitConversion.pressure(Decimal(100), in: .bar),
                enteredDuration: DeviceDuration(seconds: 0),
                enteredAverageDepth: Depth(millimetres: 20_000)
            )
        )
        #expect(zeroDuration.unavailableReasons.contains(.nonPositiveDuration))

        let noDepth = SCRCalculator.calculate(
            DiveSCRInputs(
                diveID: UUID(),
                unitSystem: .metric,
                supplies: [supply()],
                enteredStartPressure: UnitConversion.pressure(Decimal(200), in: .bar),
                enteredEndPressure: UnitConversion.pressure(Decimal(100), in: .bar),
                enteredDuration: DeviceDuration(seconds: 1_200)
            )
        )
        #expect(!noDepth.isValid)
        #expect(noDepth.unavailableReasons.contains(.missingDepth))

        let noPressure = SCRCalculator.calculate(
            DiveSCRInputs(
                diveID: UUID(),
                unitSystem: .metric,
                supplies: [supply()],
                enteredDuration: DeviceDuration(seconds: 1_200),
                enteredAverageDepth: Depth(millimetres: 20_000)
            )
        )
        #expect(noPressure.unavailableReasons.contains(.missingPressureReadings))
    }

    @Test("Overrides replace any input with provenance")
    func overridesReplaceInputs() {
        let diveID = UUID()
        let supply = supply()
        let samples = [
            pressureSample(timeMilliseconds: 0, pressureBar: 100),
            pressureSample(timeMilliseconds: 600_000, pressureBar: 90),
        ]
        let overrides = [
            Override(
                targetID: diveID,
                fieldKey: SCRFieldKey.startPressure,
                value: .pressure(UnitConversion.pressure(Decimal(200), in: .bar)),
                source: .userEntered,
                recordedAt: referenceDate
            ),
            Override(
                targetID: diveID,
                fieldKey: "endPressure",
                value: .pressure(UnitConversion.pressure(Decimal(100), in: .bar)),
                source: .userEntered,
                recordedAt: referenceDate.addingTimeInterval(1)
            ),
            Override(
                targetID: diveID,
                fieldKey: SCRFieldKey.duration,
                value: .duration(DeviceDuration(seconds: 1_200)),
                source: .userEntered,
                recordedAt: referenceDate.addingTimeInterval(2)
            ),
            Override(
                targetID: diveID,
                fieldKey: SCRFieldKey.averageDepth,
                value: .depth(UnitConversion.depth(Decimal(20), in: .metres)),
                source: .userEntered,
                recordedAt: referenceDate.addingTimeInterval(3)
            ),
        ]
        let result = SCRCalculator.calculate(
            DiveSCRInputs(
                diveID: diveID,
                unitSystem: .metric,
                supplies: [supply],
                samples: samples,
                inWaterWindow: InWaterWindow(segments: [.init(startSampleIndex: 0, endSampleIndex: 1)]),
                primaryTankSlot: .t1,
                overrides: overrides
            )
        )
        #expect(result.isValid)
        #expect(result.scr?.value == Decimal(20))
        #expect(result.appliedOverrides.count == 4)
        #expect(result.appliedOverrides.allSatisfy { $0.source == .userEntered && $0.targetID == diveID })
        #expect(result.startPressure == UnitConversion.pressure(Decimal(200), in: .bar))
        #expect(result.endPressure == UnitConversion.pressure(Decimal(100), in: .bar))
        #expect(result.averageDepth == Depth(millimetres: 20_000))
    }

    @Test("overrides with the same timestamp resolve deterministically by id")
    func overrideTieBreak() {
        let diveID = UUID()
        let start = UnitConversion.pressure(Decimal(200), in: .bar)
        let end = UnitConversion.pressure(Decimal(100), in: .bar)
        let lowerID = Override(
            id: UUID(uuidString: "00000001-0000-4000-8000-000000000000")!,
            targetID: diveID,
            fieldKey: SCRFieldKey.startPressure,
            value: .pressure(UnitConversion.pressure(Decimal(190), in: .bar)),
            source: .userEntered,
            recordedAt: referenceDate
        )
        let higherID = Override(
            id: UUID(uuidString: "00000002-0000-4000-8000-000000000000")!,
            targetID: diveID,
            fieldKey: SCRFieldKey.startPressure,
            value: .pressure(start),
            source: .userEntered,
            recordedAt: referenceDate
        )
        let result = SCRCalculator.calculate(
            DiveSCRInputs(
                diveID: diveID,
                unitSystem: .metric,
                supplies: [supply()],
                enteredEndPressure: end,
                enteredDuration: DeviceDuration(seconds: 1_200),
                enteredAverageDepth: Depth(millimetres: 20_000),
                overrides: [higherID, lowerID]
            )
        )
        #expect(result.isValid)
        #expect(result.startPressure == start)
        #expect(result.appliedOverrides.count == 1)
        #expect(result.appliedOverrides.first?.id == higherID.id)
        #expect(result.scr?.value == Decimal(20))
    }

    @Test("missing cylinder capacity invalidates SCR")
    func missingCylinderCapacity() {
        let zeroWater = Cylinder(
            name: "Zero",
            waterCapacity: Volume(millilitres: 0),
            ratedPressure: UnitConversion.pressure(Decimal(200), in: .bar),
            preset: .custom
        )
        let metricSupply = GasSupply(
            role: .primary,
            gasMix: GasMix(oxygenPercent: 32, heliumPercent: 0),
            cylinderSet: CylinderSet(
                cylinder: zeroWater,
                count: .single,
                valveConfiguration: ValveConfiguration(connection: .din)
            ),
            createdAt: referenceDate
        )
        let metric = SCRCalculator.calculate(
            DiveSCRInputs(
                diveID: UUID(),
                unitSystem: .metric,
                supplies: [metricSupply],
                enteredStartPressure: UnitConversion.pressure(Decimal(200), in: .bar),
                enteredEndPressure: UnitConversion.pressure(Decimal(100), in: .bar),
                enteredDuration: DeviceDuration(seconds: 1_200),
                enteredAverageDepth: Depth(millimetres: 20_000)
            )
        )
        #expect(!metric.isValid)
        #expect(metric.unavailableReasons.contains(.missingCylinderCapacity))

        let zeroFactor = Cylinder(
            name: "Zero TF",
            waterCapacity: Volume(millilitres: 11_100),
            ratedPressure: UnitConversion.pressure(Decimal(3_000), in: .psi),
            preset: .custom,
            gueTankFactor: GUETankFactor(hundredths: 0)
        )
        let imperialSupply = GasSupply(
            role: .primary,
            gasMix: GasMix(oxygenPercent: 32, heliumPercent: 0),
            cylinderSet: CylinderSet(
                cylinder: zeroFactor,
                count: .single,
                valveConfiguration: ValveConfiguration(connection: .yoke)
            ),
            createdAt: referenceDate
        )
        let imperial = SCRCalculator.calculate(
            DiveSCRInputs(
                diveID: UUID(),
                unitSystem: .imperial,
                supplies: [imperialSupply],
                enteredStartPressure: UnitConversion.pressure(Decimal(3_000), in: .psi),
                enteredEndPressure: UnitConversion.pressure(Decimal(2_000), in: .psi),
                enteredDuration: DeviceDuration(seconds: 1_200),
                enteredAverageDepth: UnitConversion.depth(Decimal(60), in: .feet)
            )
        )
        #expect(!imperial.isValid)
        #expect(imperial.unavailableReasons.contains(.missingCylinderCapacity))
    }

    @Test("a direct SCR Override makes a multi-supply dive valid")
    func directSCROverride() {
        let diveID = UUID()
        let override = Override(
            targetID: diveID,
            fieldKey: SCRFieldKey.scr,
            value: .number(Decimal(string: "17.5")!),
            source: .userEntered,
            recordedAt: referenceDate
        )
        let result = SCRCalculator.calculate(
            DiveSCRInputs(
                diveID: diveID,
                unitSystem: .metric,
                supplies: [supply(), supply(role: .stage)],
                overrides: [override]
            )
        )
        #expect(result.isValid)
        #expect(result.scr?.value == Decimal(string: "17.5")!)
        #expect(result.scr?.unitSystem == .metric)
        #expect(result.appliedOverrides == [override])
    }

    @Test("SCR threshold bands are informational only")
    func thresholdBands() {
        #expect(SCR(value: Decimal(13), unitSystem: .metric).thresholdBand == .good)
        #expect(SCR(value: Decimal(18), unitSystem: .metric).thresholdBand == .average)
        #expect(SCR(value: Decimal(22), unitSystem: .metric).thresholdBand == .poor)
        #expect(SCR(value: Decimal(9), unitSystem: .metric).thresholdBand == .unclassified)
        #expect(SCR(value: Decimal(30), unitSystem: .metric).thresholdBand == .unclassified)
        #expect(SCR(value: Decimal(string: "0.6")!, unitSystem: .imperial).thresholdBand == .good)
        #expect(SCR(value: Decimal(string: "0.85")!, unitSystem: .imperial).thresholdBand == .average)
        #expect(SCR(value: Decimal(string: "1.2")!, unitSystem: .imperial).thresholdBand == .poor)
    }

    @Test("display formatting rounds metric to 1 dp and imperial to 2 dp")
    func displayRounding() {
        let metric = SCR(value: Decimal(string: "18.55")!, unitSystem: .metric)
        #expect(metric.displayString == "18.6")
        let metricRound = SCR(value: Decimal(string: "18.44")!, unitSystem: .metric)
        #expect(metricRound.displayString == "18.4")
        let imperial = SCR(value: Decimal(string: "0.694444")!, unitSystem: .imperial)
        #expect(imperial.displayString == "0.69")
        let imperialRound = SCR(value: Decimal(string: "0.696")!, unitSystem: .imperial)
        #expect(imperialRound.displayString == "0.70")
        #expect(SCR(value: Decimal(20), unitSystem: .metric).displayValue == Decimal(20))
        #expect(SCR(value: Decimal(string: "0.75")!, unitSystem: .imperial).displayValue == Decimal(string: "0.75")!)
    }
}
