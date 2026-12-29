#if os(macOS)
import AppKit
import SwiftUI
import Testing
@testable import GoodDiveUI

/// Render coverage for the screen shown when the on-disk logbook cannot be
/// opened (#112).
///
/// This view is the app's whole content in that state: `GoodDiveApp` switches
/// between the shell and this screen on the resolved `GoodDiveStoreSetup`
/// (`App/GoodDive/GoodDiveApp.swift`), so what is asserted here is everything
/// standing between a failed open and a logbook that looks merely empty.
@Suite("Unavailable logbook render")
@MainActor
struct LogbookUnavailableRenderTests {
    private func text(_ message: String) -> String {
        renderedPDFText(
            LogbookUnavailableView(message: message).frame(width: 900, height: 600),
            size: CGSize(width: 900, height: 600)
        )
    }

    @Test("The screen names the failure and repeats the reason it was given")
    func rendersTheReason() {
        let rendered = text("The logbook could not be opened: the file is not a database")
        #expect(rendered.contains("Logbook unavailable"))
        #expect(
            rendered.contains("The logbook could not be opened: the file is not a database"),
            "the screen must surface the failure reason, rendered: \(rendered)"
        )
        #expect(rendered.contains("Nothing was changed"))
    }

    @Test("The screen carries no logging surface, navigation or destructive action")
    func rendersNoShellOrActions() {
        let rendered = text("The logbook could not be opened.")
        for forbidden in [
            "Dive log", "New dive", "Settings", "Gas plan", "Import", "Restore", "Delete",
        ] {
            #expect(
                !rendered.contains(forbidden),
                "the unavailable screen must not offer '\(forbidden)'; rendered: \(rendered)"
            )
        }
    }
}
#endif
