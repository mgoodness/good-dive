import SwiftUI

/// Subtle, non-blocking sync-status chip shown in the sidebar and toolbar
/// (SPEC §6.4).
public struct SyncStatusChip: View {
    public let status: SyncStatus
    public let compact: Bool

    public init(status: SyncStatus, compact: Bool = false) {
        self.status = status
        self.compact = compact
    }

    public var body: some View {
        HStack(spacing: 4) {
            Image(systemName: status.systemImage)
                .font(.caption2)
            if !compact {
                Text(status.chipLabel)
                    .font(.caption2)
                    .lineLimit(1)
            }
        }
        .foregroundStyle(.secondary)
        .padding(.horizontal, compact ? 4 : 7)
        .padding(.vertical, 3)
        .background(
            Capsule().fill(Color.secondary.opacity(0.12))
        )
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Sync status: \(status.chipLabel)")
    }
}
