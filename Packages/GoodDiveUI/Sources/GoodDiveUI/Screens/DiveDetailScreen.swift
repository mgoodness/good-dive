import SwiftUI
import GoodDiveDomain

/// Dive detail screen pushed from the dive log (SPEC §6.2; feature ticket #40
/// fills in this body).
///
/// The shell owns the route (`AppRoute.diveDetail(id:)`); the "‹ Dive log"
/// back control is present on every platform and clears the pushed route.
public struct DiveDetailScreen: View {
    @Environment(AppShellViewModel.self) private var shell
    @Environment(\.goodDiveStore) private var store
    public let diveID: UUID

    public init(diveID: UUID) {
        self.diveID = diveID
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Button {
                    shell.returnToDiveLog()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left")
                        Text(DiveDetailScreen.backTitle)
                    }
                    .font(.callout.weight(.semibold))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Back to Dive log")

                Text("Dive detail")
                    .font(.title2.bold())
                Text("Profile, metadata/logbook, weight check and derived values (SCR, surface interval) for dive \(diveID.uuidString).")
                    .foregroundStyle(.secondary)
                Text("Scaffolded by #39 · implemented by #40")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
        .navigationTitle("Dive")
        .modifier(HideSystemBackButton())
    }

    /// Back control title shown on every platform (SPEC §6.2).
    public static let backTitle = "Dive log"
}

private struct HideSystemBackButton: ViewModifier {
    func body(content: Content) -> some View {
        #if os(iOS)
        content.navigationBarBackButtonHidden(true)
        #else
        content
        #endif
    }
}
