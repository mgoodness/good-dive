import Foundation
import Testing
import GoodDiveDomain
import GoodDiveImport
@testable import GoodDiveUI

@Suite("Import presentation")
struct ImportPresentationTests {
    @Test("Skipped entries show identity and plain reason")
    func skippedIdentityAndReason() {
        let identity = SourceRecordIdentity(
            computerSerial: DiveComputerSerial("00000000"),
            fingerprint: PNFFingerprint(rawValue: 0x0102_0304)
        )
        let skippedWithIdentity = ImportSkippedDive(
            identity: identity,
            fingerprint: identity.fingerprint.rawValue,
            reason: "Corrupt log"
        )
        let text = ImportPresentation.skippedIdentityText(skippedWithIdentity)
        #expect(text.contains("00000000"))
        #expect(text.contains(identity.fingerprint.hexString))

        let fingerprintOnly = ImportSkippedDive(identity: nil, fingerprint: 0x0102_0304, reason: "Corrupt log")
        #expect(ImportPresentation.skippedIdentityText(fingerprintOnly).contains("01020304"))

        let unknown = ImportSkippedDive(identity: nil, fingerprint: nil, reason: "Corrupt log")
        #expect(ImportPresentation.skippedIdentityText(unknown) == "Unknown dive")
    }

    @Test("Summary line reports imported, refreshed and skipped counts")
    func summaryCounts() {
        let summary = ImportSummary(
            imported: 3,
            refreshed: 1,
            skipped: [
                ImportSkippedDive(identity: nil, fingerprint: 1, reason: "Already imported"),
                ImportSkippedDive(identity: nil, fingerprint: 2, reason: "Corrupt log"),
            ]
        )
        #expect(ImportPresentation.summaryLine(summary) == "Imported 3 · Refreshed 1 · Skipped 2")
    }

    @Test("Progress descriptions cover scanning, manifest and per-dive progress")
    func progressDescriptions() {
        let identity = SourceRecordIdentity(
            computerSerial: DiveComputerSerial("00000000"),
            fingerprint: PNFFingerprint(rawValue: 0x0102_0304)
        )
        #expect(ImportPresentation.progressDescription(for: .connecting)?.contains("Scanning") == true)
        #expect(ImportPresentation.progressDescription(for: .readingManifest)?.contains("manifest") == true)
        let diveText = ImportPresentation.progressDescription(
            for: .importingDive(index: 2, total: 5, identity: identity)
        )
        #expect(diveText?.contains("2 of 5") == true)
        #expect(diveText?.contains("00000000") == true)
        #expect(ImportPresentation.progressDescription(for: .idle) == nil)
        #expect(ImportPresentation.progressDescription(for: .completed(summary: ImportSummary(), wasCancelled: false)) == nil)
        #expect(ImportPresentation.progressDescription(for: .failed(.connectionTimeout)) == nil)
    }

    @Test("Diagnostics session line includes time, outcome and step count")
    func diagnosticsSessionLine() {
        let session = ImportDiagnosticsSession(
            startedAt: Date(timeIntervalSince1970: 1_800_000_000),
            appVersion: "1.0",
            osVersion: "18",
            steps: [
                ImportDiagnosticsStep(command: "RDBI 0x8010", outcome: "ok", requestBytes: 3, responseBytes: 11, errorCode: nil),
            ],
            outcome: .completed
        )
        let line = ImportPresentation.diagnosticsSessionLine(session)
        #expect(line.contains("completed"))
        #expect(line.contains("1 step"))
        #expect(line.contains("2027"))
    }
}
