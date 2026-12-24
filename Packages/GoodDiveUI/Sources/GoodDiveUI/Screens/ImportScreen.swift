import SwiftUI
import GoodDiveDomain

/// Import screen (SPEC §4.3, §6.2; feature ticket #43 fills in this body).
public struct ImportScreen: View {
    @Environment(AppShellViewModel.self) private var shell
    @Environment(\.goodDiveStore) private var store

    public init() {}

    public var body: some View {
        ScreenPlaceholder(
            title: "Import",
            message: "Foreground BLE import flow, progress and failure reporting, last summary, and local diagnostics.",
            ticket: "43"
        )
    }
}
