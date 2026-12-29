import Foundation
import Testing
import GoodDiveDomain
import GoodDiveImport
@testable import GoodDiveUI

@Suite("Import presentation")
struct ImportPresentationTests {
    @Test("Dive names show number and start, or the start alone")
    func diveNames() {
        let started = LocalDateTime(year: 2026, month: 12, day: 27, hour: 14, minute: 5)
        #expect(
            ImportPresentation.nameText(ImportDiveName(number: 88, startedAt: started))
                == "Dive #88 · 27 Dec 14:05"
        )
        #expect(
            ImportPresentation.nameText(ImportDiveName(number: nil, startedAt: started))
                == "27 Dec 14:05"
        )
    }

    @Test("Skipped entries show their name, never the serial or fingerprint")
    func skippedNameAndReason() {
        let identity = SourceRecordIdentity(
            computerSerial: DiveComputerSerial("00000000"),
            fingerprint: PNFFingerprint(rawValue: 0x0102_0304)
        )
        let started = LocalDateTime(year: 2026, month: 12, day: 27, hour: 14, minute: 5)
        let named = ImportSkippedDive(
            identity: identity,
            fingerprint: identity.fingerprint.rawValue,
            reason: "Already imported",
            name: ImportDiveName(number: 88, startedAt: started)
        )
        let text = ImportPresentation.skippedNameText(named)
        #expect(text == "Dive #88 · 27 Dec 14:05")
        #expect(!text.contains("00000000"))
        #expect(!text.contains(identity.fingerprint.hexString))

        let fingerprintOnly = ImportSkippedDive(identity: nil, fingerprint: 0x0102_0304, reason: "Corrupt log")
        #expect(ImportPresentation.skippedNameText(fingerprintOnly) == "15 Jul 16:57")

        let unknown = ImportSkippedDive(identity: nil, fingerprint: nil, reason: "Corrupt log")
        #expect(ImportPresentation.skippedNameText(unknown) == "Unknown dive")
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
        #expect(diveText == "Importing dive 2 of 5")
        #expect(
            ImportPresentation.progressDescription(for: .namingComputer(serial: identity.computerSerial))
                == "Waiting for computer name…"
        )
        #expect(ImportPresentation.progressDescription(for: .idle) == nil)
        #expect(
            ImportPresentation.progressDescription(for: .completed(summary: ImportSummary(), wasCancelled: false))
                == nil)
        #expect(ImportPresentation.progressDescription(for: .failed(.connectionTimeout)) == nil)
    }

    @Test("Computer display label prefers the name and falls back to Serial …")
    func computerDisplayLabel() {
        let serial = DiveComputerSerial("abc123")
        #expect(ImportComputer(serial: serial).displayName == "Serial ABC123")
        #expect(ImportComputer(serial: serial, name: "My Peregrine TX").displayName == "My Peregrine TX")
    }

    @Test("Diagnostics session line includes time, outcome and step count")
    func diagnosticsSessionLine() {
        let session = ImportDiagnosticsSession(
            startedAt: Date(timeIntervalSince1970: 1_800_000_000),
            appVersion: "1.0",
            osVersion: "18",
            steps: [
                ImportDiagnosticsStep(
                    command: "RDBI 0x8010", outcome: "ok", requestBytes: 3, responseBytes: 11, errorCode: nil)
            ],
            outcome: .completed
        )
        let line = ImportPresentation.diagnosticsSessionLine(session)
        #expect(line.contains("completed"))
        #expect(line.contains("1 step"))
        #expect(line.contains("2027"))
    }
}
