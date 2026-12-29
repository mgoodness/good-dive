import Foundation
import Testing
import GoodDiveDomain

private let serviceReference = Date(timeIntervalSince1970: 1_800_000_000)

private func serviceSample(_ seconds: Int64, _ depthMetres: Decimal) -> DiveSample {
    DiveSample(
        timeMilliseconds: seconds * 1_000,
        depth: UnitConversion.depth(depthMetres, in: .metres)
    )
}

private func serviceSplitStream() -> [DiveSample] {
    var samples: [DiveSample] = []
    samples.append(serviceSample(10, 2))
    samples.append(serviceSample(20, 2))
    samples.append(serviceSample(30, 2))
    for second in stride(from: 40, through: 100, by: 10) {
        samples.append(serviceSample(Int64(second), 0))
    }
    samples.append(serviceSample(110, 3))
    samples.append(serviceSample(120, 3))
    samples.append(serviceSample(130, 3))
    return samples
}

private func makeImportBundle(
    fingerprint: UInt32 = 0x6553_F100,
    start: Date = serviceReference,
    samples: [DiveSample],
    name: String? = "Computer dive",
    notes: String? = "",
    entry: Entry? = nil,
    revision: Int = 0
) throws -> SourceRecordBundle {
    let serial = DiveComputerSerial("00000000")
    let fp = PNFFingerprint(rawValue: fingerprint)
    let identity = SourceRecordIdentity(computerSerial: serial, fingerprint: fp)
    let recordID = identity.deterministicUUID
    let record = SourceRecord(
        computerSerial: serial,
        fingerprint: fp,
        rawPNF: Data([0x10, 0x01, 0x02, 0x03]),
        createdAt: start,
        startDateTime: LocalDateTime(storedWallClock: start),
        modelCode: 13,
        firmwareVersion: "V105",
        firmwareNumber: 105,
        logversion: 17,
        sampleIntervalMilliseconds: 10_000,
        sourceUnitSystem: .metric,
        densityKilogramsPerCubicMetre: 1_020,
        deviceDuration: DeviceDuration(seconds: 600),
        deviceMaxDepth: Depth(millimetres: 20_000),
        deviceAverageDepth: nil,
        diveNumber: nil,
        sampleCount: samples.count
    )
    let dive = Dive(
        id: recordID,
        identityKind: .computerSource,
        sourceRecordIDs: [recordID],
        createdAt: start,
        startDateTime: LocalDateTime(storedWallClock: start),
        unitSystem: .metric,
        waterType: .en13319,
        name: name,
        notes: notes,
        entry: entry,
        logbookRevision: revision
    )
    let chunks = try SampleSeriesCodec.encode(samples, sourceRecordID: recordID)
    let supply = GasSupply(
        id: DeterministicUUID.gasSupply(sourceRecordID: recordID, tankIndex: 0),
        diveID: recordID,
        sourceRecordID: recordID,
        role: .primary,
        gasMix: GasMix(oxygenPercent: 32, heliumPercent: 0),
        cylinderSet: CylinderSet(
            cylinder: CylinderPresetCatalog.cylinder(for: .twelveLitre),
            count: .single,
            valveConfiguration: ValveConfiguration(connection: .din)
        ),
        createdAt: start
    )
    return SourceRecordBundle(
        sourceRecord: record,
        dive: dive,
        sampleChunks: chunks,
        gasSupplies: [supply],
        pressureGaps: []
    )
}

@Suite("Dive editing service")
struct DiveEditingServiceTests {
    @Test("split saves both halves referencing the same source record and alias, and unsplit restores the original")
    func splitAndUnsplit() async throws {
        let store = InMemoryGoodDiveStore()
        let bundle = try makeImportBundle(samples: serviceSplitStream())
        _ = try await store.upsertImportedBundle(bundle)
        let service = DiveEditingService(store: store, now: { serviceReference.addingTimeInterval(500) })

        let candidates = try await service.splitCandidates(for: bundle.dive.id)
        #expect(candidates.count == 1)
        let plan = try await service.split(diveID: bundle.dive.id, at: candidates[0])

        #expect(try await store.dive(id: bundle.dive.id) == plan.firstHalfDive)
        #expect(try await store.dive(id: plan.secondHalfDive.id) == plan.secondHalfDive)
        #expect(try await store.dives().count == 2)
        #expect(plan.firstHalfDive.sourceRecordIDs == [bundle.sourceRecord.id])
        #expect(plan.secondHalfDive.sourceRecordIDs == [bundle.sourceRecord.id])

        let alias = try await store.alias(sourceIdentity: bundle.sourceRecord.id)
        #expect(alias?.kind == .split)
        #expect(alias?.resolvedDiveIDs == [bundle.dive.id, plan.secondHalfDive.id])
        #expect(try await store.sourceRecord(id: bundle.sourceRecord.id) == bundle.sourceRecord)
        #expect(
            try await store.sampleChunks(sourceRecordID: bundle.sourceRecord.id) == bundle.sampleChunks
        )

        #expect(try await service.samples(for: bundle.dive.id).count == 3)
        #expect(
            try await service.samples(for: plan.secondHalfDive.id).map(\.timeMilliseconds)
                == [0, 10_000, 20_000]
        )
        let firstSummary = try await service.derivedSummary(for: bundle.dive.id)
        let secondSummary = try await service.derivedSummary(for: plan.secondHalfDive.id)
        #expect(firstSummary?.duration == DeviceDuration(seconds: 20))
        #expect(secondSummary?.duration == DeviceDuration(seconds: 20))

        let outcome = try await service.unsplit(diveID: bundle.dive.id)
        guard case .unsplit(let restored) = outcome else {
            Issue.record("Expected unsplit to succeed without confirmation")
            return
        }
        #expect(restored.id == bundle.dive.id)
        #expect(restored.name == "Computer dive")
        #expect(try await store.dives().count == 1)
        #expect(try await store.dive(id: plan.secondHalfDive.id) == nil)
        #expect(try await store.alias(sourceIdentity: bundle.sourceRecord.id) == nil)
        #expect(try await service.samples(for: bundle.dive.id).count == serviceSplitStream().count)
        #expect(try await store.sourceRecord(id: bundle.sourceRecord.id) == bundle.sourceRecord)
    }

    @Test("unsplit warns when a half was edited after the split and discards edits only on confirmation")
    func unsplitEditConfirmation() async throws {
        let store = InMemoryGoodDiveStore()
        let bundle = try makeImportBundle(samples: serviceSplitStream())
        _ = try await store.upsertImportedBundle(bundle)
        let service = DiveEditingService(store: store, now: { serviceReference.addingTimeInterval(500) })

        let candidate = try await service.splitCandidates(for: bundle.dive.id)[0]
        let plan = try await service.split(diveID: bundle.dive.id, at: candidate)

        var edited = plan.secondHalfDive
        edited.name = "Edited second half"
        edited.logbookRevision += 1
        try await store.saveDive(edited)

        let unconfirmed = try await service.unsplit(diveID: bundle.dive.id)
        guard case .requiresConfirmation(let message) = unconfirmed else {
            Issue.record("Expected confirmation warning")
            return
        }
        #expect(message.contains("Unsplit"))
        #expect(try await store.dives().count == 2)
        #expect(try await store.dive(id: plan.secondHalfDive.id)?.name == "Edited second half")

        let confirmed = try await service.unsplit(
            diveID: bundle.dive.id,
            confirmDiscardEdits: true
        )
        guard case .unsplit(let restored) = confirmed else {
            Issue.record("Expected confirmed unsplit")
            return
        }
        #expect(restored.name == "Computer dive")
        #expect(try await store.dives().count == 1)
        #expect(try await store.dive(id: plan.secondHalfDive.id) == nil)
    }

    @Test("derived identity for the second half is deterministic across two stores")
    func deterministicSplitIdentity() async throws {
        let bundle = try makeImportBundle(samples: serviceSplitStream())
        let storeA = InMemoryGoodDiveStore()
        let storeB = InMemoryGoodDiveStore()
        _ = try await storeA.upsertImportedBundle(bundle)
        _ = try await storeB.upsertImportedBundle(bundle)
        let serviceA = DiveEditingService(store: storeA, now: { serviceReference })
        let serviceB = DiveEditingService(store: storeB, now: { serviceReference })

        let planA = try await serviceA.split(
            diveID: bundle.dive.id,
            at: try await serviceA.splitCandidates(for: bundle.dive.id)[0]
        )
        let planB = try await serviceB.split(
            diveID: bundle.dive.id,
            at: try await serviceB.splitCandidates(for: bundle.dive.id)[0]
        )
        #expect(planA.secondHalfDive.id == planB.secondHalfDive.id)
        #expect(
            planA.secondHalfDive.id
                == DeterministicUUID.splitDive(
                    originalDiveID: bundle.dive.id,
                    splitPoint: DiveSplitPoint(sampleIndex: 10)
                )
        )
    }

    @Test("merge hides absorbed dives behind tombstones/aliases and unmerge restores them and their metadata")
    func mergeAndUnmerge() async throws {
        let store = InMemoryGoodDiveStore()
        let samplesA = [serviceSample(10, 2), serviceSample(20, 1.2)]
        let samplesB = [serviceSample(10, 3), serviceSample(20, 3)]
        let bundleA = try makeImportBundle(
            fingerprint: 0x1111_1111,
            start: serviceReference,
            samples: samplesA,
            name: "A",
            notes: "",
            entry: .shore,
            revision: 1
        )
        let bundleB = try makeImportBundle(
            fingerprint: 0x2222_2222,
            start: serviceReference.addingTimeInterval(120),
            samples: samplesB,
            name: "B",
            notes: "Filled from B",
            entry: .boat,
            revision: 4
        )
        _ = try await store.upsertImportedBundle(bundleA)
        _ = try await store.upsertImportedBundle(bundleB)
        let service = DiveEditingService(
            store: store,
            now: { serviceReference.addingTimeInterval(1_000) }
        )

        let plan = try await service.merge(diveIDs: [bundleB.dive.id, bundleA.dive.id])
        #expect(plan.mergedDive.id == bundleA.dive.id)
        #expect(plan.mergedDive.name == "A")
        #expect(plan.mergedDive.notes == "Filled from B")
        #expect(plan.mergedDive.entry == .shore)
        #expect(plan.mergedDive.logbookRevision == 1)
        #expect(
            plan.mergedDive.sourceRecordIDs
                == [bundleA.sourceRecord.id, bundleB.sourceRecord.id].sorted {
                    $0.uuidString < $1.uuidString
                }
        )
        #expect(try await store.dives().map(\.id) == [bundleA.dive.id])
        #expect(try await store.allDives().count == 2)
        #expect(
            try await store.tombstone(absorbedDiveID: bundleB.dive.id)?.mergedIntoDiveID
                == bundleA.dive.id
        )
        #expect(
            try await store.alias(sourceIdentity: bundleB.sourceRecord.id)?.resolvedDiveIDs
                == [bundleA.dive.id]
        )
        #expect(
            try await service.samples(for: bundleA.dive.id).map(\.timeMilliseconds)
                == [10_000, 20_000, 40_000, 110_000, 130_000, 140_000])

        let summary = try await service.derivedSummary(for: bundleA.dive.id)
        // Two 10 s in-water segments at 1.6 m and 3 m mean -> 2.3 m.
        #expect(summary?.duration == DeviceDuration(seconds: 20))
        #expect(summary?.averageDepth == Depth(millimetres: 2_300))

        let outcome = try await service.unmerge(mergedDiveID: bundleA.dive.id)
        guard case .unmerged(let restored) = outcome else {
            Issue.record("Expected unmerge to succeed without confirmation")
            return
        }
        #expect(restored.map(\.id) == [bundleA.dive.id, bundleB.dive.id])
        #expect(restored[0] == bundleA.dive)
        #expect(restored[1] == bundleB.dive)
        #expect(try await store.dives().count == 2)
        #expect(try await store.tombstone(absorbedDiveID: bundleB.dive.id) == nil)
        #expect(try await store.alias(sourceIdentity: bundleB.sourceRecord.id) == nil)
        #expect(
            try await service.samples(for: bundleA.dive.id).map(\.timeMilliseconds)
                == [10_000, 20_000])
        #expect(
            try await service.samples(for: bundleB.dive.id).map(\.timeMilliseconds)
                == [10_000, 20_000])
        #expect(try await store.sourceRecord(id: bundleA.sourceRecord.id) == bundleA.sourceRecord)
        #expect(try await store.sourceRecord(id: bundleB.sourceRecord.id) == bundleB.sourceRecord)
    }

    @Test("unmerge warns when the merged dive was edited and discards edits only on confirmation")
    func unmergeEditConfirmation() async throws {
        let store = InMemoryGoodDiveStore()
        let bundleA = try makeImportBundle(
            fingerprint: 0x1111_1111,
            samples: [serviceSample(10, 2), serviceSample(20, 1.2)],
            name: "A",
            notes: "",
            entry: .shore,
            revision: 1
        )
        let bundleB = try makeImportBundle(
            fingerprint: 0x2222_2222,
            start: serviceReference.addingTimeInterval(120),
            samples: [serviceSample(10, 3), serviceSample(20, 3)],
            name: "B",
            notes: "B notes",
            entry: .boat,
            revision: 4
        )
        _ = try await store.upsertImportedBundle(bundleA)
        _ = try await store.upsertImportedBundle(bundleB)
        let service = DiveEditingService(
            store: store,
            now: { serviceReference.addingTimeInterval(1_000) }
        )
        _ = try await service.merge(diveIDs: [bundleA.dive.id, bundleB.dive.id])

        var edited = try await store.dive(id: bundleA.dive.id)!
        edited.name = "Edited merged"
        edited.logbookRevision += 1
        try await store.saveDive(edited)

        let unconfirmed = try await service.unmerge(mergedDiveID: bundleA.dive.id)
        guard case .requiresConfirmation(let message) = unconfirmed else {
            Issue.record("Expected confirmation warning")
            return
        }
        #expect(message.contains("Unmerge"))
        #expect(try await store.dives().map(\.id) == [bundleA.dive.id])
        #expect(try await store.dive(id: bundleA.dive.id)?.name == "Edited merged")

        let confirmed = try await service.unmerge(
            mergedDiveID: bundleA.dive.id,
            confirmDiscardEdits: true
        )
        guard case .unmerged(let restored) = confirmed else {
            Issue.record("Expected confirmed unmerge")
            return
        }
        #expect(restored[0].name == "A")
        #expect(restored[1].name == "B")
        #expect(try await store.dives().count == 2)
    }

    @Test("re-import resolves merged and split source identities without resurrecting originals")
    func reimportResolvesAliases() async throws {
        // Merge alias resolution.
        let mergeStore = InMemoryGoodDiveStore()
        let samplesA = [serviceSample(10, 2), serviceSample(20, 1.2)]
        let samplesB = [serviceSample(10, 3), serviceSample(20, 3)]
        let bundleA = try makeImportBundle(
            fingerprint: 0x1111_1111,
            samples: samplesA,
            name: "A"
        )
        let bundleB = try makeImportBundle(
            fingerprint: 0x2222_2222,
            start: serviceReference.addingTimeInterval(120),
            samples: samplesB,
            name: "B"
        )
        _ = try await mergeStore.upsertImportedBundle(bundleA)
        _ = try await mergeStore.upsertImportedBundle(bundleB)
        let mergeService = DiveEditingService(
            store: mergeStore,
            now: { serviceReference.addingTimeInterval(1_000) }
        )
        _ = try await mergeService.merge(diveIDs: [bundleA.dive.id, bundleB.dive.id])

        let resolvedMerge = try await mergeStore.upsertImportedBundle(bundleB)
        #expect(resolvedMerge == .resolvedToAlias([bundleA.dive.id]))
        #expect(try await mergeStore.dives().map(\.id) == [bundleA.dive.id])
        #expect(
            try await mergeStore.resolveIdentity(bundleB.sourceRecord.id)?.diveIDs
                == [bundleA.dive.id]
        )
        #expect(try await mergeStore.sourceRecord(id: bundleB.sourceRecord.id) != nil)

        // Split alias resolution.
        let splitStore = InMemoryGoodDiveStore()
        let splitBundle = try makeImportBundle(samples: serviceSplitStream())
        _ = try await splitStore.upsertImportedBundle(splitBundle)
        let splitService = DiveEditingService(
            store: splitStore,
            now: { serviceReference.addingTimeInterval(500) }
        )
        let candidate = try await splitService.splitCandidates(for: splitBundle.dive.id)[0]
        let plan = try await splitService.split(diveID: splitBundle.dive.id, at: candidate)
        let resolvedSplit = try await splitStore.upsertImportedBundle(splitBundle)
        #expect(
            resolvedSplit
                == .resolvedToAlias([splitBundle.dive.id, plan.secondHalfDive.id])
        )
        #expect(try await splitStore.dives().count == 2)
        #expect(
            try await splitStore.resolveIdentity(splitBundle.sourceRecord.id)?.aliasKind
                == .split
        )
        #expect(try await splitStore.sourceRecord(id: splitBundle.sourceRecord.id) != nil)
    }

    @Test("split derivation, second-half samples and Unsplit survive a fresh service")
    func splitSurvivesRelaunch() async throws {
        let store = InMemoryGoodDiveStore()
        let bundle = try makeImportBundle(samples: serviceSplitStream())
        _ = try await store.upsertImportedBundle(bundle)
        let service = DiveEditingService(store: store, now: { serviceReference.addingTimeInterval(500) })
        let candidate = try await service.splitCandidates(for: bundle.dive.id)[0]
        let plan = try await service.split(diveID: bundle.dive.id, at: candidate)

        let relaunched = DiveEditingService(store: store)
        let undoKind = await relaunched.pendingUndo(for: bundle.dive.id)
        #expect(undoKind == .split)
        let secondUndoKind = await relaunched.pendingUndo(for: plan.secondHalfDive.id)
        #expect(secondUndoKind == .split)
        // Second half must not recompute as the entire original stream.
        #expect(try await relaunched.samples(for: plan.secondHalfDive.id).count == 3)
        #expect(try await relaunched.samples(for: bundle.dive.id).count == 3)
        #expect(try await store.diveDerivation(id: plan.secondHalfDive.id) != nil)

        let outcome = try await relaunched.unsplit(diveID: bundle.dive.id)
        guard case .unsplit = outcome else {
            Issue.record("Expected durable Unsplit to succeed")
            return
        }
        #expect(try await store.dives().count == 1)
        #expect(try await relaunched.samples(for: bundle.dive.id).count == serviceSplitStream().count)
        #expect(try await store.diveDerivation(id: plan.secondHalfDive.id) == nil)
        #expect(await relaunched.pendingUndo(for: bundle.dive.id) == nil)
    }

    @Test(
        "merge derivation, sample resolution and Unmerge survive a fresh service while aliases still resolve re-import")
    func mergeSurvivesRelaunchAndReimportResolvesAlias() async throws {
        let store = InMemoryGoodDiveStore()
        let bundleA = try makeImportBundle(
            fingerprint: 0x3333_3333,
            start: serviceReference,
            samples: [serviceSample(10, 2), serviceSample(20, 1.2)]
        )
        let bundleB = try makeImportBundle(
            fingerprint: 0x4444_4444,
            start: serviceReference.addingTimeInterval(120),
            samples: [serviceSample(10, 3), serviceSample(20, 3)]
        )
        _ = try await store.upsertImportedBundle(bundleA)
        _ = try await store.upsertImportedBundle(bundleB)
        let service = DiveEditingService(store: store, now: { serviceReference.addingTimeInterval(1_000) })
        let plan = try await service.merge(diveIDs: [bundleA.dive.id, bundleB.dive.id])

        let relaunched = DiveEditingService(store: store)
        #expect(await relaunched.pendingUndo(for: plan.mergedDive.id) == .merge)
        #expect(try await relaunched.samples(for: plan.mergedDive.id).count == 6)
        #expect(try await store.diveDerivation(id: plan.mergedDive.id) != nil)

        // Re-import of an absorbed computer record still resolves to the merged dive.
        let reimport = try await store.upsertImportedBundle(bundleB)
        #expect(reimport == .resolvedToAlias([plan.mergedDive.id]))
        #expect(try await store.dives().count == 1)

        let outcome = try await relaunched.unmerge(mergedDiveID: plan.mergedDive.id)
        guard case .unmerged(let restored) = outcome else {
            Issue.record("Expected durable Unmerge to succeed")
            return
        }
        #expect(restored.count == 2)
        #expect(try await store.dives().count == 2)
        #expect(try await store.diveDerivation(id: plan.mergedDive.id) == nil)
        #expect(await relaunched.pendingUndo(for: plan.mergedDive.id) == nil)
    }
}
