import SwiftUI

/// The screen the app shows when the on-disk logbook cannot be opened
/// (#112; ADR-0008, ADR-0019).
///
/// It replaces the whole shell on purpose: no section navigation, no logging
/// surface and no action that writes, because the only logbook this app may
/// write to is the one that failed to open. Opening a substitute store would
/// look like an empty logbook and lose anything logged in that session on quit,
/// which is the failure this screen exists to stop.
///
/// The store file itself is untouched, and a later launch retries the open, so
/// the copy promises nothing was changed.
public struct LogbookUnavailableView: View {
    static let title = "Logbook unavailable"
    static let accessibilityIdentifier = "logbook-unavailable"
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
                .accessibilityIdentifier(Self.accessibilityIdentifier)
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
    }
}
