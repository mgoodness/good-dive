#if os(macOS)
    import AppKit
    import SwiftUI
    import Testing
    import GoodDiveDomain
    @testable import GoodDiveUI

    @Suite("App shell headless render")
    @MainActor
    struct AppShellRenderTests {
        @Test("Shell renders on macOS, iPad and iPhone sizes without crashing")
        func rendersAllLayouts() {
            let cases: [(AppPlatform, CGSize)] = [
                (.macOS, CGSize(width: 1180, height: 740)),
                (.iPad, CGSize(width: 820, height: 1020)),
                (.iPad, CGSize(width: 744, height: 1000)),
                (.iPhone, CGSize(width: 392, height: 800)),
            ]
            for (platform, size) in cases {
                let store = PreviewFixtures.store()
                let hosting = NSHostingView(
                    rootView: GoodDiveRootView(store: store, platform: platform)
                )
                hosting.frame = NSRect(origin: .zero, size: size)
                hosting.layoutSubtreeIfNeeded()
                #expect(hosting.fittingSize.width >= 0)
            }
        }
    }
#endif
