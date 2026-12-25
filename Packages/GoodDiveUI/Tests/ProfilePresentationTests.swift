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
            diveUITestSample(10, depthMetres: 10, pressure: 200),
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
}
