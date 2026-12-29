import GoodDiveDomain
import SwiftUI

/// The logbook's launch content: the caller's shell when a store is available,
/// and the unavailable-logbook screen when it is not (#112).
///
/// This is the whole decision a failed open makes. It lives here rather than in
/// the app target so it is render-testable, and it renders exactly one branch:
/// a logbook that could not be opened must never fall through to a shell, empty
/// or otherwise, because a shell over a substitute store looks like an empty
/// logbook and loses the session's dives on quit.
public struct LogbookLaunchView<Shell: View>: View {
    private let setup: GoodDiveStoreSetup
    @ViewBuilder private let shell: (any GoodDiveStore) -> Shell

    public init(
        _ setup: GoodDiveStoreSetup,
        @ViewBuilder shell: @escaping (any GoodDiveStore) -> Shell
    ) {
        self.setup = setup
        self.shell = shell
    }

    public var body: some View {
        switch setup {
        case .ready(let store, _):
            shell(store)
        case .unavailable(let reason):
            LogbookUnavailableView(message: reason)
        }
    }
}

/// The screen the app shows when the on-disk logbook cannot be opened
/// (#112; ADR-0008, ADR-0019).
///
/// It replaces the whole shell on purpose: no section navigation, no logging
/// surface and no action that writes, because the only logbook this app may
/// write to is the one that failed to open.
///
/// The store file itself is untouched, and a later launch retries the open, so
/// the copy promises nothing was changed.
public struct LogbookUnavailableView: View {
    static let title = "Logbook unavailable"
    static let nothingChanged =
        "Nothing was changed. Quit and open the app again to retry; if it keeps "
        + "failing, the logbook file needs to be restored from a backup."

    private let message: String

    public init(message: String) {
        self.message = message
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(Self.title)
                .font(.title2.bold())
            Text(message)
                .font(.body)
                .textSelection(.enabled)
            Text(Self.nothingChanged)
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        .padding(40)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("logbook-unavailable")
    }
}
