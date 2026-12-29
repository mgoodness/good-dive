#if os(macOS)
    import AppKit
    import SwiftUI
    import Testing
    import GoodDiveDomain
    @testable import GoodDiveUI

    /// Render coverage for the screen shown when the on-disk logbook cannot be
    /// opened (#112).
    ///
    /// `LogbookLaunchView` is the one place that decides what a failed open shows,
    /// and `GoodDiveApp` renders its result as the app's entire content, so the
    /// assertions here are what stand between a failed open and a logbook that
    /// merely looks empty.
    @Suite("Unavailable logbook render")
    @MainActor
    struct LogbookLaunchRenderTests {
        private func text<Content: View>(_ content: Content) -> String {
            renderedPDFText(content.frame(width: 900, height: 600), size: CGSize(width: 900, height: 600))
        }

        private var unavailableText: String {
            text(LogbookUnavailableView(message: "it is not a database"))
        }

        @Test("The screen names the failure and repeats the reason it was given")
        func rendersTheReason() {
            let rendered = unavailableText
            #expect(rendered.contains(LogbookUnavailableView.title))
            #expect(
                rendered.contains("it is not a database"),
                "the screen must surface the failure reason, rendered: \(rendered)"
            )
            #expect(rendered.contains(LogbookUnavailableView.nothingChanged))
        }

        @Test("The screen carries no logging surface, navigation or destructive action")
        func rendersNoShellOrActions() {
            let rendered = unavailableText
            for forbidden in [
                "Dive log", "New dive", "Settings", "Gas plan", "Import", "Restore", "Delete",
            ] {
                #expect(
                    !rendered.contains(forbidden),
                    "the unavailable screen must not offer '\(forbidden)'; rendered: \(rendered)"
                )
            }
        }

        @Test("An unavailable logbook renders the screen instead of the shell")
        func unavailableLogbookRendersInsteadOfTheShell() {
            let rendered = text(
                LogbookLaunchView(.unavailable(reason: "it is not a database")) { _ in
                    Text("SHELL")
                }
            )
            #expect(rendered.contains(LogbookUnavailableView.title))
            #expect(!rendered.contains("SHELL"), "rendered: \(rendered)")
        }

        @Test("An available logbook renders the shell")
        func availableLogbookRendersTheShell() {
            let rendered = text(
                LogbookLaunchView(.ready(store: InMemoryGoodDiveStore(), usesCloudKit: false)) { _ in
                    Text("SHELL")
                }
            )
            #expect(rendered.contains("SHELL"))
            #expect(!rendered.contains(LogbookUnavailableView.title), "rendered: \(rendered)")
        }
    }
#endif
