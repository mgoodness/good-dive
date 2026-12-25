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
}
