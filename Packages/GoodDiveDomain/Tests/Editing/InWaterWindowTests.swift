import Foundation
import Testing
import GoodDiveDomain

private let editingReferenceDate = Date(timeIntervalSince1970: 1_800_000_000)

private func sample(
    _ seconds: Int64,
    _ depthMetres: Decimal,
    temperatureCelsius: Decimal? = nil,
    startPressureBar: Decimal? = nil,
    endPressureBar: Decimal? = nil
) -> DiveSample {
    var pressures: [GasSupplyPressureSample] = []
    if let startPressureBar {
        pressures.append(
            GasSupplyPressureSample(
                tankSlot: .t1,
                reading: .pressure(
                    UnitConversion.pressure(startPressureBar, in: .bar),
                    battery: .normal
                )
            )
        )
    } else if let endPressureBar {
        pressures.append(
            GasSupplyPressureSample(
                tankSlot: .t1,
                reading: .pressure(
                    UnitConversion.pressure(endPressureBar, in: .bar),
                    battery: .normal
                )
            )
        )
    }
    return DiveSample(
        timeMilliseconds: seconds * 1_000,
        depth: UnitConversion.depth(depthMetres, in: .metres),
        temperature: temperatureCelsius.map { UnitConversion.temperature($0, in: .celsius) },
        gasSupplyPressures: pressures
    )
}

@Suite("In-water window and derived dive values")
struct InWaterWindowTests {
    @Test("window selects samples deeper than 0.75 m and derived values ignore surface samples and mid-dive gaps")
    func windowAndDerivedValues() {
        let samples = [
            sample(0, 0, temperatureCelsius: 30, startPressureBar: 210),
            sample(10, Decimal(string: "2")!, temperatureCelsius: 24, startPressureBar: 200),
            sample(15, 6, temperatureCelsius: 26),
            sample(25, 0, temperatureCelsius: 31, endPressureBar: 205),
            sample(30, 0, temperatureCelsius: 32),
            sample(40, 4, temperatureCelsius: 22),
            sample(50, 8, temperatureCelsius: nil, endPressureBar: 150),
            sample(60, 0, temperatureCelsius: 33, endPressureBar: 140),
        ]

        let summary = InWaterWindowCalculator.summary(
            samples: samples,
            diveID: UUID(uuidString: "00000000-0000-0000-0000-000000000038")!,
            unitSystem: .metric
        )

        #expect(
            summary.inWaterWindow.segments == [
                InWaterWindow.Segment(startSampleIndex: 1, endSampleIndex: 2),
                InWaterWindow.Segment(startSampleIndex: 5, endSampleIndex: 6),
            ])
        // Segments span 5 s + 10 s = 15 s; the mid-dive surface gap is excluded.
        #expect(summary.duration == DeviceDuration(seconds: 15))
        // Trapezoidal mean: ((2+6)/2*5 + (4+8)/2*10) / 15 = 5.333 m.
        #expect(summary.averageDepth == Depth(millimetres: 5_333))
        #expect(summary.minimumTemperature == Temperature(centidegreesCelsius: 2_200))
        #expect(summary.maximumTemperature == Temperature(centidegreesCelsius: 2_600))
        #expect(summary.meanTemperature == Temperature(centidegreesCelsius: 2_400))
        // Tank readings outside the window (210 bar at t=0, 140 bar at t=60) are ignored.
        #expect(summary.gasSupplyStartPressure == Pressure(millibars: 200_000))
        #expect(summary.gasSupplyEndPressure == Pressure(millibars: 150_000))
    }

    @Test("threshold is strict: 0.75 m is surface and 0.751 m is in-water")
    func thresholdBoundary() {
        let samples = [
            DiveSample(timeMilliseconds: 0, depth: Depth(millimetres: 750)),
            DiveSample(timeMilliseconds: 10_000, depth: Depth(millimetres: 751)),
            DiveSample(timeMilliseconds: 20_000, depth: Depth(millimetres: 750)),
        ]
        let window = InWaterWindowCalculator.window(for: samples)
        #expect(window.segments == [.init(startSampleIndex: 1, endSampleIndex: 1)])
    }

    @Test("device duration is retained and flagged when it differs from in-water duration")
    func deviceDurationDiffers() {
        let samples = [
            sample(0, 20),
            sample(10, 20),
            sample(20, 0),
        ]
        let id = UUID(uuidString: "00000000-0000-0000-0000-000000000038")!
        let matching = InWaterWindowCalculator.summary(
            samples: samples,
            deviceDuration: DeviceDuration(seconds: 10),
            diveID: id,
            unitSystem: .metric
        )
        #expect(matching.duration == DeviceDuration(seconds: 10))
        #expect(matching.deviceDuration == DeviceDuration(seconds: 10))
        #expect(!matching.deviceDurationDiffers)

        let differing = InWaterWindowCalculator.summary(
            samples: samples,
            deviceDuration: DeviceDuration(seconds: 30),
            diveID: id,
            unitSystem: .metric
        )
        #expect(differing.duration == DeviceDuration(seconds: 10))
        #expect(differing.deviceDuration == DeviceDuration(seconds: 30))
        #expect(differing.deviceDurationDiffers)

        let absent = InWaterWindowCalculator.summary(
            samples: samples,
            diveID: id,
            unitSystem: .metric
        )
        #expect(!absent.deviceDurationDiffers)
    }

    @Test("SCR uses in-water duration, trapezoidal average depth and in-water pressures only")
    func scrOverInWaterWindow() {
        let supply = GasSupply(
            role: .primary,
            gasMix: GasMix(oxygenPercent: 32, heliumPercent: 0),
            cylinderSet: CylinderSet(
                cylinder: CylinderPresetCatalog.cylinder(for: .twelveLitre),
                count: .single,
                valveConfiguration: ValveConfiguration(connection: .din)
            ),
            createdAt: editingReferenceDate
        )
        let samples = [
            sample(0, 0, startPressureBar: 250),
            sample(10, 20, startPressureBar: 200),
            sample(610, 20),
            sample(620, 0, startPressureBar: 50),
            sample(630, 0),
            sample(1_210, 20),
            sample(1_810, 20, endPressureBar: 100),
            sample(1_820, 0, endPressureBar: 10),
        ]

        let summary = InWaterWindowCalculator.summary(
            samples: samples,
            diveID: UUID(uuidString: "00000000-0000-0000-0000-000000000038")!,
            unitSystem: .metric,
            supplies: [supply]
        )

        #expect(summary.duration == DeviceDuration(seconds: 1_200))
        #expect(summary.averageDepth == Depth(millimetres: 20_000))
        #expect(summary.scrResult.scr?.value == Decimal(20))
        #expect(summary.scrResult.startPressure == Pressure(millibars: 200_000))
        #expect(summary.scrResult.endPressure == Pressure(millibars: 100_000))
        #expect(summary.scrResult.unavailableReasons.isEmpty)
    }
}
