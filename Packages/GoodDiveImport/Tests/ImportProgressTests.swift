import Foundation
import Testing
import GoodDiveDomain
@testable import GoodDiveImport

private func transcriptEvents(for exchanges: [TranscriptFixture.Exchange]) -> [FakeBleTransport.Event] {
    exchanges.flatMap { exchange in
        exchange.reads.map { FakeBleTransport.Event.notification(Data(hex: $0)) }
    }
}

private actor ProgressRecorder {
    private(set) var events: [ImportProgressEvent] = []

    func record(_ event: ImportProgressEvent) {
        events.append(event)
    }
}

@Suite("Import pipeline progress")
struct ImportProgressTests {
    @Test func reportsManifestAndPerDiveProgressForImportedAndSkippedDives() async throws {
        let fixture = try FixtureLoader.loadTranscript()
        let store = InMemoryGoodDiveStore()
        let pipeline = ImportPipeline(store: store, now: { Date(timeIntervalSince1970: 1_800_000_000) })

        let fingerprints = try TranscriptGenerator.sourceDivePaths.map { path -> UInt32 in
            let data = try Data(contentsOf: FixtureLoader.importRoot.appendingPathComponent(path))
            return try PNFDecoder.decode(data).timestampUnix
        }
        let serial = DiveComputerSerial("00000000")
        let identities = fingerprints.map {
            SourceRecordIdentity(
                computerSerial: serial,
                fingerprint: PNFFingerprint(rawValue: $0)
            )
        }

        let firstRecorder = ProgressRecorder()
        let firstTransport = FakeBleTransport(events: transcriptEvents(for: fixture.exchanges))
        let first = try await pipeline.run(transport: firstTransport) { event in
            await firstRecorder.record(event)
        }
        #expect(first.summary.imported == 2)
        let firstEvents = await firstRecorder.events
        #expect(firstEvents == [
            .readingManifest,
            .manifestLoaded(diveCount: 2),
            .diveStarted(index: 1, total: 2, identity: identities[0]),
            .diveFinished(index: 1, total: 2, identity: identities[0], outcome: .imported),
            .diveStarted(index: 2, total: 2, identity: identities[1]),
            .diveFinished(index: 2, total: 2, identity: identities[1], outcome: .imported),
        ])

        let secondRecorder = ProgressRecorder()
        let secondTransport = FakeBleTransport(events: transcriptEvents(for: fixture.exchanges))
        let second = try await pipeline.run(transport: secondTransport) { event in
            await secondRecorder.record(event)
        }
        #expect(second.summary.skippedCount == 2)
        let secondEvents = await secondRecorder.events
        #expect(secondEvents == [
            .readingManifest,
            .manifestLoaded(diveCount: 2),
            .diveStarted(index: 1, total: 2, identity: identities[0]),
            .diveFinished(index: 1, total: 2, identity: identities[0], outcome: .skipped(reason: "Already imported")),
            .diveStarted(index: 2, total: 2, identity: identities[1]),
            .diveFinished(index: 2, total: 2, identity: identities[1], outcome: .skipped(reason: "Already imported")),
        ])
    }
}
