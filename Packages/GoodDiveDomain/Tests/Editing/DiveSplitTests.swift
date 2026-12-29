import Foundation
import Testing
import GoodDiveDomain

private let splitReferenceDate = Date(timeIntervalSince1970: 1_800_000_000)

private func depthSample(_ seconds: Int64, _ depthMetres: Decimal) -> DiveSample {
    DiveSample(
        timeMilliseconds: seconds * 1_000,
        depth: UnitConversion.depth(depthMetres, in: .metres)
    )
}

private func splitStream(
    surfaceCount: Int = 7,
    firstSideCount: Int = 3,
    secondSideCount: Int = 3
) -> [DiveSample] {
    var samples: [DiveSample] = []
    var seconds: Int64 = 10
    for _ in 0..<firstSideCount {
        samples.append(depthSample(seconds, 2))
        seconds += 10
    }
    for _ in 0..<surfaceCount {
        samples.append(depthSample(seconds, 0))
        seconds += 10
    }
    for _ in 0..<secondSideCount {
        samples.append(depthSample(seconds, 3))
        seconds += 10
    }
    return samples
}

@Suite("Dive split")
struct DiveSplitTests {
    @Test("split candidates require a 60 s surface run with at least 3 samples on each side")
    func splitEligibility() {
        let eligible = splitStream()
        let candidates = DiveSplitter.candidates(in: eligible)
        #expect(candidates.count == 1)
        #expect(candidates.first?.splitPoint == DiveSplitPoint(sampleIndex: 10))
        #expect(candidates.first?.surfaceRunStartIndex == 3)
        #expect(candidates.first?.surfaceRunEndIndex == 9)
        #expect(candidates.first?.surfaceDuration == DeviceDuration(seconds: 60))
        #expect(candidates.first?.firstHalfSampleCount == 3)
        #expect(candidates.first?.secondHalfSampleCount == 3)

        // Six surface samples span only 50 s.
        #expect(DiveSplitter.candidates(in: splitStream(surfaceCount: 6)).isEmpty)
        // Fewer than three in-water samples on either side.
        #expect(DiveSplitter.candidates(in: splitStream(firstSideCount: 2)).isEmpty)
        #expect(DiveSplitter.candidates(in: splitStream(secondSideCount: 2)).isEmpty)
    }

    @Test("split discards middle surface samples, re-times the second half and derives a deterministic identity")
    func splitPlan() throws {
        let samples = splitStream()
        let sourceID = UUID(uuidString: "00000000-0000-0000-0000-000000000090")!
        let original = Dive(
            id: UUID(uuidString: "00000000-0000-0000-0000-000000000010")!,
            identityKind: .computerSource,
            sourceRecordIDs: [sourceID],
            createdAt: splitReferenceDate,
            startDateTime: LocalDateTime(storedWallClock: splitReferenceDate),
            unitSystem: .metric,
            waterType: .salt,
            name: "Original",
            notes: "Shared",
            entry: .boat,
            leadership: DiveLeadership(
                role: .instructor,
                personID: UUID(uuidString: "00000000-0000-0000-0000-0000000000c2")!
            ),
            ownRole: .diveLeader,
            logbookRevision: 2
        )
        let events = [
            DiveTimelineEvent(timeMilliseconds: 20_000, payload: "first"),
            DiveTimelineEvent(timeMilliseconds: 60_000, payload: "surface"),
            DiveTimelineEvent(timeMilliseconds: 110_000, payload: "second"),
        ]

        let plan = try DiveSplitter.split(
            dive: original,
            samples: samples,
            events: events,
            at: DiveSplitCandidate(
                splitPoint: DiveSplitPoint(sampleIndex: 10),
                surfaceRunStartIndex: 3,
                surfaceRunEndIndex: 9,
                surfaceDuration: DeviceDuration(seconds: 60),
                firstHalfSampleCount: 3,
                secondHalfSampleCount: 3
            ),
            now: splitReferenceDate.addingTimeInterval(100)
        )

        #expect(plan.firstHalfDive.id == original.id)
        #expect(plan.firstHalfDive.identityKind == .computerSource)
        #expect(plan.secondHalfDive.identityKind == .splitDerived)
        #expect(
            plan.secondHalfDive.id
                == DeterministicUUID.splitDive(
                    originalDiveID: original.id,
                    splitPoint: DiveSplitPoint(sampleIndex: 10)
                )
        )
        #expect(plan.firstHalfDive.sourceRecordIDs == [sourceID])
        #expect(plan.secondHalfDive.sourceRecordIDs == [sourceID])
        #expect(plan.firstHalfDive.startDateTime == original.startDateTime)
        #expect(
            plan.secondHalfDive.startDateTime
                == LocalDateTime(storedWallClock: splitReferenceDate.addingTimeInterval(110)))
        #expect(plan.firstHalfDive.name == "Original")
        #expect(plan.secondHalfDive.name == "Original")
        #expect(plan.firstHalfDive.notes == "Shared")
        #expect(plan.secondHalfDive.notes == "Shared")
        #expect(plan.firstHalfDive.logbookRevision == 2)
        #expect(plan.secondHalfDive.logbookRevision == 2)
        // Both halves keep the correlation context the split inherited.
        #expect(plan.firstHalfDive.leadership == original.leadership)
        #expect(plan.secondHalfDive.leadership == original.leadership)
        #expect(plan.firstHalfDive.ownRole == .diveLeader)
        #expect(plan.secondHalfDive.ownRole == .diveLeader)

        #expect(plan.firstHalfSamples.map(\.timeMilliseconds) == [10_000, 20_000, 30_000])
        #expect(plan.secondHalfSamples.map(\.timeMilliseconds) == [0, 10_000, 20_000])
        #expect(
            plan.secondHalfSamples.map(\.depth) == [
                Depth(millimetres: 3_000), Depth(millimetres: 3_000), Depth(millimetres: 3_000),
            ])
        #expect(plan.firstHalfEvents.map(\.payload) == ["first"])
        #expect(plan.secondHalfEvents.map(\.payload) == ["second"])

        // Halves are independently editable.
        var firstEdited = plan.firstHalfDive
        var secondEdited = plan.secondHalfDive
        firstEdited.name = "First"
        secondEdited.notes = "Second notes"
        #expect(firstEdited.name == "First")
        #expect(secondEdited.name == "Original")
        #expect(firstEdited.notes == "Shared")
        #expect(secondEdited.notes == "Second notes")
    }

    @Test("split rejects points that are not detected surface intervals")
    func rejectsArbitrarySplitPoint() {
        let samples = splitStream()
        let original = Dive(
            id: UUID(uuidString: "00000000-0000-0000-0000-000000000010")!,
            createdAt: splitReferenceDate,
            startDateTime: LocalDateTime(storedWallClock: splitReferenceDate)
        )
        #expect(throws: DiveSplitError.ineligibleSplitPoint(DiveSplitPoint(sampleIndex: 2))) {
            try DiveSplitter.split(
                dive: original,
                samples: samples,
                at: DiveSplitCandidate(
                    splitPoint: DiveSplitPoint(sampleIndex: 2),
                    surfaceRunStartIndex: 0,
                    surfaceRunEndIndex: 1,
                    surfaceDuration: DeviceDuration(seconds: 10),
                    firstHalfSampleCount: 0,
                    secondHalfSampleCount: samples.count - 2
                ),
                now: splitReferenceDate
            )
        }
    }
}
