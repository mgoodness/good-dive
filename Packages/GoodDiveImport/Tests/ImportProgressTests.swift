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

        let parsedDives = try TranscriptGenerator.sourceDivePaths.map { path -> PNFParsedDive in
            let data = try Data(contentsOf: FixtureLoader.importRoot.appendingPathComponent(path))
            return try PNFDecoder.decode(data)
        }
        let fingerprints = parsedDives.map(\.timestampUnix)
        let labels = parsedDives.map {
            ImportDiveLabel(
                number: $0.diveNumber,
                startedAt: LocalDateTime(wallClockSeconds: TimeInterval($0.timestampUnix))
            )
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
            .diveFinished(index: 1, total: 2, identity: identities[0], label: labels[0], outcome: .imported),
            .diveStarted(index: 2, total: 2, identity: identities[1]),
            .diveFinished(index: 2, total: 2, identity: identities[1], label: labels[1], outcome: .imported),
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
            .diveFinished(index: 1, total: 2, identity: identities[0], label: labels[0], outcome: .skipped(reason: "Already imported")),
            .diveStarted(index: 2, total: 2, identity: identities[1]),
            .diveFinished(index: 2, total: 2, identity: identities[1], label: labels[1], outcome: .skipped(reason: "Already imported")),
        ])
    }

    @Test func alreadyImportedSkipUsesStoredAsReportedNumberNotTheEditedDiveNumber() async throws {
        let fixture = try FixtureLoader.loadTranscript()
        let store = InMemoryGoodDiveStore()
        let pipeline = ImportPipeline(store: store, now: { Date(timeIntervalSince1970: 1_800_000_000) })
        _ = try await pipeline.run(transport: FakeBleTransport(events: transcriptEvents(for: fixture.exchanges)))

        for var dive in try await store.dives() {
            dive.diveNumber = 9_999
            try await store.saveDive(dive)
        }

        let parsed = try TranscriptGenerator.sourceDivePaths.map { path -> PNFParsedDive in
            let data = try Data(contentsOf: FixtureLoader.importRoot.appendingPathComponent(path))
            return try PNFDecoder.decode(data)
        }
        let recorder = ProgressRecorder()
        let second = try await pipeline.run(
            transport: FakeBleTransport(events: transcriptEvents(for: fixture.exchanges))
        ) { await recorder.record($0) }

        let expected = parsed.map {
            ImportDiveLabel(
                number: $0.diveNumber,
                startedAt: LocalDateTime(wallClockSeconds: TimeInterval($0.timestampUnix))
            )
        }
        #expect(second.summary.skipped.map(\.label) == expected)
        let finishedLabels = await recorder.events.compactMap { event -> ImportDiveLabel? in
            if case .diveFinished(_, _, _, let label, _) = event { return label }
            return nil
        }
        #expect(finishedLabels == expected)
    }
}
