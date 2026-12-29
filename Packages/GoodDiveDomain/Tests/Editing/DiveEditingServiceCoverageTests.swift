import Foundation
import Testing
import GoodDiveDomain

private let coverageReference = Date(timeIntervalSince1970: 1_800_000_000)

private let coverageUTC: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 0)!
    return calendar
}()

private func coverageSample(_ seconds: Int64, _ depthMetres: Decimal) -> DiveSample {
    DiveSample(
        timeMilliseconds: seconds * 1_000,
        depth: UnitConversion.depth(depthMetres, in: .metres)
    )
}

private func coverageBundle(
    fingerprint: UInt32,
    start: Date = coverageReference,
    samples: [DiveSample],
    name: String? = "Dive"
) throws -> SourceRecordBundle {
    let serial = DiveComputerSerial("00000000")
    let fp = PNFFingerprint(rawValue: fingerprint)
    let identity = SourceRecordIdentity(computerSerial: serial, fingerprint: fp)
    let recordID = identity.deterministicUUID
    let record = SourceRecord(
        computerSerial: serial,
        fingerprint: fp,
        rawPNF: Data([0x10, 0x01]),
        createdAt: start,
        startDateTime: LocalDateTime(storedWallClock: start),
        modelCode: 13,
        firmwareNumber: 105,
        logversion: 17,
        sampleIntervalMilliseconds: 10_000,
        sourceUnitSystem: .metric,
        deviceDuration: DeviceDuration(seconds: 500),
        sampleCount: samples.count
    )
    let dive = Dive(
        id: recordID,
        identityKind: .computerSource,
        sourceRecordIDs: [recordID],
        createdAt: start,
        startDateTime: LocalDateTime(storedWallClock: start),
        unitSystem: .metric,
        name: name
    )
    return SourceRecordBundle(
        sourceRecord: record,
        dive: dive,
        sampleChunks: try SampleSeriesCodec.encode(samples, sourceRecordID: recordID),
        gasSupplies: [],
        pressureGaps: []
    )
}

@Suite("Dive editing service edge cases")
struct DiveEditingServiceCoverageTests {
    @Test("service surface intervals use each dive's current in-water stream")
    func serviceSurfaceIntervals() async throws {
        let store = InMemoryGoodDiveStore()
        let first = try coverageBundle(
            fingerprint: 0x1010_1010,
            start: coverageReference,
            samples: [
                coverageSample(10, 20),
                coverageSample(310, 10),
                coverageSample(900, 0),
            ],
            name: "First"
        )
        let second = try coverageBundle(
            fingerprint: 0x2020_2020,
            start: coverageReference.addingTimeInterval(3_600),
            samples: [coverageSample(10, 20), coverageSample(110, 10)],
            name: "Second"
        )
        _ = try await store.upsertImportedBundle(first)
        _ = try await store.upsertImportedBundle(second)
        let service = DiveEditingService(store: store)

        let intervals = try await service.surfaceIntervals()
        #expect(intervals.count == 1)
        #expect(intervals.first?.previousDiveID == first.dive.id)
        #expect(intervals.first?.currentDiveID == second.dive.id)
        #expect(intervals.first?.duration == DeviceDuration(seconds: 3_290))
    }

    @Test("editing operations report missing dives, operations and invalid series")
    func editingErrors() async throws {
        let store = InMemoryGoodDiveStore()
        let bundleA = try coverageBundle(
            fingerprint: 0xAAAA_AAAA,
            samples: [coverageSample(10, 20), coverageSample(20, 20)],
            name: "A"
        )
        _ = try await store.upsertImportedBundle(bundleA)
        let service = DiveEditingService(store: store)
        let missing = UUID(uuidString: "00000000-0000-0000-0000-0000000000ff")!
        let candidate = DiveSplitCandidate(
            splitPoint: DiveSplitPoint(sampleIndex: 1),
            surfaceRunStartIndex: 0,
            surfaceRunEndIndex: 0,
            surfaceDuration: DeviceDuration(seconds: 60),
            firstHalfSampleCount: 1,
            secondHalfSampleCount: 1
        )

        await #expect(throws: DiveSplitError.diveNotFound(missing)) {
            try await service.split(diveID: missing, at: candidate)
        }
        await #expect(throws: DiveEditingError.diveNotFound(missing)) {
            _ = try await service.splitCandidates(for: missing)
        }
        await #expect(throws: DiveEditingError.operationNotFound(missing)) {
            _ = try await service.unsplit(diveID: missing)
        }
        await #expect(throws: DiveEditingError.operationNotFound(missing)) {
            _ = try await service.unmerge(mergedDiveID: missing)
        }
        await #expect(throws: DiveMergeError.requiresAtLeastTwoDives) {
            _ = try await service.merge(diveIDs: [bundleA.dive.id])
        }
        await #expect(throws: DiveMergeError.duplicateDive(bundleA.dive.id)) {
            _ = try await service.merge(diveIDs: [bundleA.dive.id, bundleA.dive.id])
        }
        await #expect(throws: DiveMergeError.diveNotFound(missing)) {
            _ = try await service.merge(diveIDs: [bundleA.dive.id, missing])
        }

        // Undo when the derived row was externally deleted.
        let splitStream = [
            coverageSample(10, 2), coverageSample(20, 2), coverageSample(30, 2),
            coverageSample(40, 0), coverageSample(50, 0), coverageSample(60, 0),
            coverageSample(70, 0), coverageSample(80, 0), coverageSample(90, 0),
            coverageSample(100, 0),
            coverageSample(110, 3), coverageSample(120, 3), coverageSample(130, 3),
        ]
        let splitBundle = try coverageBundle(fingerprint: 0xBBBB_BBBB, samples: splitStream)
        _ = try await store.upsertImportedBundle(splitBundle)
        let splitCandidateForBundle = try await service.splitCandidates(for: splitBundle.dive.id)[0]
        let plan = try await service.split(
            diveID: splitBundle.dive.id,
            at: splitCandidateForBundle
        )
        try await store.deleteDive(id: plan.secondHalfDive.id)
        await #expect(throws: DiveEditingError.diveNotFound(splitBundle.dive.id)) {
            _ = try await service.unsplit(diveID: splitBundle.dive.id)
        }

        // Unmerge when the merged row was externally deleted.
        let other = try coverageBundle(
            fingerprint: 0xCCCC_CCCC,
            start: coverageReference.addingTimeInterval(120),
            samples: [coverageSample(10, 20)],
            name: "Other"
        )
        _ = try await store.upsertImportedBundle(other)
        let mergePlan = try await service.merge(
            diveIDs: [bundleA.dive.id, other.dive.id]
        )
        try await store.deleteDive(id: mergePlan.mergedDive.id)
        await #expect(throws: DiveEditingError.diveNotFound(mergePlan.mergedDive.id)) {
            _ = try await service.unmerge(mergedDiveID: mergePlan.mergedDive.id)
        }

        // Corrupt sample chunks surface as invalidSampleSeries.
        let corruptStore = InMemoryGoodDiveStore()
        let corruptBundle = try coverageBundle(
            fingerprint: 0xDDDD_DDDD,
            samples: [coverageSample(10, 20)]
        )
        try await corruptStore.saveSourceRecord(corruptBundle.sourceRecord)
        try await corruptStore.saveSampleChunk(
            SampleChunk(
                sourceRecordID: corruptBundle.sourceRecord.id,
                chunkIndex: 0,
                payload: Data("not json".utf8)
            )
        )
        try await corruptStore.saveDive(corruptBundle.dive)
        let corruptService = DiveEditingService(store: corruptStore)
        await #expect(throws: DiveEditingError.invalidSampleSeries) {
            _ = try await corruptService.samples(for: corruptBundle.dive.id)
        }
    }

    @Test("multi-source dive without an operation record combines source records in time order")
    func multiSourceFallback() async throws {
        let store = InMemoryGoodDiveStore()
        let serial = DiveComputerSerial("00000000")
        let fpA = PNFFingerprint(rawValue: 0x1212_1212)
        let fpB = PNFFingerprint(rawValue: 0x3434_3434)
        let idA = DeterministicUUID.sourceRecord(serial: serial, fingerprint: fpA)
        let idB = DeterministicUUID.sourceRecord(serial: serial, fingerprint: fpB)
        let startA = coverageReference
        let startB = coverageReference.addingTimeInterval(120)
        let recordA = SourceRecord(
            computerSerial: serial,
            fingerprint: fpA,
            rawPNF: Data([1]),
            createdAt: startA,
            startDateTime: LocalDateTime(storedWallClock: startA),
            sampleCount: 2
        )
        let recordB = SourceRecord(
            computerSerial: serial,
            fingerprint: fpB,
            rawPNF: Data([2]),
            createdAt: startB,
            startDateTime: LocalDateTime(storedWallClock: startB),
            sampleCount: 2
        )
        try await store.saveSourceRecord(recordA)
        try await store.saveSourceRecord(recordB)
        for chunk in try SampleSeriesCodec.encode(
            [coverageSample(10, 2), coverageSample(20, 1.2)],
            sourceRecordID: idA
        ) {
            try await store.saveSampleChunk(chunk)
        }
        for chunk in try SampleSeriesCodec.encode(
            [coverageSample(10, 3), coverageSample(20, 3)],
            sourceRecordID: idB
        ) {
            try await store.saveSampleChunk(chunk)
        }
        let dive = Dive(
            id: UUID(uuidString: "00000000-0000-0000-0000-0000000000e1")!,
            identityKind: .computerSource,
            sourceRecordIDs: [idA, idB],
            createdAt: startA,
            startDateTime: LocalDateTime(storedWallClock: startA.addingTimeInterval(60)),
            unitSystem: .metric
        )
        try await store.saveDive(dive)
        let service = DiveEditingService(store: store)
        let samples = try await service.samples(for: dive.id)
        // Merged relative to A's start: 10, 20, seam 40, 110, 130, 140 s;
        // then rebased to the dive's +60 s start.
        #expect(
            samples.map(\.timeMilliseconds) == [
                -50_000, -40_000, -20_000, 50_000, 70_000, 80_000,
            ])

        // Missing source record is skipped; a single remaining stream is returned.
        let partialDive = Dive(
            id: UUID(uuidString: "00000000-0000-0000-0000-0000000000e2")!,
            identityKind: .computerSource,
            sourceRecordIDs: [idA, UUID(uuidString: "00000000-0000-0000-0000-0000000000e3")!],
            createdAt: startA,
            startDateTime: LocalDateTime(storedWallClock: startA),
            unitSystem: .metric
        )
        try await store.saveDive(partialDive)
        #expect(try await service.samples(for: partialDive.id).map(\.timeMilliseconds) == [10_000, 20_000])
    }

    @Test("merging split halves back removes the split alias and unmerge restores it")
    func mergeSplitHalves() async throws {
        let store = InMemoryGoodDiveStore()
        let stream = [
            coverageSample(10, 2), coverageSample(20, 2), coverageSample(30, 2),
            coverageSample(40, 0), coverageSample(50, 0), coverageSample(60, 0),
            coverageSample(70, 0), coverageSample(80, 0), coverageSample(90, 0),
            coverageSample(100, 0),
            coverageSample(110, 3), coverageSample(120, 3), coverageSample(130, 3),
        ]
        let bundle = try coverageBundle(fingerprint: 0x5555_5555, samples: stream)
        _ = try await store.upsertImportedBundle(bundle)
        let service = DiveEditingService(
            store: store,
            now: { coverageReference.addingTimeInterval(500) }
        )
        let candidate = try await service.splitCandidates(for: bundle.dive.id)[0]
        let splitPlan = try await service.split(diveID: bundle.dive.id, at: candidate)
        let mergePlan = try await service.merge(
            diveIDs: [bundle.dive.id, splitPlan.secondHalfDive.id]
        )
        #expect(mergePlan.mergedDive.id == bundle.dive.id)
        #expect(
            mergePlan.samples.map(\.timeMilliseconds) == [
                10_000, 20_000, 30_000, 50_000, 90_000, 110_000, 120_000, 130_000,
            ])
        #expect(try await store.alias(sourceIdentity: bundle.sourceRecord.id) == nil)
        #expect(
            try await store.tombstone(absorbedDiveID: splitPlan.secondHalfDive.id)?
                .mergedIntoDiveID == bundle.dive.id
        )
        let refreshed = try await store.upsertImportedBundle(bundle)
        #expect(refreshed == .refreshed)
        #expect(try await store.dives().count == 1)

        let outcome = try await service.unmerge(mergedDiveID: bundle.dive.id)
        guard case .unmerged(let restored) = outcome else {
            Issue.record("Expected unmerge")
            return
        }
        #expect(restored.map(\.id) == [bundle.dive.id, splitPlan.secondHalfDive.id])
        let restoredAlias = try await store.alias(sourceIdentity: bundle.sourceRecord.id)
        #expect(restoredAlias?.kind == .split)
        #expect(restoredAlias?.resolvedDiveIDs == [bundle.dive.id, splitPlan.secondHalfDive.id])
    }

    @Test("splitting a split-derived second half again keeps each half's stream")
    func nestedSplit() async throws {
        let store = InMemoryGoodDiveStore()
        var samples: [DiveSample] = []
        var seconds: Int64 = 10
        for _ in 0..<3 {
            samples.append(coverageSample(seconds, 2))
            seconds += 10
        }
        for _ in 0..<7 {
            samples.append(coverageSample(seconds, 0))
            seconds += 10
        }
        for _ in 0..<3 {
            samples.append(coverageSample(seconds, 2))
            seconds += 10
        }
        for _ in 0..<7 {
            samples.append(coverageSample(seconds, 0))
            seconds += 10
        }
        for _ in 0..<3 {
            samples.append(coverageSample(seconds, 2))
            seconds += 10
        }
        let bundle = try coverageBundle(fingerprint: 0x6666_6666, samples: samples)
        _ = try await store.upsertImportedBundle(bundle)
        let service = DiveEditingService(
            store: store,
            now: { coverageReference.addingTimeInterval(500) }
        )

        let firstCandidate = try await service.splitCandidates(for: bundle.dive.id)[0]
        let firstSplit = try await service.split(diveID: bundle.dive.id, at: firstCandidate)
        let secondHalfID = firstSplit.secondHalfDive.id
        let secondCandidate = try await service.splitCandidates(for: secondHalfID)[0]
        let secondSplit = try await service.split(diveID: secondHalfID, at: secondCandidate)

        #expect(try await service.samples(for: bundle.dive.id).count == 3)
        #expect(
            try await service.samples(for: secondHalfID).map(\.timeMilliseconds)
                == [0, 10_000, 20_000]
        )
        #expect(
            try await service.samples(for: secondSplit.secondHalfDive.id).map(\.timeMilliseconds)
                == [0, 10_000, 20_000]
        )

        let outcome = try await service.unsplit(diveID: secondHalfID)
        guard case .unsplit = outcome else {
            Issue.record("Expected nested unsplit")
            return
        }
        #expect(try await store.dive(id: secondSplit.secondHalfDive.id) == nil)
        #expect(try await store.dives().count == 2)
    }
}
