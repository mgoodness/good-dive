import Testing
@testable import GoodDiveUI

#if os(macOS)
    import SwiftUI

    /// Pins the one property every load-state render test depends on: `LoadingView`
    /// draws its caption as text.
    ///
    /// The screen-level suites assert the caption appears among a whole screen's
    /// drawn text, so a caption that the renderer omits reads as "this screen
    /// broke". These runs render nothing but the loading view, so a failure names
    /// the view rather than the screen.
    @Suite("Loading view render")
    @MainActor
    struct LoadingViewRenderTests {
        @Test("The caption is drawn text, not only an accessibility label")
        func rendersCaptionAsText() {
            let text = renderedPDFText(
                LoadingView(),
                size: CGSize(width: 400, height: 300)
            )

            #expect(text.contains(LoadingView.accessibilityLabel))
        }

        @Test("The caption is drawn inside a screen's loading state too")
        func rendersCaptionInsideLoadStateView() {
            let view = LoadStateView(state: LoadState<String>.initialLoading) { value in
                Text(value)
            }
            let text = renderedPDFText(view, size: CGSize(width: 600, height: 400))

            #expect(text.contains(LoadingView.accessibilityLabel))
        }
    }
#endif
