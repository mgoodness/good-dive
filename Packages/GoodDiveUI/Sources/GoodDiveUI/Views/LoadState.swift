import SwiftUI

/// Shared loading state for every store-backed screen, sheet and panel.
///
/// The global loading-before-display rule lives here: while the initial load
/// is in flight the view renders the shared loading view and exposes no field
/// content or field actions. A refresh after `.loaded` keeps the existing
/// presentation visible until the new one arrives, so reloads never re-enter
/// `.initialLoading`.
public enum LoadState<Content> {
    case initialLoading
    case loaded(Content)
    case failed(String)

    /// The loaded presentation, or nil while loading or after a failure.
    public var content: Content? {
        if case .loaded(let content) = self {
            return content
        }
        return nil
    }

    /// The explicit load failure message, or nil when loading or loaded.
    public var errorMessage: String? {
        if case .failed(let message) = self {
            return message
        }
        return nil
    }

    /// True only while the initial load has not yet completed.
    public var isInitialLoading: Bool {
        if case .initialLoading = self {
            return true
        }
        return false
    }
}

extension LoadState: Equatable where Content: Equatable {}

/// Owns the shared load-before-display invariant for a store-backed view model.
///
/// - `beginLoad()` never drops loaded content on a refresh, so reloads never
///   flash the initial loading state.
/// - `succeed(_:)` publishes the new presentation and clears any reload error.
/// - `fail(_:)` publishes `.failed` only when nothing has loaded yet; after
///   `.loaded` it keeps the previous presentation visible and records
///   `reloadErrorMessage` so the screen can show it inline.
struct LoadStateStore<Content> {
    private(set) var state: LoadState<Content> = .initialLoading
    private(set) var reloadErrorMessage: String?

    mutating func beginLoad() {
        if state.content == nil {
            state = .initialLoading
        }
    }

    mutating func succeed(_ content: Content) {
        state = .loaded(content)
        reloadErrorMessage = nil
    }

    mutating func fail(_ message: String) {
        if state.content == nil {
            state = .failed(message)
        } else {
            reloadErrorMessage = message
        }
    }

    mutating func publishIfLoaded(_ content: Content) {
        if case .loaded = state {
            state = .loaded(content)
        }
    }
}

/// Shared loading view with a stable accessibility label and identifier, used
/// by the shell's own bootstrap and by the app while it opens the logbook.
///
/// The caption is a plain `Text`, not `ProgressView(_:)`'s label. On macOS a
/// `ProgressView`'s label is drawn by the AppKit-backed spinner, so whether it
/// reaches a headless `ImageRenderer` depends on the OS version and on what
/// other renders are in flight, which made every load-state render test
/// intermittently red on the macOS 26 CI runner. A `Text` is drawn content on
/// every OS; the combined accessibility element still carries the same label
/// and identifier, so VoiceOver sees no change.
public struct LoadingView: View {
    static let accessibilityLabel = "Loading…"
    static let accessibilityIdentifier = "loading-state"

    public init() {}

    public var body: some View {
        VStack {
            ProgressView()
            Text(Self.accessibilityLabel)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Self.accessibilityLabel)
        .accessibilityIdentifier(Self.accessibilityIdentifier)
    }
}

/// Explicit load failure state shown instead of empty/default placeholders.
struct LoadErrorView: View {
    let message: String

    var body: some View {
        Text(message)
            .font(.callout)
            .foregroundStyle(.red)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
            .accessibilityIdentifier("load-error")
    }
}

/// Reusable wrapper that renders the shared loading view, an explicit error
/// state, or the loaded presentation non-optionally.
struct LoadStateView<Content, ContentView: View>: View {
    let state: LoadState<Content>
    @ViewBuilder let content: (Content) -> ContentView

    var body: some View {
        switch state {
        case .initialLoading:
            LoadingView()
        case .failed(let message):
            LoadErrorView(message: message)
        case .loaded(let value):
            content(value)
        }
    }
}
