import Foundation
import Testing
import GoodDiveDomain
@testable import GoodDiveUI

#if os(macOS)
    import AppKit
    import PDFKit
    import SwiftUI
#endif

@Suite("Shared load state")
struct LoadStateTests {
    @Test("Initial state is loading and exposes no content or error")
    func initialState() {
        let state = LoadState<String>.initialLoading

        #expect(state.isInitialLoading)
        #expect(state.content == nil)
        #expect(state.errorMessage == nil)
    }

    @Test("Loaded state exposes its presentation")
    func loadedState() {
        let state = LoadState<String>.loaded("presentation")

        #expect(!state.isInitialLoading)
        #expect(state.content == "presentation")
        #expect(state.errorMessage == nil)
    }

    @Test("Failed state exposes its error message and no content")
    func failedState() {
        let state = LoadState<String>.failed("Could not load")

        #expect(!state.isInitialLoading)
        #expect(state.content == nil)
        #expect(state.errorMessage == "Could not load")
    }

    @Test("Load state store keeps loaded content on reload and records reload failures")
    func loadStateStoreInvariants() {
        var store = LoadStateStore<String>()
        #expect(store.state.isInitialLoading)

        store.beginLoad()
        store.fail("Initial failure")
        #expect(store.state.errorMessage == "Initial failure")
        #expect(store.reloadErrorMessage == nil)

        store.beginLoad()
        store.succeed("Loaded")
        #expect(store.state.content == "Loaded")

        store.beginLoad()
        #expect(store.state.content == "Loaded")
        store.fail("Reload failure")
        #expect(store.state.content == "Loaded")
        #expect(store.reloadErrorMessage == "Reload failure")

        store.succeed("Refreshed")
        #expect(store.state.content == "Refreshed")
        #expect(store.reloadErrorMessage == nil)
    }
}

#if os(macOS)
    @Suite("Shared load state view render")
    @MainActor
    struct LoadStateViewRenderTests {
        @Test("Loading state renders the shared loading accessibility label")
        func rendersLoadingState() {
            let view = LoadStateView(state: LoadState<String>.initialLoading) { value in
                Text(value)
            }
            let text = renderedPDFText(view, size: CGSize(width: 600, height: 400))

            #expect(text.contains(LoadingView.accessibilityLabel))
        }

        @Test("Failed state renders the explicit error message")
        func rendersFailedState() {
            let view = LoadStateView(state: LoadState<String>.failed("Could not load data")) { value in
                Text(value)
            }
            let text = renderedPDFText(view, size: CGSize(width: 600, height: 400))

            #expect(text.contains("Could not load data"))
        }

        @Test("Loaded state renders the content closure with the loaded presentation")
        func rendersLoadedState() {
            let view = LoadStateView(state: LoadState<String>.loaded("Loaded fields")) { value in
                Text(value)
            }
            let text = renderedPDFText(view, size: CGSize(width: 600, height: 400))

            #expect(text.contains("Loaded fields"))
            #expect(!text.contains(LoadingView.accessibilityLabel))
        }
    }
#endif
