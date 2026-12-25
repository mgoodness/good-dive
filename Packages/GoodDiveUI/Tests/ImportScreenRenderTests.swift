#if os(macOS)
import AppKit
import SwiftUI
import Testing
import GoodDiveDomain
import GoodDiveImport
@testable import GoodDiveUI

@Suite("Import screen headless render")
@MainActor
struct ImportScreenRenderTests {
    @Test("Import screen renders idle, precondition, failure and completed states")
    func rendersImportStates() async {
        let identity = SourceRecordIdentity(
            computerSerial: DiveComputerSerial("00000000"),
            fingerprint: PNFFingerprint(rawValue: 0x0102_0304)
        )
        let skipped = ImportSkippedDive(
            identity: identity,
            fingerprint: identity.fingerprint.rawValue,
            reason: "Corrupt log"
        )
        let summary = ImportSummary(imported: 2, refreshed: 1, skipped: [skipped])

        let cases: [(ScriptedImportSession, ImportViewModel.Phase?)] = [
            (ScriptedImportSession(environment: .bluetoothAccessDenied), nil),
            (ScriptedImportSession(steps: [.failure(.disconnected(importedCount: 2))]), .failed(.disconnected(importedCount: 2))),
            (
                ScriptedImportSession(steps: [.success(ImportResult(summary: summary))]),
                .completed(summary: summary, wasCancelled: false)
            ),
        ]

        for (session, expectedPhase) in cases {
            let log = ImportDiagnosticsLog()
            await log.append(
                ImportDiagnosticsSession(
                    startedAt: Date(timeIntervalSince1970: 1_800_000_000),
                    appVersion: "1.0",
                    osVersion: "18",
                    steps: [],
                    outcome: .completed
                )
            )
            let model = ImportViewModel(session: session, diagnosticsLog: log)
            await model.load()
            if expectedPhase != nil {
                model.startImport()
                await model.waitForImportCompletion()
                #expect(model.phase == expectedPhase)
            }
            let presentation = try! #require(model.state.content)
            let hosting = NSHostingView(
                rootView: ImportView(model: model, presentation: presentation)
            )
            hosting.frame = NSRect(x: 0, y: 0, width: 392, height: 800)
            hosting.layoutSubtreeIfNeeded()
            #expect(hosting.fittingSize.width >= 0)
        }

        let screen = ImportScreen()
            .environment(\.importSessionDriver, ScriptedImportSession(environment: .bluetoothOff))
            .environment(\.importDiagnosticsLog, ImportDiagnosticsLog())
        let hosting = NSHostingView(rootView: screen)
        hosting.frame = NSRect(x: 0, y: 0, width: 392, height: 800)
        hosting.layoutSubtreeIfNeeded()
        #expect(hosting.fittingSize.width >= 0)
    }
}
#endif
