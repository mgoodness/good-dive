import Foundation
import Testing
import GoodDiveDomain

private let reference = Date(timeIntervalSince1970: 1_800_000_000)

private func sample(_ seconds: Int64, _ depthMetres: Decimal) -> DiveSample {
    DiveSample(
        timeMilliseconds: seconds * 1_000,
        depth: UnitConversion.depth(depthMetres, in: .metres)
    )
}

private func bundle(
    fingerprint: UInt32,
    start: Date = reference,
    samples: [DiveSample] = [sample(10, 20), sample(20, 20)]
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
        name: "Dive \(fingerprint)"
    )
    return SourceRecordBundle(
        sourceRecord: record,
        dive: dive,
        sampleChunks: try SampleSeriesCodec.encode(samples, sourceRecordID: recordID),
        gasSupplies: [],
        pressureGaps: []
    )
}

private func withGas(_ source: SourceRecordBundle) -> (SourceRecordBundle, GasSupply, PressureGap) {
    let cylinder = Cylinder(
        id: UUID(uuidString: "00000000-0000-0000-0000-000000000010")!,
        name: "D12",
        waterCapacity: Volume(millilitres: 12_000),
        ratedPressure: Pressure(millibars: 200_000),
        preset: .twelveLitre
    )
    let supply = GasSupply(
        diveID: source.dive.id,
        sourceRecordID: source.sourceRecord.id,
        role: .primary,
        gasMix: GasMix(oxygenPercent: Decimal(32), heliumPercent: Decimal(0), preset: .nx32),
        cylinderSet: CylinderSet(
            label: "D12",
            cylinder: cylinder,
            count: .single,
            valveConfiguration: ValveConfiguration(connection: .din, hasIsolationManifold: false)
        ),
        createdAt: reference
    )
    let gap = PressureGap(
        gasSupplyID: supply.id,
        sourceRecordID: source.sourceRecord.id,
        startSampleIndex: 0,
        endSampleIndex: 1,
        reason: .aiOff
    )
    var bundle = source
    bundle.gasSupplies = [supply]
    bundle.pressureGaps = [gap]
    return (bundle, supply, gap)
}

private func override(_ targetID: UUID) -> Override {
    Override(
        targetID: targetID,
        fieldKey: OverrideFieldKey.diveNumber.rawValue,
        value: .number(7),
        recordedAt: reference
    )
}

@Suite("Dive deletion")
struct DiveDeletionServiceTests {
    @Test("deleting a dive removes its source record, chunks and overrides and leaves other dives alone")
    func deletesDiveAndItsData() async throws {
        let store = InMemoryGoodDiveStore()
        let doomed = try bundle(fingerprint: 0x0000_0001)
        let kept = try bundle(fingerprint: 0x0000_0002, start: reference.addingTimeInterval(7_200))
        _ = try await store.upsertImportedBundle(doomed)
        _ = try await store.upsertImportedBundle(kept)
        try await store.saveOverride(override(doomed.dive.id))
        try await store.saveOverride(override(kept.dive.id))
        let service = DiveDeletionService(store: store)

        try await service.deleteDive(id: doomed.dive.id)

        #expect(try await store.dive(id: doomed.dive.id) == nil)
        #expect(try await store.sourceRecord(id: doomed.sourceRecord.id) == nil)
        #expect(try await store.sampleChunks(sourceRecordID: doomed.sourceRecord.id).isEmpty)
        #expect(try await store.overrides(targetID: doomed.dive.id).isEmpty)
        #expect(try await store.dive(id: kept.dive.id) == kept.dive)
        #expect(try await store.sourceRecord(id: kept.sourceRecord.id) != nil)
        #expect(try await store.sampleChunks(sourceRecordID: kept.sourceRecord.id).count == kept.sampleChunks.count)
        #expect(try await store.overrides(targetID: kept.dive.id).count == 1)
    }

    @Test("deleting a dive removes its gas supplies, pressure gaps and their overrides")
    func deletesGasDataAndUnlinksWeightCheck() async throws {
        let store = InMemoryGoodDiveStore()
        let (doomed, supply, gap) = withGas(try bundle(fingerprint: 0x0000_0003))
        _ = try await store.upsertImportedBundle(doomed)
        try await store.saveOverride(override(supply.id))
        let service = DiveDeletionService(store: store)

        try await service.deleteDive(id: doomed.dive.id)

        #expect(try await store.gasSupply(id: supply.id) == nil)
        #expect(try await store.pressureGap(id: gap.id) == nil)
        #expect(try await store.overrides(targetID: supply.id).isEmpty)
    }

    @Test("deleting an unknown dive is a no-op")
    func unknownIDIsNoOp() async throws {
        let store = InMemoryGoodDiveStore()
        let kept = try bundle(fingerprint: 0x0000_0004)
        _ = try await store.upsertImportedBundle(kept)
        let service = DiveDeletionService(store: store)

        try await service.deleteDive(id: UUID())

        #expect(try await store.dive(id: kept.dive.id) == kept.dive)
    }

    @Test("import, delete, re-import recreates the dive with the same canonical identity")
    func reimportRecreatesDeletedDive() async throws {
        let store = InMemoryGoodDiveStore()
        let original = try bundle(fingerprint: 0x0000_0005)
        #expect(try await store.upsertImportedBundle(original) == .inserted)
        try await DiveDeletionService(store: store).deleteDive(id: original.dive.id)

        let outcome = try await store.upsertImportedBundle(original)

        #expect(outcome == .inserted)
        #expect(try await store.dive(id: original.dive.id) == original.dive)
        #expect(try await store.sourceRecord(id: original.sourceRecord.id) == original.sourceRecord)
        #expect(
            try await store.sampleChunks(sourceRecordID: original.sourceRecord.id).count == original.sampleChunks.count)
    }

    @Test("deleting a merged dive removes the whole group and re-import recreates the originals")
    func deletesMergedGroup() async throws {
        let store = InMemoryGoodDiveStore()
        let first = try bundle(fingerprint: 0x0000_0011)
        let second = try bundle(fingerprint: 0x0000_0012, start: reference.addingTimeInterval(120))
        let bystander = try bundle(fingerprint: 0x0000_0013, start: reference.addingTimeInterval(7_200))
        for each in [first, second, bystander] {
            _ = try await store.upsertImportedBundle(each)
        }
        let editing = DiveEditingService(store: store)
        let plan = try await editing.merge(diveIDs: [first.dive.id, second.dive.id])
        try await store.saveOverride(override(plan.mergedDive.id))

        try await DiveDeletionService(store: store).deleteDive(id: plan.mergedDive.id)

        #expect(try await store.allDives() == [bystander.dive])
        #expect(try await store.allSourceRecords() == [bystander.sourceRecord])
        #expect(try await store.allOverrides().isEmpty)
        #expect(try await store.allAliases().isEmpty)
        #expect(try await store.allTombstones().isEmpty)
        #expect(try await store.allDiveDerivations().isEmpty)
        #expect(try await store.sampleChunks(sourceRecordID: second.sourceRecord.id).isEmpty)

        #expect(try await store.upsertImportedBundle(first) == .inserted)
        #expect(try await store.upsertImportedBundle(second) == .inserted)
        #expect(try await store.dive(id: first.dive.id) == first.dive)
        #expect(try await store.dive(id: second.dive.id) == second.dive)
        #expect(try await store.dives().count == 3)
    }

    @Test("deleting either half of a split dive removes both halves and re-import recreates the original")
    func deletesSplitGroup() async throws {
        let stream = [
            sample(10, 2), sample(20, 2), sample(30, 2),
            sample(40, 0), sample(50, 0), sample(60, 0), sample(70, 0),
            sample(80, 0), sample(90, 0), sample(100, 0),
            sample(110, 3), sample(120, 3), sample(130, 3),
        ]
        for deleteSecondHalf in [false, true] {
            let store = InMemoryGoodDiveStore()
            let original = try bundle(fingerprint: 0x0000_0021, samples: stream)
            let bystander = try bundle(fingerprint: 0x0000_0022, start: reference.addingTimeInterval(7_200))
            _ = try await store.upsertImportedBundle(original)
            _ = try await store.upsertImportedBundle(bystander)
            let editing = DiveEditingService(store: store)
            let candidate = try await editing.splitCandidates(for: original.dive.id)[0]
            let plan = try await editing.split(diveID: original.dive.id, at: candidate)

            let target = deleteSecondHalf ? plan.secondHalfDive.id : plan.firstHalfDive.id
            try await DiveDeletionService(store: store).deleteDive(id: target)

            #expect(try await store.allDives() == [bystander.dive])
            #expect(try await store.allSourceRecords() == [bystander.sourceRecord])
            #expect(try await store.allAliases().isEmpty)
            #expect(try await store.allDiveDerivations().isEmpty)

            #expect(try await store.upsertImportedBundle(original) == .inserted)
            #expect(try await store.dive(id: original.dive.id) == original.dive)
        }
    }

    @Test("the deletion plan names a plain, merged and split dive and its confirmation says it can be re-imported")
    func planDescribesGroup() async throws {
        let store = InMemoryGoodDiveStore()
        let plain = try bundle(fingerprint: 0x0000_0031, start: reference.addingTimeInterval(20_000))
        let first = try bundle(fingerprint: 0x0000_0032)
        let second = try bundle(fingerprint: 0x0000_0033, start: reference.addingTimeInterval(120))
        for each in [plain, first, second] { _ = try await store.upsertImportedBundle(each) }
        let merged = try await DiveEditingService(store: store)
            .merge(diveIDs: [first.dive.id, second.dive.id]).mergedDive
        let service = DiveDeletionService(store: store)

        let plainPlan = try #require(try await service.plan(for: plain.dive.id))
        #expect(plainPlan.kind == .single)
        #expect(plainPlan.dives == [plain.dive])
        #expect(plainPlan.confirmationMessage.contains("import it again"))

        let mergedPlan = try #require(try await service.plan(for: merged.id))
        #expect(mergedPlan.kind == .merged)
        #expect(mergedPlan.dives.count == 2)
        #expect(mergedPlan.confirmationMessage.contains("merged from 2 dives"))
        #expect(mergedPlan.confirmationMessage.contains("deletes all 2 of the dives it was merged from"))
        #expect(mergedPlan.confirmationMessage.contains("import it again"))

        #expect(try await service.plan(for: UUID()) == nil)
    }
}
