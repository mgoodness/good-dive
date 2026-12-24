import SwiftUI
import GoodDiveDomain

/// Dive log screen (SPEC §6.2; feature ticket #40 fills in this body).
///
/// Navigation seam: read `AppShellViewModel` from the environment and call
/// `shell.openDive(id:)` to push dive detail.
public struct DiveLogScreen: View {
    @Environment(AppShellViewModel.self) private var shell
    @Environment(\.goodDiveStore) private var store

    public init() {}

    public var body: some View {
        ScreenPlaceholder(
            title: "Dive log",
            message: "Dives list with label, site, teammate and date filters, display-name fallback and pushed dive detail.",
            ticket: "40"
        )
    }
}
