import Foundation
import GoodDiveDomain
import GoodDiveImport

/// Pure presentation helpers for the Import screen (#43), kept separate from
/// SwiftUI views so they are testable without rendering.
public enum ImportPresentation {
    /// Diver-readable dive name: "Dive #88 · 27 Dec 14:05", or the date alone
    /// when the computer reported no number.
    public static func nameText(_ name: ImportDiveName) -> String {
        let start = startText(name.startedAt)
        guard let number = name.number else { return start }
        return "Dive #\(number) · \(start)"
    }

    /// Name for a skipped dive; falls back to the date decoded from the
    /// fingerprint, then to "Unknown dive". Never the serial or fingerprint.
    public static func skippedNameText(_ skipped: ImportSkippedDive) -> String {
        if let name = skipped.name {
            return nameText(name)
        }
        if let fingerprint = skipped.fingerprint {
            return nameText(ImportDiveName(number: nil, fingerprint: PNFFingerprint(rawValue: fingerprint)))
        }
        return "Unknown dive"
    }

    private static func startText(_ start: LocalDateTime) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "d MMM HH:mm"
        return formatter.string(from: start.storedWallClock)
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
        case .choosingPeripheral:
            return "Waiting for computer choice…"
        case .readingManifest:
            return "Reading manifest…"
        case .importingDive(let index, let total, _):
            return "Importing dive \(index) of \(total)"
        case .namingComputer:
            return "Waiting for computer name…"
        case .idle, .completed, .failed:
            return nil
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
        return "\(formatter.string(from: session.startedAt)) · \(outcome) · \(steps)"
    }
}
