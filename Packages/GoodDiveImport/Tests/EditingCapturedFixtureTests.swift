import Foundation
import Testing
import GoodDiveDomain
import GoodDiveImport

@Suite("Editing over captured Peregrine TX fixture streams")
struct EditingCapturedFixtureTests {
    @Test("captured dive in-water window excludes the trailing surface tail and retains device duration")
    func capturedDiveInWaterWindow() async throws {
        let fixture = try FixtureLoader.loadObserved()[0]
        let store = InMemoryGoodDiveStore()
        let pipeline = ImportPipeline(
            store: store,
            now: { Date(timeIntervalSince1970: 1_800_000_000) }
        )
        let outcome = try await pipeline.importDive(
            pnfData: fixture.data,
            serial: "00000000"
        )
        let dive = try await store.dive(id: outcome.recordID)!
        let record = try await store.sourceRecord(id: outcome.recordID)!
        let chunks = try await store.sampleChunks(sourceRecordID: outcome.recordID)
        let samples = try SampleSeriesCodec.decode(chunks)

        // Observed capture ends with 30 depth-0 samples after the last in-water sample.
        #expect(samples.count == 384)
        #expect(samples.suffix(30).allSatisfy { $0.depth.millimetres == 0 })
        #expect(samples[353].depth.millimetres > 750)

        let summary = InWaterWindowCalculator.summary(
            samples: samples,
            deviceDuration: record.deviceDuration,
            diveID: dive.id,
            unitSystem: dive.unitSystem
        )
        #expect(summary.inWaterWindow.segments.count == 1)
        #expect(summary.inWaterWindow.segments[0].startSampleIndex == 0)
        #expect(summary.inWaterWindow.segments[0].endSampleIndex == 353)
        #expect(summary.duration == DeviceDuration(seconds: 3_530))
        #expect(summary.averageDepth == Depth(millimetres: 9_194))
        #expect(summary.maxDepth == Depth(millimetres: 15_514))
        #expect(summary.minimumTemperature == Temperature(centidegreesCelsius: 2_778))
        #expect(summary.maximumTemperature == Temperature(centidegreesCelsius: 2_889))
        #expect(summary.meanTemperature == Temperature(centidegreesCelsius: 2_831))
        #expect(record.deviceDuration == DeviceDuration(seconds: 3_528))
        #expect(summary.deviceDurationDiffers)
        #expect(summary.duration != record.deviceDuration)
        #expect(summary.scrResult.isValid == false)
        #expect(summary.scrResult.unavailableReasons.contains(.noPrimaryGasSupply))

        // The captured dive has only a trailing surface tail, so no split is offered.
        let service = DiveEditingService(store: store)
        let candidates = try await service.splitCandidates(for: dive.id)
        #expect(candidates.isEmpty)
        let serviceSummary = try await service.derivedSummary(for: dive.id)
        #expect(serviceSummary?.deviceDuration == record.deviceDuration)
        #expect(serviceSummary?.deviceDurationDiffers == true)
        #expect(serviceSummary?.duration == DeviceDuration(seconds: 3_530))
        #expect(try await store.sourceRecord(id: outcome.recordID) == record)
        #expect(try await store.sampleChunks(sourceRecordID: outcome.recordID) == chunks)
    }
}
