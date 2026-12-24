import Foundation
import GoodDiveDomain

/// What happened to one dive during an import pass, reported as live
/// progress so the UI can update per-dive status while the session continues.
public enum ImportProgressDiveOutcome: Equatable, Sendable {
    /// A new source record and derived dive were committed.
    case imported
    /// An existing source record was refreshed.
    case refreshed
    /// The dive was skipped (already imported, corrupt, or resolved alias).
    case skipped(reason: String)
}

/// Live progress events emitted by a manifest-driven BLE import session.
public enum ImportProgressEvent: Equatable, Sendable {
    /// Starting a bounded scan/connect attempt (~20 s timeout).
    case connecting
    /// Reading the dive computer's identity and manifest.
    case readingManifest
    /// The manifest was parsed; `diveCount` dives will be processed.
    case manifestLoaded(diveCount: Int)
    /// Started processing one manifest entry.
    case diveStarted(index: Int, total: Int, identity: SourceRecordIdentity)
    /// Finished processing one manifest entry (committed or skipped).
    case diveFinished(
        index: Int,
        total: Int,
        identity: SourceRecordIdentity,
        outcome: ImportProgressDiveOutcome
    )
}
