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
        let names = parsedDives.map {
            ImportDiveName(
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

        let computer = ImportComputer(serial: serial, name: "Test Computer")
        let nameProvider: @Sendable (DiveComputerSerial) async -> String? = { _ in
            "Test Computer"
        }

        let firstRecorder = ProgressRecorder()
        let firstTransport = FakeBleTransport(events: transcriptEvents(for: fixture.exchanges))
        let first = try await pipeline.run(
            transport: firstTransport,
            onProgress: { event in await firstRecorder.record(event) },
            requestComputerName: nameProvider
        )
        #expect(first.summary.imported == 2)
        let firstEvents = await firstRecorder.events
        #expect(
            firstEvents == [
                .readingManifest,
                .computerIdentified(computer),
                .manifestLoaded(diveCount: 2),
                .diveStarted(index: 1, total: 2, identity: identities[0]),
                .diveFinished(index: 1, total: 2, identity: identities[0], name: names[0], outcome: .imported),
                .diveStarted(index: 2, total: 2, identity: identities[1]),
                .diveFinished(index: 2, total: 2, identity: identities[1], name: names[1], outcome: .imported),
            ])

        let secondRecorder = ProgressRecorder()
        let secondTransport = FakeBleTransport(events: transcriptEvents(for: fixture.exchanges))
        let second = try await pipeline.run(
            transport: secondTransport,
            onProgress: { event in await secondRecorder.record(event) },
            requestComputerName: nameProvider
        )
        #expect(second.summary.skippedCount == 2)
        let secondEvents = await secondRecorder.events
        #expect(
            secondEvents == [
                .readingManifest,
                .computerIdentified(computer),
                .manifestLoaded(diveCount: 2),
                .diveStarted(index: 1, total: 2, identity: identities[0]),
                .diveFinished(
                    index: 1, total: 2, identity: identities[0], name: names[0],
                    outcome: .skipped(reason: "Already imported")),
                .diveStarted(index: 2, total: 2, identity: identities[1]),
                .diveFinished(
                    index: 2, total: 2, identity: identities[1], name: names[1],
                    outcome: .skipped(reason: "Already imported")),
            ])
    }

    @Test func alreadyImportedSkipUsesStoredAsReportedNumberNotTheEditedDiveNumber() async throws {
        let fixture = try FixtureLoader.loadTranscript()
        let store = InMemoryGoodDiveStore()
        let pipeline = ImportPipeline(store: store, now: { Date(timeIntervalSince1970: 1_800_000_000) })
        let nameProvider: @Sendable (DiveComputerSerial) async -> String? = { _ in
            "Test Computer"
        }
        _ = try await pipeline.run(
            transport: FakeBleTransport(events: transcriptEvents(for: fixture.exchanges)),
            requestComputerName: nameProvider
        )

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
            transport: FakeBleTransport(events: transcriptEvents(for: fixture.exchanges)),
            onProgress: { await recorder.record($0) },
            requestComputerName: nameProvider
        )

        let expected = parsed.map {
            ImportDiveName(
                number: $0.diveNumber,
                startedAt: LocalDateTime(wallClockSeconds: TimeInterval($0.timestampUnix))
            )
        }
        #expect(second.summary.skipped.map(\.name) == expected)
        let finishedNames = await recorder.events.compactMap { event -> ImportDiveName? in
            if case .diveFinished(_, _, _, let name, _) = event { return name }
            return nil
        }
        #expect(finishedNames == expected)
    }
}
