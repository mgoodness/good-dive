import Foundation
import Testing
import GoodDiveDomain

private let surfaceIntervalReference = Date(timeIntervalSince1970: 1_800_000_000)

private let utcCalendar: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 0)!
    return calendar
}()

@Suite("Surface interval")
struct SurfaceIntervalTests {
    @Test("surface interval runs from the previous dive's in-water window end to the current dive's start")
    func surfaceIntervalFromPreviousWindowEnd() {
        let previous = Dive(
            id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!,
            createdAt: surfaceIntervalReference,
            startDateTime: LocalDateTime(storedWallClock: Date(timeIntervalSince1970: 1_800_000_000))  // 08:00 UTC
        )
        let previousSamples = [
            DiveSample(timeMilliseconds: 0, depth: Depth(millimetres: 0)),
            DiveSample(timeMilliseconds: 10_000, depth: Depth(millimetres: 20_000)),
            DiveSample(timeMilliseconds: 310_000, depth: Depth(millimetres: 15_000)),
            // Trailing surface samples must not extend the in-water window end.
            DiveSample(timeMilliseconds: 320_000, depth: Depth(millimetres: 0)),
            DiveSample(timeMilliseconds: 900_000, depth: Depth(millimetres: 0)),
        ]
        let current = Dive(
            id: UUID(uuidString: "00000000-0000-0000-0000-000000000002")!,
            createdAt: surfaceIntervalReference,
            startDateTime: LocalDateTime(storedWallClock: Date(timeIntervalSince1970: 1_800_003_600))  // 09:00 UTC
        )

        let interval = SurfaceIntervalCalculator.surfaceInterval(
            previous: previous,
            previousSamples: previousSamples,
            current: current
        )
        #expect(interval?.duration == DeviceDuration(seconds: 3_290))
        #expect(interval?.previousDiveID == previous.id)
        #expect(interval?.currentDiveID == current.id)
        #expect(
            interval?.previousInWaterEnd == LocalDateTime(storedWallClock: Date(timeIntervalSince1970: 1_800_000_310)))
        #expect(interval?.currentStart == current.startDateTime)
    }

    @Test("no surface interval is shown when the preceding dive is not on the same calendar day")
    func sameDayRule() {
        let previous = Dive(
            id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!,
            createdAt: surfaceIntervalReference,
            startDateTime: LocalDateTime(storedWallClock: Date(timeIntervalSince1970: 1_800_000_000))  // 08:00 UTC
        )
        let previousSamples = [
            DiveSample(timeMilliseconds: 10_000, depth: Depth(millimetres: 20_000)),
            DiveSample(timeMilliseconds: 310_000, depth: Depth(millimetres: 15_000)),
        ]
        let nextDay = Dive(
            id: UUID(uuidString: "00000000-0000-0000-0000-000000000002")!,
            createdAt: surfaceIntervalReference,
            startDateTime: LocalDateTime(storedWallClock: Date(timeIntervalSince1970: 1_800_060_000))  // next day
        )
        #expect(
            SurfaceIntervalCalculator.surfaceInterval(
                previous: previous,
                previousSamples: previousSamples,
                current: nextDay
            ) == nil
        )
    }

    @Test("list computes surface intervals only for dives with a preceding same-day dive")
    func listSurfaceIntervals() {
        let first = Dive(
            id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!,
            createdAt: surfaceIntervalReference,
            startDateTime: LocalDateTime(storedWallClock: Date(timeIntervalSince1970: 1_800_000_000))
        )
        let second = Dive(
            id: UUID(uuidString: "00000000-0000-0000-0000-000000000002")!,
            createdAt: surfaceIntervalReference,
            startDateTime: LocalDateTime(storedWallClock: Date(timeIntervalSince1970: 1_800_003_600))
        )
        let third = Dive(
            id: UUID(uuidString: "00000000-0000-0000-0000-000000000003")!,
            createdAt: surfaceIntervalReference,
            startDateTime: LocalDateTime(storedWallClock: Date(timeIntervalSince1970: 1_800_007_200))
        )
        let secondEndOffset: Int64 = 310_000
        let streams = [
            DiveSampleStream(
                dive: second,
                samples: [
                    DiveSample(timeMilliseconds: 10_000, depth: Depth(millimetres: 20_000)),
                    DiveSample(timeMilliseconds: 310_000, depth: Depth(millimetres: 10_000)),
                ]
            ),
            DiveSampleStream(
                dive: first,
                samples: [
                    DiveSample(timeMilliseconds: 10_000, depth: Depth(millimetres: 20_000)),
                    DiveSample(timeMilliseconds: 310_000, depth: Depth(millimetres: 10_000)),
                ]
            ),
            DiveSampleStream(
                dive: third,
                samples: [
                    DiveSample(timeMilliseconds: 10_000, depth: Depth(millimetres: 20_000)),
                    DiveSample(timeMilliseconds: 610_000, depth: Depth(millimetres: 10_000)),
                ]
            ),
        ]

        let intervals = SurfaceIntervalCalculator.surfaceIntervals(
            for: streams
        )
        #expect(intervals.count == 2)
        let byCurrent = Dictionary(uniqueKeysWithValues: intervals.map { ($0.currentDiveID, $0) })
        #expect(byCurrent[first.id] == nil)
        #expect(byCurrent[second.id]?.duration == DeviceDuration(seconds: 3_600 - 310))
        #expect(byCurrent[third.id]?.duration == DeviceDuration(seconds: 3_600 - (Int(secondEndOffset) / 1_000)))
        // The third dive's preceding dive is `second`, whose window ends at +310 s.
        #expect(byCurrent[third.id]?.previousDiveID == second.id)
    }
}
