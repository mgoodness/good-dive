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
                (
                    ScriptedImportSession(steps: [.failure(.disconnected(importedCount: 2))]),
                    .failed(.disconnected(importedCount: 2))
                ),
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

        @Test("Import screen renders the computer label and the naming prompt")
        func rendersComputerLabelAndNamingPrompt() async throws {
            let serial = DiveComputerSerial("00000000")
            let promptSession = ScriptedImportSession(steps: [
                .requestName(serial: serial, result: ImportResult())
            ])
            let promptModel = ImportViewModel(
                session: promptSession,
                diagnosticsLog: ImportDiagnosticsLog()
            )
            await promptModel.load()
            promptModel.startImport()
            await promptSession.waitUntilNameRequested()
            for _ in 0..<10_000 {
                if promptModel.namingComputerSerial != nil { break }
                await Task.yield()
            }
            #expect(promptModel.namingComputerSerial == serial)
            #expect(promptModel.computerDisplayName == "Serial 00000000")
            let promptPresentation = try #require(promptModel.state.content)
            let promptHosting = NSHostingView(
                rootView: ImportView(model: promptModel, presentation: promptPresentation)
            )
            promptHosting.frame = NSRect(x: 0, y: 0, width: 392, height: 800)
            promptHosting.layoutSubtreeIfNeeded()
            #expect(promptHosting.fittingSize.width >= 0)
            promptModel.cancelComputerNamePrompt()
            await promptModel.waitForImportCompletion()

            let namedComputer = ImportComputer(serial: serial, name: "My Peregrine TX")
            let namedSession = ScriptedImportSession(steps: [
                .progress(
                    events: [.computerIdentified(namedComputer)],
                    result: ImportResult(summary: ImportSummary(imported: 1))
                )
            ])
            let namedModel = ImportViewModel(
                session: namedSession,
                diagnosticsLog: ImportDiagnosticsLog()
            )
            await namedModel.load()
            namedModel.startImport()
            await namedModel.waitForImportCompletion()
            #expect(namedModel.computerDisplayName == "My Peregrine TX")
            let namedPresentation = try #require(namedModel.state.content)
            let namedHosting = NSHostingView(
                rootView: ImportView(model: namedModel, presentation: namedPresentation)
            )
            namedHosting.frame = NSRect(x: 0, y: 0, width: 392, height: 800)
            namedHosting.layoutSubtreeIfNeeded()
            #expect(namedHosting.fittingSize.width >= 0)
        }
    }
#endif
