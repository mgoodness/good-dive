import Foundation
import Testing
import GoodDiveDomain
import GoodDiveImport
@testable import GoodDiveUI

@Suite("Import screen load state")
@MainActor
struct ImportLoadStateTests {
    @Test("Initial state is loading with no environment or diagnostics exposed")
    func initialState() {
        let model = ImportViewModel(session: ScriptedImportSession())
        #expect(model.state.isInitialLoading)
        #expect(model.state.content == nil)
    }

    @Test("Loaded state carries the refreshed environment and diagnostics")
    func loadedState() async throws {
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
        let model = ImportViewModel(
            session: ScriptedImportSession(environment: .bluetoothOff),
            diagnosticsLog: log
        )
        await model.load()

        let content = try #require(model.state.content)
        #expect(content.environmentState == .bluetoothOff)
        #expect(content.diagnosticsSessions.count == 1)
    }
}

#if os(macOS)
@Suite("Import pre-load render")
@MainActor
struct ImportPreLoadRenderTests {
    @Test("Pre-load import screen renders the shared loading view without scan or diagnostics content")
    func preLoadHidesImportContent() {
        let screen = ImportScreen()
            .environment(\.importSessionDriver, ScriptedImportSession(environment: .ready))
            .environment(\.importDiagnosticsLog, ImportDiagnosticsLog())
        let text = renderedPDFText(screen, size: CGSize(width: 700, height: 900))

        #expect(text.contains(LoadingView.accessibilityLabel))
        #expect(!text.contains("Scan for computer"))
        #expect(!text.contains("Peregrine TX over Bluetooth"))
        #expect(!text.contains("Diagnostics"))
    }
}
#endif
