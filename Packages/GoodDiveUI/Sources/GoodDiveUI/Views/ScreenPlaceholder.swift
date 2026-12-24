import SwiftUI

/// Shared scaffold for the feature screens owned by tickets #40–#43.
///
/// Each screen is a real, routable destination in the Variant A shell today;
/// the feature tickets replace this placeholder body behind the same public
/// view name and environment seams (see `Packages/GoodDiveUI/README.md`).
struct ScreenPlaceholder: View {
    let title: String
    let message: String
    let ticket: String

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text(title)
                    .font(.title2.bold())
                Text(message)
                    .foregroundStyle(.secondary)
                Text("Scaffolded by #39 · implemented by #\(ticket)")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
    }
}
