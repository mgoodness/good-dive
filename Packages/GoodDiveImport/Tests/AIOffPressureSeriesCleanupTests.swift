import Foundation
import Testing
import GoodDiveDomain
@testable import GoodDiveImport

private let aiOffCleanupEpoch = Date(timeIntervalSince1970: 1_800_000_000)

private func makeCleanupDefaults() -> UserDefaults {
    let name = "AIOffPressureSeriesCleanupTests-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: name)!
    defaults.removePersistentDomain(forName: name)
    return defaults
}

private func aiOffStream() -> Data {
    PNFTest.stream(
        PNFTest.baseOpening(logVersion: 17, aiMode: 0)
            + [
                PNFTest.sample(tank0Word: 0xFFFF, tank1Word: 0xFFFF),
                PNFTest.sample(tank0Word: 0xFFFF, tank1Word: 0xFFFF),
            ]
            + PNFTest.baseClosing()
    )
}

private func aiOnStream() -> Data {
    PNFTest.stream(
        PNFTest.baseOpening(
            logVersion: 17,
            aiMode: 5,
            opening6Record: PNFTest.opening6(tank1Enabled: 1)
        )
            + [
                PNFTest.sample(tank0Word: 0x0F00, tank1Word: 0xFFFF),
                PNFTest.sample(tank0Word: 0x0E00, tank1Word: 0xFFFF),
            ]
            + PNFTest.baseClosing()
    )
}

/// Seeds a bundle the way the old importer stored an AI-off dive: every
/// sample carries a `.aiOff` reading and the supply has a matching gap.
private func seedLegacyAIOffBundle(
    in store: InMemoryGoodDiveStore,
    stream: Data
) async throws -> SourceRecordBundle {
    let parsed = try PNFDecoder.decode(stream)
    let (bundle, _) = try ImportBundleMapper.makeBundle(
        parsed: parsed,
        rawPNF: stream,
        serialString: "00000000",
        firmwareString: nil,
        createdAt: aiOffCleanupEpoch
    )
    var legacy = bundle
    let supplyID = try #require(legacy.gasSupplies.first?.id)
    let samples = try SampleSeriesCodec.decode(legacy.sampleChunks).map { sample in
        DiveSample(
            timeMilliseconds: sample.timeMilliseconds,
            depth: sample.depth,
            temperature: sample.temperature,
            gasSupplyPressures: [
                GasSupplyPressureSample(tankSlot: .t1, reading: .gap(.aiOff))
            ]
        )
    }
    legacy.sampleChunks = try SampleSeriesCodec.encode(
        samples,
        sourceRecordID: legacy.sourceRecord.id
    )
    legacy.pressureGaps = [
        PressureGap(
            id: DeterministicUUID.pressureGap(
                gasSupplyID: supplyID,
                startSampleIndex: 0,
                endSampleIndex: samples.count - 1,
                reason: .aiOff
            ),
            gasSupplyID: supplyID,
            sourceRecordID: legacy.sourceRecord.id,
            startSampleIndex: 0,
            endSampleIndex: samples.count - 1,
            reason: .aiOff
        )
    ]
    _ = try await store.upsertImportedBundle(legacy)
    return legacy
}

@Suite("AI-off pressure series cleanup")
struct AIOffPressureSeriesCleanupTests {
    @Test("strips AI-off sentinel readings and gaps while keeping gas supplies")
    func stripsLegacyAIOffData() async throws {
        let store = InMemoryGoodDiveStore()
        let bundle = try await seedLegacyAIOffBundle(in: store, stream: aiOffStream())

        try await AIOffPressureSeriesCleanup.runOnce(
            on: store,
            defaults: makeCleanupDefaults()
        )

        let chunks = try await store.sampleChunks(sourceRecordID: bundle.sourceRecord.id)
        let samples = try SampleSeriesCodec.decode(chunks)
        #expect(samples.count == 2)
        #expect(samples.allSatisfy { $0.gasSupplyPressures.isEmpty })
        #expect(try await store.allPressureGaps().isEmpty)
        #expect(try await store.allGasSupplies().map(\.id) == bundle.gasSupplies.map(\.id))
        #expect(try await store.sourceRecord(id: bundle.sourceRecord.id) == bundle.sourceRecord)
    }

    @Test("leaves an AI-on dive's per-tank AI-off gap untouched")
    func keepsAIGapsOnAIOndive() async throws {
        let store = InMemoryGoodDiveStore()
        let pipeline = ImportPipeline(store: store, now: { aiOffCleanupEpoch })
        let outcome = try await pipeline.importDive(pnfData: aiOnStream(), serial: "00000000")
        let supplies = try await store.gasSupplies(diveID: outcome.recordID)
        let t2 = try #require(supplies.first { $0.cylinderSet.cylinder.name == "T2" })
        let gapsBefore = try await store.pressureGaps(gasSupplyID: t2.id)
        #expect(gapsBefore.map(\.reason) == [.aiOff])

        try await AIOffPressureSeriesCleanup.runOnce(
            on: store,
            defaults: makeCleanupDefaults()
        )

        #expect(try await store.pressureGaps(gasSupplyID: t2.id).map(\.id) == gapsBefore.map(\.id))
        let chunks = try await store.sampleChunks(sourceRecordID: outcome.recordID)
        let samples = try SampleSeriesCodec.decode(chunks)
        #expect(samples.allSatisfy { !$0.gasSupplyPressures.isEmpty })
    }

    @Test("runs only once and sets the completion flag")
    func runsOnce() async throws {
        let store = InMemoryGoodDiveStore()
        let defaults = makeCleanupDefaults()
        let bundle = try await seedLegacyAIOffBundle(in: store, stream: aiOffStream())

        try await AIOffPressureSeriesCleanup.runOnce(on: store, defaults: defaults)
        #expect(defaults.bool(forKey: AIOffPressureSeriesCleanup.completedKey))

        // Data written after the first run is not rewritten by a second run.
        let supplyID = try #require(bundle.gasSupplies.first?.id)
        let gap = PressureGap(
            id: UUID(),
            gasSupplyID: supplyID,
            sourceRecordID: bundle.sourceRecord.id,
            startSampleIndex: 0,
            endSampleIndex: 0,
            reason: .aiOff
        )
        try await store.savePressureGap(gap)
        try await AIOffPressureSeriesCleanup.runOnce(on: store, defaults: defaults)
        #expect(try await store.pressureGap(id: gap.id) == gap)
    }
}
