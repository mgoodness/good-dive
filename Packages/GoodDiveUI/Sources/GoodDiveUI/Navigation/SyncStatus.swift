import Foundation

/// User-visible iCloud sync state for the subtle sync-status chip and the
/// Settings sync card (SPEC §3, §6.4).
///
/// Sync is purely informational: every screen and every store operation works
/// offline or signed out of iCloud, so the shell never blocks on this state.
public enum SyncStatus: Equatable, Sendable {
    /// Local-only operation (offline, or iCloud sync not enabled).
    case localOnly
    /// A sync pass is in flight.
    case syncing(lastSynced: Date?)
    /// Sync completed; the last successful sync time may be known.
    case synced(lastSynced: Date?)
    /// Sync is temporarily unavailable (for example signed out of iCloud).
    case unavailable(reason: String)

    /// Compact label shown in the sidebar/toolbar chip.
    public var chipLabel: String {
        switch self {
        case .localOnly: "Local only"
        case .syncing: "Syncing…"
        case .synced: "Synced"
        case .unavailable: "Sync unavailable"
        }
    }

    /// SF Symbol used by the chip.
    public var systemImage: String {
        switch self {
        case .localOnly: "icloud.slash"
        case .syncing: "arrow.triangle.2.circlepath"
        case .synced: "checkmark.icloud"
        case .unavailable: "exclamationmark.icloud"
        }
    }

    /// One-line detail for the Settings "Sync & backup" card.
    public var settingsDetail: String {
        switch self {
        case .localOnly: "Off · on this device only"
        case .syncing: "Syncing…"
        case .synced: "On"
        case let .unavailable(reason): "Unavailable · \(reason)"
        }
    }

    public var lastSynced: Date? {
        switch self {
        case let .syncing(lastSynced), let .synced(lastSynced): lastSynced
        case .localOnly, .unavailable: nil
        }
    }

    /// Account row summary in Settings (kept deliberately non-blocking).
    public var accountSummary: String {
        switch self {
        case .localOnly: "Local only"
        case .syncing, .synced: "iCloud"
        case .unavailable: "Not signed in"
        }
    }

    /// Whether the UI should present a situation that warrants a recovery hint.
    public var isUnavailable: Bool {
        if case .unavailable = self { return true }
        return false
    }
}
