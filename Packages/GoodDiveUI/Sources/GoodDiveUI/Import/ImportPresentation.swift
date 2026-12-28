import Foundation
import GoodDiveDomain
import GoodDiveImport

/// Pure presentation helpers for the Import screen (#43), kept separate from
/// SwiftUI views so they are testable without rendering.
public enum ImportPresentation {
    /// Canonical identity text shown for skipped dives.
    public static func identityText(_ identity: SourceRecordIdentity) -> String {
        "Serial \(identity.computerSerial.rawValue) · \(identity.fingerprint.hexString)"
    }

    /// Skipped identity with fallback when the identity is unknown.
    public static func skippedIdentityText(_ skipped: ImportSkippedDive) -> String {
        if let identity = skipped.identity {
            return identityText(identity)
        }
        if let fingerprint = skipped.fingerprint {
            return String(format: "Fingerprint %08X", fingerprint)
        }
        return "Unknown dive"
    }

    /// Ephemeral summary counts line.
    public static func summaryLine(_ summary: ImportSummary) -> String {
        "Imported \(summary.imported) · Refreshed \(summary.refreshed) · Skipped \(summary.skippedCount)"
    }

    /// Live phase description while an import pass is running.
    public static func progressDescription(for phase: ImportViewModel.Phase) -> String? {
        switch phase {
        case .connecting:
            return "Scanning for dive computer…"
        case .readingManifest:
            return "Reading manifest…"
        case .importingDive(let index, let total, let identity):
            return "Importing dive \(index) of \(total) — \(identityText(identity))"
        case .idle, .completed, .failed:
            return nil
        }
    }

    /// Inline message for the manual **Clock sync**; `nil` while idle.
    public static func clockSyncMessage(_ status: ImportViewModel.ClockSyncStatus) -> String? {
        switch status {
        case .idle:
            return nil
        case .syncing:
            return "Clock sync in progress…"
        case .succeeded(let localSeconds):
            return "Clock sync complete — dive computer set to \(localTimeText(localSeconds)), this device's local time"
        case .failed(let failure):
            return failure.message
        }
    }

    /// Short success note for the import's automatic **Clock sync**; `nil` when
    /// it did not run or failed (a failure is a warning, not a note).
    public static func autoClockSyncNote(_ outcome: ImportClockSyncOutcome?) -> String? {
        guard case .synced(let localSeconds) = outcome else { return nil }
        return "Computer clock synced to \(localTimeText(localSeconds)), this device's local time"
    }

    /// Local wall-clock seconds read as UTC fields give the local time.
    private static func localTimeText(_ localSeconds: UInt32) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: Date(timeIntervalSince1970: TimeInterval(localSeconds)))
    }

    /// One-line diagnostics session row for the local diagnostics list.
    public static func diagnosticsSessionLine(_ session: ImportDiagnosticsSession) -> String {
        let formatter = ISO8601DateFormatter()
        let outcome = session.outcome?.rawValue ?? "incomplete"
        let stepCount = session.steps.count
        let steps = stepCount == 1 ? "1 step" : "\(stepCount) steps"
        let kind = session.kind == .importSession ? "" : "\(session.kind.rawValue) · "
        return "\(formatter.string(from: session.startedAt)) · \(kind)\(outcome) · \(steps)"
    }
}
