import Foundation
import Testing
import GoodDiveDomain
@testable import GoodDiveImport

@Suite("Fixture integrity")
struct FixtureIntegrityTests {
    @Test func sha256HelperMatchesKnownVector() {
        #expect(
            SHA256.hexDigest(Data("abc".utf8))
                == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        )
        #expect(
            SHA256.hexDigest(Data())
                == "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
        )
    }

    @Test func observedSummaryLists61DivesWithExpectedAnonymisation() throws {
        let summary = try FixtureLoader.loadObservedSummary()
        #expect(summary.dives.count == 61)
        #expect(summary.anonymisation.timestampOffsetSeconds == -31_622_400)
        #expect(summary.anonymisation.deviceSerial == "zeroed")
    }

    @Test func observedFixturesMatchSummarySha256AndSize() throws {
        let fixtures = try FixtureLoader.loadObserved()
        #expect(fixtures.count == 61)
        for fixture in fixtures {
            #expect(fixture.data.count == fixture.summary.bytes, "\(fixture.summary.file) size")
            #expect(
                SHA256.hexDigest(fixture.data) == fixture.summary.sha256,
                "\(fixture.summary.file) sha256"
            )
            #expect(fixture.data.count % 32 == 0, "\(fixture.summary.file) record alignment")
        }
    }

    @Test func observedProvenanceAndReadmeArePresent() throws {
        let provenance = try FixtureLoader.loadObservedProvenance()
        #expect(provenance.sourceBranch == "research/peregrine-tx-fixtures")
        #expect(provenance.sourceCommit == "bdde824a1e8514601df9471b992f1ba39eda4634")
        #expect(provenance.sourcePath == "fixtures/peregrine-tx")
        #expect(provenance.fixtureCount == 61)

        let readme = FixtureLoader.observedRoot.appendingPathComponent("README.md")
        let readmeData = try Data(contentsOf: readme)
        let readmeText = try #require(String(data: readmeData, encoding: .utf8))
        #expect(readmeText.contains("Anonymisation"))
        #expect(readmeText.contains("Known gaps"))
    }

    @Test func syntheticManifestCoversRequiredCasesAndHashesMatch() throws {
        let manifest = try FixtureLoader.loadSyntheticManifest()
        #expect(manifest.source == "synthetic")
        #expect(manifest.fixtures.count == 15)
        #expect(Set(manifest.fixtures.map(\.id)).count == manifest.fixtures.count)

        let requiredIDs: Set<String> = [
            "gate7-ai-pressures",
            "gate8-dive-mode",
            "gate9-interval-tanks",
            "gate13-tanks-e1",
            "gate14-hpccr-e1",
            "gate17-gnss",
            "unknown-record-types",
            "ai-sentinels",
            "e1-tanks-2-3",
            "metric-units",
            "gas-mixes",
            "interval-default",
            "truncated-33-bytes",
            "missing-required-record",
            "corrupt-lre-block",
        ]
        #expect(Set(manifest.fixtures.map(\.id)) == requiredIDs)

        let fixtures = try FixtureLoader.loadSynthetic()
        for loaded in fixtures {
            let fixture = loaded.fixture
            #expect(fixture.source == "synthetic")
            #expect(!fixture.purpose.isEmpty)
            #expect(fixture.file.hasSuffix(fixture.kind == "compressed-block" ? ".bin" : ".pnf"))
            #expect(
                SHA256.hexDigest(loaded.data) == fixture.sha256,
                "\(fixture.id) sha256"
            )
            if fixture.expected.error == nil {
                #expect(fixture.units == 0 || fixture.units == 1, "\(fixture.id) units")
                #expect(fixture.logversion != nil, "\(fixture.id) logversion")
                #expect(fixture.ai != nil, "\(fixture.id) ai")
                #expect(fixture.tanks != nil, "\(fixture.id) tanks")
                #expect(fixture.expected.timestampUnix != nil, "\(fixture.id) timestamp")
                #expect(fixture.expected.maxDepthRaw != nil, "\(fixture.id) maxDepth")
                #expect(fixture.expected.samples != nil, "\(fixture.id) samples")
            }
        }

        let errorFixtures = fixtures.filter { $0.fixture.expected.error != nil }
        #expect(
            Set(errorFixtures.map(\.fixture.id)) == [
                "truncated-33-bytes", "missing-required-record", "corrupt-lre-block",
            ])
    }

    @Test func transcriptReadmeDocumentsProvenanceAndFixtureIsAnonymised() throws {
        let readme = FixtureLoader.transcriptsRoot.appendingPathComponent("README.md")
        let readmeText = try #require(String(data: try Data(contentsOf: readme), encoding: .utf8))
        #expect(readmeText.contains("Provenance"))
        #expect(readmeText.contains("00000000"))
        #expect(readmeText.contains("GOODDIVE_UPDATE_TRANSCRIPT=1"))
        #expect(readmeText.contains("manifest-two-dives.sha256"))

        let transcript = try FixtureLoader.loadTranscript()
        #expect(transcript.provenance.deviceSerial == "00000000")
        #expect(transcript.provenance.sourceDives == TranscriptGenerator.sourceDivePaths)
        #expect(transcript.provenance.sourceSha256.count == 2)
        #expect(transcript.provenance.sourceSha256.allSatisfy { $0.count == 64 })
        #expect(transcript.provenance.timestampOffsetSeconds == -31_622_400)
        #expect(transcript.exchanges.contains { $0.name == "rdbi-log-upload" })
        #expect(transcript.exchanges.filter { $0.name.hasPrefix("dive-") }.count > 2)

        let summary = try FixtureLoader.loadObservedSummary()
        for (path, expectedHash) in zip(transcript.provenance.sourceDives, transcript.provenance.sourceSha256) {
            let sourceData = try Data(contentsOf: FixtureLoader.importRoot.appendingPathComponent(path))
            #expect(SHA256.hexDigest(sourceData) == expectedHash, "\(path) source sha256")
            let summaryFile = path.replacingOccurrences(of: "observed/peregrine-tx/", with: "")
            #expect(summary.dives.first { $0.file == summaryFile }?.sha256 == expectedHash)
        }
    }

    @Test func transcriptFixtureMatchesItsCommittedSha256Manifest() throws {
        let transcriptURL = FixtureLoader.transcriptsRoot.appendingPathComponent("manifest-two-dives.json")
        let sidecarURL = FixtureLoader.transcriptsRoot.appendingPathComponent("manifest-two-dives.sha256")
        let data = try Data(contentsOf: transcriptURL)
        let sidecar = try String(contentsOf: sidecarURL, encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = sidecar.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
        #expect(parts.count == 2)
        #expect(parts.first == SHA256.hexDigest(data))
        #expect(parts.last == "manifest-two-dives.json")
    }

    @Test func fixtureLoaderRejectsUnknownSyntheticID() {
        #expect(throws: FixtureLoaderError.missingFixture("does-not-exist")) {
            _ = try FixtureLoader.syntheticFixture(id: "does-not-exist")
        }
    }
}
