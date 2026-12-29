import Foundation
import Testing
import GoodDiveDomain
@testable import GoodDiveUI

@Suite("Dive profile presentation")
struct ProfilePresentationTests {
    @Test("Pressure gaps break the series and keep their reason without interpolating")
    func pressureGapsBreakSeries() {
        let samples: [DiveSample] = [
            diveUITestSample(0, depthMetres: 10, pressure: 200),
            diveUITestSample(10, depthMetres: 15, pressure: 190),
            diveUITestSample(20, depthMetres: 12, gap: .noSignal30Seconds),
            diveUITestSample(30, depthMetres: 10, gap: .noSignal30Seconds),
            diveUITestSample(40, depthMetres: 8, pressure: 170),
            diveUITestSample(50, depthMetres: 5, pressure: 165),
        ]
        let profile = DiveProfilePresentation.build(samples: samples, storedGaps: [])

        #expect(profile.depthPoints.count == 6)
        #expect(profile.pressure.segments.count == 2)
        #expect(
            profile.pressure.segments.map { segment in
                segment.map(\.pressure.millibars)
            } == [
                [200_000, 190_000],
                [170_000, 165_000],
            ]
        )
        #expect(profile.pressure.gaps.count == 1)
        let gap = profile.pressure.gaps[0]
        #expect(gap.reason == .noSignal30Seconds)
        #expect(gap.startSampleIndex == 2)
        #expect(gap.endSampleIndex == 3)
        #expect(gap.reasonText == "No signal 30 s")
        #expect(profile.pressure.pressurePointCount == 4)
        #expect(profile.pressure.breaksSeries == true)
    }
    @Test("Stored Pressure gaps are authoritative breaks with their reason")
    func storedPressureGaps() {
        let samples: [DiveSample] = [
            diveUITestSample(0, depthMetres: 10, pressure: 200),
            diveUITestSample(10, depthMetres: 12),
            diveUITestSample(20, depthMetres: 10),
            diveUITestSample(30, depthMetres: 8, pressure: 170),
            diveUITestSample(40, depthMetres: 6, pressure: 160),
        ]
        let storedGap = PressureGap(
            gasSupplyID: UUID(),
            startSampleIndex: 1,
            endSampleIndex: 2,
            reason: .transmitterNotPaired
        )
        let profile = DiveProfilePresentation.build(
            samples: samples,
            storedGaps: [storedGap]
        )
        #expect(profile.pressure.segments.count == 2)
        #expect(profile.pressure.segments[0].map(\.pressure.millibars) == [200_000])
        #expect(profile.pressure.segments[1].map(\.pressure.millibars) == [170_000, 160_000])
        #expect(profile.pressure.gaps.count == 1)
        #expect(profile.pressure.gaps[0].reason == .transmitterNotPaired)
        #expect(profile.pressure.gaps[0].startSampleIndex == 1)
        #expect(profile.pressure.gaps[0].endSampleIndex == 2)
        #expect(profile.pressure.gaps[0].reasonText == "Transmitter not paired")
    }

    @Test("First sample mid-water is anchored at the surface")
    func firstSampleMidWaterAnchoredAtSurface() {
        let samples: [DiveSample] = [
            diveUITestSample(10, depthMetres: 5, pressure: 200),
            diveUITestSample(20, depthMetres: 10, pressure: 190),
            diveUITestSample(30, depthMetres: 8, pressure: 180),
        ]
        let profile = DiveProfilePresentation.build(samples: samples, storedGaps: [])

        #expect(
            profile.depthPoints.map(\.timeMilliseconds)
                == [0, 10_000, 20_000, 30_000]
        )
        #expect(profile.depthPoints.map(\.depth.millimetres) == [0, 5_000, 10_000, 8_000])
        #expect(profile.durationMilliseconds == 30_000)
    }

    @Test("Leading anchor uses the sample cadence, not wall-zero")
    func leadingAnchorUsesSampleCadence() {
        let samples: [DiveSample] = [
            diveUITestSample(30, depthMetres: 5, pressure: 200),
            diveUITestSample(40, depthMetres: 10, pressure: 190),
            diveUITestSample(50, depthMetres: 8, pressure: 180),
        ]
        let profile = DiveProfilePresentation.build(samples: samples, storedGaps: [])

        #expect(
            profile.depthPoints.map(\.timeMilliseconds)
                == [20_000, 30_000, 40_000, 50_000]
        )
        #expect(profile.depthPoints.map(\.depth.millimetres) == [0, 5_000, 10_000, 8_000])
        #expect(profile.durationMilliseconds == 30_000)
    }

    @Test("First sample already at depth 0 is not duplicated")
    func firstSampleAtSurfaceNotDuplicated() {
        let samples: [DiveSample] = [
            diveUITestSample(0, depthMetres: 0, pressure: 200),
            diveUITestSample(10, depthMetres: 10, pressure: 190),
            diveUITestSample(20, depthMetres: 8, pressure: 180),
        ]
        let profile = DiveProfilePresentation.build(samples: samples, storedGaps: [])

        #expect(profile.depthPoints.map(\.timeMilliseconds) == [0, 10_000, 20_000])
        #expect(profile.depthPoints.map(\.depth.millimetres) == [0, 10_000, 8_000])
    }

    @Test("Trailing surface tail closes at the surfacing instant and trims the rest")
    func trailingSurfaceTailTrimmed() {
        let samples: [DiveSample] = [
            diveUITestSample(0, depthMetres: 0, pressure: 200),
            diveUITestSample(10, depthMetres: 5, pressure: 195),
            diveUITestSample(20, depthMetres: 15, pressure: 180),
            diveUITestSample(30, depthMetres: 10, pressure: 175),
            diveUITestSample(40, depthMetres: 0, pressure: 170),
            diveUITestSample(50, depthMetres: 0, pressure: 168),
            diveUITestSample(60, depthMetres: 0, pressure: 165),
        ]
        let profile = DiveProfilePresentation.build(samples: samples, storedGaps: [])

        #expect(
            profile.depthPoints.map(\.timeMilliseconds)
                == [0, 10_000, 20_000, 30_000, 40_000]
        )
        #expect(
            profile.depthPoints.map(\.depth.millimetres)
                == [0, 5_000, 15_000, 10_000, 0]
        )
        #expect(profile.durationMilliseconds == 40_000)
        #expect(profile.maxDepth == Depth(millimetres: 15_000))
        #expect(
            profile.pressure.segments.map { segment in
                segment.map(\.timeMilliseconds)
            } == [[0, 10_000, 20_000, 30_000]]
        )
        #expect(profile.pressure.pressurePointCount == 4)
        #expect(profile.pressure.gaps.isEmpty)
    }

    @Test("Stored Pressure gaps in the trimmed tail disappear and straddling gaps clamp")
    func storedGapsTrimToWindow() {
        let samples: [DiveSample] = [
            diveUITestSample(0, depthMetres: 0, pressure: 200),
            diveUITestSample(10, depthMetres: 10, pressure: 190),
            diveUITestSample(20, depthMetres: 12, pressure: 180),
            diveUITestSample(30, depthMetres: 0, pressure: 170),
            diveUITestSample(40, depthMetres: 0, pressure: 165),
            diveUITestSample(50, depthMetres: 0, pressure: 160),
        ]
        let straddling = PressureGap(
            gasSupplyID: UUID(),
            startSampleIndex: 1,
            endSampleIndex: 4,
            reason: .transmitterNotPaired
        )
        let trailing = PressureGap(
            gasSupplyID: UUID(),
            startSampleIndex: 4,
            endSampleIndex: 5,
            reason: .aiOff
        )
        let profile = DiveProfilePresentation.build(
            samples: samples,
            storedGaps: [trailing, straddling]
        )

        #expect(profile.pressure.segments.count == 1)
        #expect(profile.pressure.segments[0].map(\.pressure.millibars) == [200_000])
        #expect(profile.pressure.gaps.count == 1)
        let gap = profile.pressure.gaps[0]
        #expect(gap.reason == .transmitterNotPaired)
        #expect(gap.startSampleIndex == 1)
        #expect(gap.endSampleIndex == 2)
        #expect(gap.startMilliseconds == 10_000)
        #expect(gap.endMilliseconds == 20_000)
        #expect(profile.pressure.pressurePointCount == 1)
    }

    @Test("Sample Pressure gaps in the trimmed tail are excluded and a straddling gap clamps")
    func sampleGapsTrimToWindow() {
        let samples: [DiveSample] = [
            diveUITestSample(0, depthMetres: 0, pressure: 200),
            diveUITestSample(10, depthMetres: 10, pressure: 190),
            diveUITestSample(20, depthMetres: 10, gap: .noSignal30Seconds),
            diveUITestSample(30, depthMetres: 0, gap: .noSignal30Seconds),
            diveUITestSample(40, depthMetres: 0, gap: .noSignal30Seconds),
        ]
        let profile = DiveProfilePresentation.build(samples: samples, storedGaps: [])

        #expect(profile.pressure.segments.count == 1)
        #expect(profile.pressure.segments[0].map(\.pressure.millibars) == [200_000, 190_000])
        #expect(profile.pressure.gaps.count == 1)
        let gap = profile.pressure.gaps[0]
        #expect(gap.reason == .noSignal30Seconds)
        #expect(gap.startSampleIndex == 2)
        #expect(gap.endSampleIndex == 2)
        #expect(gap.startMilliseconds == 20_000)
        #expect(gap.endMilliseconds == 20_000)
        #expect(profile.depthPoints.map(\.timeMilliseconds) == [0, 10_000, 20_000, 30_000])
        #expect(profile.depthPoints.map(\.depth.millimetres) == [0, 10_000, 10_000, 0])
    }

    @Test("Single in-water sample anchors at the surface one interval earlier")
    func singleInWaterSample() {
        let samples: [DiveSample] = [
            diveUITestSample(10, depthMetres: 10, pressure: 200)
        ]
        let profile = DiveProfilePresentation.build(samples: samples, storedGaps: [])

        #expect(profile.depthPoints.map(\.timeMilliseconds) == [0, 10_000])
        #expect(profile.depthPoints.map(\.depth.millimetres) == [0, 10_000])
        #expect(profile.durationMilliseconds == 10_000)
        #expect(profile.maxDepth == Depth(millimetres: 10_000))
        #expect(profile.pressure.segments.count == 1)
        #expect(profile.pressure.segments[0].map(\.pressure.millibars) == [200_000])
    }

    @Test("Empty samples and samples with no in-water samples present no profile")
    func emptyAndNoInWaterSamples() {
        let storedGap = PressureGap(
            gasSupplyID: UUID(),
            startSampleIndex: 0,
            endSampleIndex: 1,
            reason: .aiOff
        )
        let empty = DiveProfilePresentation.build(samples: [], storedGaps: [storedGap])
        #expect(empty.depthPoints.isEmpty)
        #expect(empty.durationMilliseconds == 0)
        #expect(empty.maxDepth == nil)
        #expect(empty.pressure.isEmpty)

        let surfaceSamples: [DiveSample] = [
            diveUITestSample(0, depthMetres: 0, pressure: 200),
            diveUITestSample(10, depthMetres: 0.75, pressure: 190),
        ]
        let surfaced = DiveProfilePresentation.build(
            samples: surfaceSamples,
            storedGaps: [storedGap]
        )
        #expect(surfaced.depthPoints.isEmpty)
        #expect(surfaced.durationMilliseconds == 0)
        #expect(surfaced.maxDepth == nil)
        #expect(surfaced.pressure.isEmpty)
        #expect(surfaced.pressure.gaps.isEmpty)
    }

    @Test("Dive starting and ending at the surface closes at surfacing and drops the rest of the tail")
    func startsAndEndsAtSurface() {
        let samples: [DiveSample] = [
            diveUITestSample(0, depthMetres: 0, pressure: 200),
            diveUITestSample(10, depthMetres: 10, pressure: 190),
            diveUITestSample(20, depthMetres: 0, pressure: 180),
            diveUITestSample(30, depthMetres: 0, pressure: 175),
        ]
        let profile = DiveProfilePresentation.build(samples: samples, storedGaps: [])

        #expect(profile.depthPoints.map(\.timeMilliseconds) == [0, 10_000, 20_000])
        #expect(profile.depthPoints.map(\.depth.millimetres) == [0, 10_000, 0])
        #expect(profile.durationMilliseconds == 20_000)
        #expect(profile.maxDepth == Depth(millimetres: 10_000))
        #expect(profile.pressure.segments.map { $0.map(\.pressure.millibars) } == [[200_000, 190_000]])
    }

    @Test("First surface sample at the 0.75 m threshold still closes at depth 0")
    func surfacingAtThresholdClosesAtSurface() {
        let samples: [DiveSample] = [
            diveUITestSample(0, depthMetres: 0, pressure: 200),
            diveUITestSample(10, depthMetres: 10, pressure: 190),
            diveUITestSample(20, depthMetres: 0.75, pressure: 180),
            diveUITestSample(30, depthMetres: 0.75, pressure: 175),
        ]
        let profile = DiveProfilePresentation.build(samples: samples, storedGaps: [])

        #expect(profile.depthPoints.map(\.timeMilliseconds) == [0, 10_000, 20_000])
        #expect(profile.depthPoints.map(\.depth.millimetres) == [0, 10_000, 0])
        #expect(profile.durationMilliseconds == 20_000)
        #expect(profile.pressure.segments.map { $0.map(\.pressure.millibars) } == [[200_000, 190_000]])
    }

    @Test("Stream ending in water does not fabricate a surfacing anchor")
    func endsInWaterNoSurfacingAnchor() {
        let samples: [DiveSample] = [
            diveUITestSample(0, depthMetres: 0, pressure: 200),
            diveUITestSample(10, depthMetres: 10, pressure: 190),
            diveUITestSample(20, depthMetres: 8, pressure: 180),
        ]
        let profile = DiveProfilePresentation.build(samples: samples, storedGaps: [])

        #expect(profile.depthPoints.map(\.timeMilliseconds) == [0, 10_000, 20_000])
        #expect(profile.depthPoints.map(\.depth.millimetres) == [0, 10_000, 8_000])
        #expect(profile.durationMilliseconds == 20_000)
        #expect(
            profile.pressure.segments.map { segment in
                segment.map(\.timeMilliseconds)
            } == [[0, 10_000, 20_000]]
        )
    }

    @Test("Mid-dive surface intervals and their gaps stay in the chart")
    func midDiveSurfaceIntervalRetained() {
        let samples: [DiveSample] = [
            diveUITestSample(0, depthMetres: 0, pressure: 200),
            diveUITestSample(10, depthMetres: 5, pressure: 195),
            diveUITestSample(20, depthMetres: 10, pressure: 185),
            diveUITestSample(30, depthMetres: 0, gap: .noSignal30Seconds),
            diveUITestSample(40, depthMetres: 0, gap: .noSignal30Seconds),
            diveUITestSample(50, depthMetres: 8, pressure: 170),
            diveUITestSample(60, depthMetres: 6, pressure: 165),
            diveUITestSample(70, depthMetres: 0, pressure: 160),
            diveUITestSample(80, depthMetres: 0, pressure: 155),
        ]
        let profile = DiveProfilePresentation.build(samples: samples, storedGaps: [])

        #expect(
            profile.depthPoints.map(\.timeMilliseconds)
                == [0, 10_000, 20_000, 30_000, 40_000, 50_000, 60_000, 70_000]
        )
        #expect(
            profile.depthPoints.map(\.depth.millimetres)
                == [0, 5_000, 10_000, 0, 0, 8_000, 6_000, 0]
        )
        #expect(profile.durationMilliseconds == 70_000)
        #expect(profile.maxDepth == Depth(millimetres: 10_000))
        #expect(
            profile.pressure.segments.map { segment in
                segment.map(\.pressure.millibars)
            } == [
                [200_000, 195_000, 185_000],
                [170_000, 165_000],
            ]
        )
        #expect(profile.pressure.gaps.count == 1)
        let gap = profile.pressure.gaps[0]
        #expect(gap.reason == .noSignal30Seconds)
        #expect(gap.startSampleIndex == 3)
        #expect(gap.endSampleIndex == 4)
        #expect(gap.startMilliseconds == 30_000)
        #expect(gap.endMilliseconds == 40_000)
    }

    @Test("Dive with no pressure readings has depth points and an empty pressure series")
    func noPressureReadings() {
        let samples: [DiveSample] = [
            diveUITestSample(0, depthMetres: 0),
            diveUITestSample(10, depthMetres: 10),
            diveUITestSample(20, depthMetres: 0),
        ]
        let profile = DiveProfilePresentation.build(samples: samples, storedGaps: [])

        #expect(profile.depthPoints.map(\.depth.millimetres) == [0, 10_000, 0])
        #expect(profile.durationMilliseconds == 20_000)
        #expect(profile.maxDepth == Depth(millimetres: 10_000))
        #expect(profile.pressure.segments.isEmpty)
        #expect(profile.pressure.gaps.isEmpty)
        #expect(profile.pressure.isEmpty)
    }

    // MARK: Axes and pointer readout

    @Test("Chart domain matches the trimmed depth points and their depth range")
    func chartDomainMatchesTrimmedPoints() {
        let samples: [DiveSample] = [
            diveUITestSample(10, depthMetres: 5, pressure: 200),
            diveUITestSample(20, depthMetres: 10, pressure: 190),
            diveUITestSample(30, depthMetres: 8, pressure: 180),
            diveUITestSample(40, depthMetres: 0, pressure: 175),
            diveUITestSample(50, depthMetres: 0, pressure: 170),
        ]
        let profile = DiveProfilePresentation.build(samples: samples, storedGaps: [])
        let domain = profile.chartDomain
        #expect(domain?.startMilliseconds == 0)
        #expect(domain?.endMilliseconds == 40_000)
        #expect(domain?.durationMilliseconds == 40_000)
        #expect(domain?.maxDepth == Depth(millimetres: 10_000))
        #expect(domain?.elapsedMilliseconds(atFraction: 0.5) == 20_000)
        #expect(domain?.elapsedMilliseconds(atFraction: -1) == 0)
        #expect(domain?.elapsedMilliseconds(atFraction: 2) == 40_000)
        #expect(
            profile.depthAxisTicks(unitSystem: .metric).map(\.depth.millimetres) == [0, 2_500, 5_000, 7_500, 10_000])
    }

    @Test("Empty profile has no domain and no axis ticks")
    func emptyProfileHasNoAxisTicks() {
        let profile = DiveProfilePresentation.build(samples: [], storedGaps: [])
        #expect(profile.chartDomain == nil)
        #expect(profile.timeAxisTicks().isEmpty)
        #expect(profile.depthAxisTicks(unitSystem: .metric).isEmpty)
        #expect(profile.depthAxisTicks(unitSystem: .imperial).isEmpty)
        #expect(profile.pressureAxisTicks(unitSystem: .metric).isEmpty)
        #expect(profile.pressureAxisTicks(unitSystem: .imperial).isEmpty)
    }

    @Test("Time axis ticks suit short, medium, and very long dives")
    func timeAxisTicksByDiveLength() {
        func ticks(durationSeconds: Int64) -> [ProfileTimeTick] {
            let samples: [DiveSample] = [
                diveUITestSample(0, depthMetres: 10),
                diveUITestSample(durationSeconds, depthMetres: 10),
            ]
            let profile = DiveProfilePresentation.build(samples: samples, storedGaps: [])
            return profile.timeAxisTicks()
        }

        let short = ticks(durationSeconds: 30)
        #expect(short.map(\.elapsedMilliseconds) == [0, 10_000, 20_000, 30_000])
        #expect(short.map(\.label) == ["0:00", "0:10", "0:20", "0:30"])

        let medium = ticks(durationSeconds: 70)
        #expect(medium.map(\.elapsedMilliseconds) == [0, 20_000, 40_000, 60_000])
        #expect(medium.map(\.label) == ["0:00", "0:20", "0:40", "1:00"])

        let long = ticks(durationSeconds: 10_800)
        #expect(long.map(\.elapsedMilliseconds) == [0, 3_600_000, 7_200_000, 10_800_000])
        #expect(long.map(\.label) == ["0:00", "1:00:00", "2:00:00", "3:00:00"])
    }

    @Test("Time axis ticks work for a single-sample dive")
    func timeAxisTicksSingleSample() {
        let samples: [DiveSample] = [
            diveUITestSample(10, depthMetres: 10, pressure: 200)
        ]
        let profile = DiveProfilePresentation.build(samples: samples, storedGaps: [])
        let ticks = profile.timeAxisTicks()
        #expect(ticks.map(\.elapsedMilliseconds) == [0, 5_000, 10_000])
        #expect(ticks.map(\.label) == ["0:00", "0:05", "0:10"])
    }

    @Test("Depth axis ticks use the display unit system and start at the surface")
    func depthAxisTicksByUnitSystem() {
        func ticks(depthMetres: Decimal, unitSystem: UnitSystem) -> [ProfileDepthTick] {
            let samples: [DiveSample] = [
                diveUITestSample(0, depthMetres: depthMetres),
                diveUITestSample(30, depthMetres: depthMetres),
            ]
            let profile = DiveProfilePresentation.build(samples: samples, storedGaps: [])
            return profile.depthAxisTicks(unitSystem: unitSystem)
        }

        let metric = ticks(depthMetres: 15, unitSystem: .metric)
        #expect(metric.map(\.depth.millimetres) == [0, 5_000, 10_000, 15_000])
        #expect(metric.map(\.label) == ["0 m", "5 m", "10 m", "15 m"])

        let imperial = ticks(depthMetres: 10, unitSystem: .imperial)
        #expect(imperial.map(\.label) == ["0 ft", "10 ft", "20 ft", "30 ft"])

        let deep = ticks(depthMetres: 100, unitSystem: .metric)
        #expect(deep.map(\.label) == ["0 m", "25 m", "50 m", "75 m", "100 m"])

        let shallow = ticks(depthMetres: Decimal(string: "0.8")!, unitSystem: .metric)
        #expect(shallow.map(\.label) == ["0 m", "0.2 m", "0.4 m", "0.6 m", "0.8 m"])
    }

    @Test("Pressure axis ticks use the display unit system and stay inside the pressure range")
    func pressureAxisTicksByUnitSystem() {
        let samples: [DiveSample] = [
            diveUITestSample(0, depthMetres: 10, pressure: 200),
            diveUITestSample(60, depthMetres: 10, pressure: 150),
        ]
        let profile = DiveProfilePresentation.build(samples: samples, storedGaps: [])

        let metric = profile.pressureAxisTicks(unitSystem: .metric)
        #expect(metric.map(\.label) == ["150 bar", "160 bar", "170 bar", "180 bar", "190 bar", "200 bar"])

        let imperial = profile.pressureAxisTicks(unitSystem: .imperial)
        #expect(imperial.map(\.label) == ["2200 psi", "2400 psi", "2600 psi", "2800 psi"])
        #expect(imperial.allSatisfy { (150_000...200_000).contains($0.pressure.millibars) })
    }

    @Test("Pressure axis ticks handle a single pressure reading")
    func pressureAxisTicksSingleReading() {
        let samples: [DiveSample] = [
            diveUITestSample(0, depthMetres: 10, pressure: 200)
        ]
        let profile = DiveProfilePresentation.build(samples: samples, storedGaps: [])
        let ticks = profile.pressureAxisTicks(unitSystem: .metric)
        #expect(ticks.map(\.pressure.millibars) == [200_000])
        #expect(ticks.map(\.label) == ["200 bar"])
    }

    @Test("Pointer readout interpolates depth between adjacent samples and clamps to the domain")
    func pointerReadoutInterpolatesDepth() {
        let samples: [DiveSample] = [
            diveUITestSample(10, depthMetres: 5, pressure: 200),
            diveUITestSample(20, depthMetres: 10, pressure: 190),
            diveUITestSample(30, depthMetres: 8, pressure: 180),
            diveUITestSample(40, depthMetres: 0, pressure: 170),
        ]
        let profile = DiveProfilePresentation.build(samples: samples, storedGaps: [])

        let midDescent = profile.readout(atElapsedMilliseconds: 15_000)
        #expect(midDescent?.elapsedMilliseconds == 15_000)
        #expect(midDescent?.depth == Depth(millimetres: 7_500))
        #expect(midDescent?.pressure == Pressure(millibars: 195_000))
        #expect(midDescent?.timeText == "0:15")
        #expect(midDescent?.depthText(in: .metric) == "7.5 m")
        #expect(midDescent?.pressureText(in: .metric) == "195 bar")
        #expect(midDescent?.readoutText(in: .metric) == "0:15 · 7.5 m · 195 bar")
        #expect(
            midDescent?.accessibleText(in: .metric)
                == "Time 0:15, Depth 7.5 m, Pressure 195 bar"
        )
        #expect(midDescent?.depthText(in: .imperial) == "25 ft")
        #expect(midDescent?.pressureText(in: .imperial) == "2828 psi")

        let midAscent = profile.readout(atElapsedMilliseconds: 35_000)
        #expect(midAscent?.depth == Depth(millimetres: 4_000))
        #expect(midAscent?.pressure == nil)
        #expect(midAscent?.readoutText(in: .metric) == "0:35 · 4 m")
        #expect(midAscent?.accessibleText(in: .metric) == "Time 0:35, Depth 4 m")

        let beforeStart = profile.readout(atElapsedMilliseconds: -5_000)
        #expect(beforeStart?.elapsedMilliseconds == 0)
        #expect(beforeStart?.depth == Depth(millimetres: 0))
        #expect(beforeStart?.pressure == nil)

        let pastEnd = profile.readout(atElapsedMilliseconds: 90_000)
        #expect(pastEnd?.elapsedMilliseconds == 40_000)
        #expect(pastEnd?.depth == Depth(millimetres: 0))
    }

    @Test("Pointer readout never interpolates pressure across a Pressure gap")
    func pointerReadoutNeverInterpolatesAcrossPressureGap() {
        let samples: [DiveSample] = [
            diveUITestSample(0, depthMetres: 10, pressure: 200),
            diveUITestSample(10, depthMetres: 10, pressure: 190),
            diveUITestSample(20, depthMetres: 10, gap: .noSignal30Seconds),
            diveUITestSample(30, depthMetres: 10, gap: .noSignal30Seconds),
            diveUITestSample(40, depthMetres: 10, pressure: 170),
            diveUITestSample(50, depthMetres: 10, pressure: 160),
        ]
        let profile = DiveProfilePresentation.build(samples: samples, storedGaps: [])

        let beforeGap = profile.readout(atElapsedMilliseconds: 5_000)
        #expect(beforeGap?.pressure == Pressure(millibars: 195_000))
        #expect(beforeGap?.depth == Depth(millimetres: 10_000))

        for elapsed in [15_000, 20_000, 25_000, 30_000, 35_000] {
            let inGap = profile.readout(atElapsedMilliseconds: Int64(elapsed))
            #expect(inGap?.pressure == nil)
            #expect(inGap?.depth == Depth(millimetres: 10_000))
        }

        let afterGap = profile.readout(atElapsedMilliseconds: 45_000)
        #expect(afterGap?.pressure == Pressure(millibars: 165_000))
    }

    @Test("Pointer readout handles empty and single-sample profiles")
    func pointerReadoutEmptyAndSingleSample() {
        let empty = DiveProfilePresentation.build(samples: [], storedGaps: [])
        #expect(empty.readout(atElapsedMilliseconds: 0) == nil)

        let single = DiveProfilePresentation.build(
            samples: [diveUITestSample(10, depthMetres: 10, pressure: 200)],
            storedGaps: []
        )
        let halfway = single.readout(atElapsedMilliseconds: 5_000)
        #expect(halfway?.elapsedMilliseconds == 5_000)
        #expect(halfway?.depth == Depth(millimetres: 5_000))
        #expect(halfway?.pressure == nil)

        let atSample = single.readout(atElapsedMilliseconds: 10_000)
        #expect(atSample?.depth == Depth(millimetres: 10_000))
        #expect(atSample?.pressure == Pressure(millibars: 200_000))
    }
}
