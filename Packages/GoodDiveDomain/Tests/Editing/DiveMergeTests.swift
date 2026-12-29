import Foundation
import Testing
import GoodDiveDomain

private let mergeReferenceDate = Date(timeIntervalSince1970: 1_800_000_000)

private func mergeSample(_ seconds: Int64, _ depthMetres: Decimal) -> DiveSample {
    DiveSample(
        timeMilliseconds: seconds * 1_000,
        depth: UnitConversion.depth(depthMetres, in: .metres)
    )
}

@Suite("Dive merge")
struct DiveMergeTests {
    @Test("samples concatenate chronologically, re-time later dives and insert depth-0 seam samples")
    func mergeSamplesAndSeam() throws {
        let sourceA = UUID(uuidString: "00000000-0000-0000-0000-0000000000a1")!
        let sourceB = UUID(uuidString: "00000000-0000-0000-0000-0000000000b2")!
        let diveA = Dive(
            id: sourceA,
            identityKind: .computerSource,
            sourceRecordIDs: [sourceA],
            createdAt: mergeReferenceDate,
            startDateTime: LocalDateTime(storedWallClock: mergeReferenceDate),
            name: "First",
            notes: "",
            leadership: DiveLeadership(
                role: .diveLeader,
                personID: UUID(uuidString: "00000000-0000-0000-0000-0000000000c1")!
            ),
            logbookRevision: 1
        )
        let diveB = Dive(
            id: sourceB,
            identityKind: .computerSource,
            sourceRecordIDs: [sourceB],
            createdAt: mergeReferenceDate.addingTimeInterval(10),
            startDateTime: LocalDateTime(storedWallClock: mergeReferenceDate.addingTimeInterval(120)),
            name: "Second",
            notes: "Filled from absorbed",
            entry: .boat,
            ownRole: .student,
            logbookRevision: 4
        )
        let plan = try DiveMerger.merge(
            [
                DiveSampleStream(
                    dive: diveB,
                    samples: [
                        mergeSample(10, 3),
                        mergeSample(20, 4),
                    ]),
                DiveSampleStream(
                    dive: diveA,
                    samples: [
                        mergeSample(10, 2),
                        mergeSample(20, 1.2),
                    ]),
            ],
            now: mergeReferenceDate.addingTimeInterval(200)
        )

        #expect(plan.mergedDive.id == diveA.id)
        #expect(plan.mergedDive.identityKind == .computerSource)
        #expect(plan.mergedDive.startDateTime == diveA.startDateTime)
        #expect(plan.mergedDive.createdAt == diveA.createdAt)
        #expect(plan.mergedDive.name == "First")
        #expect(plan.mergedDive.notes == "Filled from absorbed")
        #expect(plan.mergedDive.entry == .boat)
        // The earliest dive's leadership wins; the absorbed dive fills Own role.
        #expect(plan.mergedDive.leadership == diveA.leadership)
        #expect(plan.mergedDive.ownRole == .student)
        #expect(plan.metadataPlan.mergedMetadata.leadership == diveA.leadership)
        #expect(plan.mergedDive.logbookRevision == 1)
        #expect(plan.mergedDive.sourceRecordIDs == [sourceA, sourceB].sorted { $0.uuidString < $1.uuidString })

        // B is re-timed by +120 s: local 10 s -> 130 s, 20 s -> 140 s.
        // Seam gap 130 - 20 = 110 s > 60 s and previous depth 1.2 m < 5 m,
        // so depth-0 samples land 20 s inside each edge (40 s and 110 s).
        #expect(plan.samples.map(\.timeMilliseconds) == [10_000, 20_000, 40_000, 110_000, 130_000, 140_000])
        #expect(
            plan.samples.map(\.depth) == [
                Depth(millimetres: 2_000),
                Depth(millimetres: 1_200),
                Depth(millimetres: 0),
                Depth(millimetres: 0),
                Depth(millimetres: 3_000),
                Depth(millimetres: 4_000),
            ])

        #expect(plan.tombstones.count == 1)
        #expect(plan.tombstones.first?.absorbedDiveID == diveB.id)
        #expect(plan.tombstones.first?.mergedIntoDiveID == diveA.id)
        #expect(plan.tombstones.first?.createdAt == mergeReferenceDate.addingTimeInterval(200))
        #expect(plan.aliases.contains { $0.sourceIdentity == diveB.id && $0.resolvedDiveIDs == [diveA.id] })
        #expect(plan.aliases.contains { $0.sourceIdentity == sourceB && $0.resolvedDiveIDs == [diveA.id] })
        #expect(plan.aliases.allSatisfy { $0.kind == .mergedIntoPrimary })
    }

    @Test("no seam samples are inserted when the gap is short or the previous sample is 5 m or deeper")
    func seamConditions() throws {
        let sourceA = UUID(uuidString: "00000000-0000-0000-0000-0000000000a1")!
        let sourceB = UUID(uuidString: "00000000-0000-0000-0000-0000000000b2")!
        let baseA = Dive(
            id: sourceA,
            identityKind: .computerSource,
            sourceRecordIDs: [sourceA],
            createdAt: mergeReferenceDate,
            startDateTime: LocalDateTime(storedWallClock: mergeReferenceDate)
        )

        // Gap 50 s: 40 s start + 30 s local = 70 s vs previous 20 s -> no insertion.
        let closeB = Dive(
            id: sourceB,
            identityKind: .computerSource,
            sourceRecordIDs: [sourceB],
            createdAt: mergeReferenceDate,
            startDateTime: LocalDateTime(storedWallClock: mergeReferenceDate.addingTimeInterval(40))
        )
        let closeGap = try DiveMerger.merge(
            [
                DiveSampleStream(dive: baseA, samples: [mergeSample(20, 1.2)]),
                DiveSampleStream(dive: closeB, samples: [mergeSample(30, 3)]),
            ],
            now: mergeReferenceDate
        )
        #expect(closeGap.samples.map(\.timeMilliseconds) == [20_000, 70_000])

        // Gap 110 s but previous sample is deeper than 5 m: no insertion.
        let shallowB = Dive(
            id: sourceB,
            identityKind: .computerSource,
            sourceRecordIDs: [sourceB],
            createdAt: mergeReferenceDate,
            startDateTime: LocalDateTime(storedWallClock: mergeReferenceDate.addingTimeInterval(100))
        )
        let deepGap = try DiveMerger.merge(
            [
                DiveSampleStream(dive: baseA, samples: [mergeSample(20, 6)]),
                DiveSampleStream(dive: shallowB, samples: [mergeSample(30, 3)]),
            ],
            now: mergeReferenceDate
        )
        #expect(deepGap.samples.map(\.timeMilliseconds) == [20_000, 130_000])

        // Exactly 5 m is not shallower than 5 m.
        let exactlyFive = try DiveMerger.merge(
            [
                DiveSampleStream(dive: baseA, samples: [mergeSample(20, 5)]),
                DiveSampleStream(dive: shallowB, samples: [mergeSample(30, 3)]),
            ],
            now: mergeReferenceDate
        )
        #expect(exactlyFive.samples.map(\.timeMilliseconds) == [20_000, 130_000])
    }

    @Test("merging a manual and computer dive keeps the earliest manual identity and references all source records")
    func mergeManualAndComputer() throws {
        let manualID = UUID(uuidString: "00000000-0000-0000-0000-0000000000aa")!
        let sourceID = UUID(uuidString: "00000000-0000-0000-0000-0000000000bb")!
        let manual = Dive(
            id: manualID,
            identityKind: .manual,
            createdAt: mergeReferenceDate,
            startDateTime: LocalDateTime(storedWallClock: mergeReferenceDate),
            name: "Manual earliest",
            notes: "Manual notes"
        )
        let computer = Dive(
            id: sourceID,
            identityKind: .computerSource,
            sourceRecordIDs: [sourceID],
            createdAt: mergeReferenceDate,
            startDateTime: LocalDateTime(storedWallClock: mergeReferenceDate.addingTimeInterval(60)),
            name: "Computer name",
            diveNumber: 12,
            notes: "Computer notes"
        )
        let plan = try DiveMerger.merge(
            [
                DiveSampleStream(dive: computer, samples: [mergeSample(10, 2), mergeSample(20, 2)]),
                DiveSampleStream(dive: manual, samples: []),
            ],
            now: mergeReferenceDate.addingTimeInterval(100)
        )
        #expect(plan.mergedDive.id == manualID)
        #expect(plan.mergedDive.identityKind == .manual)
        #expect(plan.mergedDive.name == "Manual earliest")
        #expect(plan.mergedDive.notes == "Manual notes")
        #expect(plan.mergedDive.diveNumber == 12)
        #expect(plan.mergedDive.sourceRecordIDs == [sourceID])
        #expect(plan.samples.map(\.timeMilliseconds) == [70_000, 80_000])
        #expect(plan.tombstones.map(\.absorbedDiveID) == [sourceID])
        #expect(plan.aliases.contains { $0.sourceIdentity == sourceID && $0.resolvedDiveIDs == [manualID] })
    }

    @Test("merge requires at least two distinct dives")
    func mergeValidation() {
        let sourceA = UUID(uuidString: "00000000-0000-0000-0000-0000000000a1")!
        let diveA = Dive(
            id: sourceA,
            identityKind: .computerSource,
            sourceRecordIDs: [sourceA],
            createdAt: mergeReferenceDate,
            startDateTime: LocalDateTime(storedWallClock: mergeReferenceDate)
        )
        #expect(throws: DiveMergeError.requiresAtLeastTwoDives) {
            try DiveMerger.merge([DiveSampleStream(dive: diveA, samples: [])], now: mergeReferenceDate)
        }
        #expect(throws: DiveMergeError.requiresAtLeastTwoDives) {
            try DiveMerger.merge([], now: mergeReferenceDate)
        }
        #expect(throws: DiveMergeError.duplicateDive(sourceA)) {
            try DiveMerger.merge(
                [
                    DiveSampleStream(dive: diveA, samples: []),
                    DiveSampleStream(dive: diveA, samples: []),
                ],
                now: mergeReferenceDate
            )
        }
    }
}
