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

/// Shared loading view with a stable accessibility label and identifier.
struct LoadingView: View {
    static let accessibilityLabel = "Loading…"
    static let accessibilityIdentifier = "loading-state"

    var body: some View {
        ProgressView(Self.accessibilityLabel)
            .accessibilityLabel(Self.accessibilityLabel)
            .accessibilityIdentifier(Self.accessibilityIdentifier)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding()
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
