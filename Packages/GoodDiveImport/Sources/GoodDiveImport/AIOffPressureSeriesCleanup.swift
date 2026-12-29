import Foundation
import GoodDiveDomain

/// One-shot cleanup of already-imported AI-off dives.
///
/// Older imports decoded the per-sample `0xFFFF` AI-off sentinel into Pressure
/// gaps and stored them, even though a dive with `aiMode == .off` has no
/// pressure series at all. This strips those sentinel readings from stored
/// sample chunks and deletes the record's Pressure gaps, while keeping the Gas
/// supply records and raw PNF untouched.
public enum AIOffPressureSeriesCleanup {
    /// UserDefaults key recording that this device has completed the cleanup.
    public static let completedKey = "GoodDive.aiOffPressureSeriesCleanup.v1.completed"

    /// Normalises every stored source record whose PNF reports `aiMode == .off`
    /// and marks the cleanup complete. The flag is set only after every write
    /// succeeds, so a failure retries at the next launch.
    public static func runOnce(
        on store: any GoodDiveStore,
        defaults: UserDefaults = .standard
    ) async throws {
        guard !defaults.bool(forKey: completedKey) else { return }
        let supplies = try await store.allGasSupplies()
        let gaps = try await store.allPressureGaps()
        for record in try await store.allSourceRecords() {
            guard let parsed = try? PNFDecoder.decode(record.rawPNF),
                parsed.aiMode == .off
            else {
                continue
            }
            let supplyIDs = Set(
                supplies
                    .filter { $0.sourceRecordID == record.id }
                    .map(\.id)
            )
            for gap in gaps
            where
                supplyIDs.contains(gap.gasSupplyID) || gap.sourceRecordID == record.id
            {
                try await store.deletePressureGap(id: gap.id)
            }
            let chunks = try await store.sampleChunks(sourceRecordID: record.id)
            guard !chunks.isEmpty else { continue }
            let samples = try SampleSeriesCodec.decode(chunks)
            guard samples.contains(where: { !$0.gasSupplyPressures.isEmpty }) else { continue }
            let stripped = samples.map { sample in
                DiveSample(
                    timeMilliseconds: sample.timeMilliseconds,
                    depth: sample.depth,
                    temperature: sample.temperature,
                    gasSupplyPressures: []
                )
            }
            let replacement = try SampleSeriesCodec.encode(
                stripped,
                sourceRecordID: record.id
            )
            for chunk in replacement {
                try await store.saveSampleChunk(chunk)
            }
            for old in chunks where old.chunkIndex >= replacement.count {
                try await store.deleteSampleChunk(id: old.id)
            }
        }
        defaults.set(true, forKey: completedKey)
    }
}
