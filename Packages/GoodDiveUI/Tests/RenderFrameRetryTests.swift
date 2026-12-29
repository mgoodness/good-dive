import Testing

/// The retry rule behind `renderedPDFText`: the macOS runner's `ImageRenderer`
/// can return a frame that draws the surrounding `Text` but drops an
/// AppKit-backed `ProgressView` label, so asking for the caller's required text
/// retries that partial frame instead of returning it.
@Suite("Render frame retry")
@MainActor
struct RenderFrameRetryTests {
    @Test("A frame missing the required text is retried")
    func retriesPartialFrame() {
        var frames = ["Dive log", "Dive log\nLoading…"]
        var pauses = 0

        let text = retriedFrames(
            attempts: 5,
            between: { pauses += 1 },
            render: { frames.removeFirst() },
            until: { $0.contains("Loading…") }
        )

        #expect(text == "Dive log\nLoading…")
        #expect(pauses == 1)
        #expect(frames.isEmpty)
    }

    @Test("A frame that never shows the required text returns the last frame")
    func stopsAfterAttempts() {
        var renders = 0

        let text = retriedFrames(
            attempts: 3,
            between: {},
            render: {
                renders += 1
                return "Dive log"
            },
            until: { $0.contains("Loading…") }
        )

        #expect(text == "Dive log")
        #expect(renders == 3)
    }

    @Test("A complete first frame is not retried")
    func acceptsFirstCompleteFrame() {
        var renders = 0

        let text = retriedFrames(
            attempts: 5,
            between: {},
            render: {
                renders += 1
                return "Loading…"
            },
            until: { $0.contains("Loading…") }
        )

        #expect(text == "Loading…")
        #expect(renders == 1)
    }
}
