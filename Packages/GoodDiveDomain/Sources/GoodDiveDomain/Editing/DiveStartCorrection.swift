import Foundation

/// Rules for a diver-corrected **Dive start** (ADR-0015, ADR-0007).
///
/// The correction is an edit of `Dive.startDateTime`, not an Override. Whether a
/// start was edited is derived by comparing it with the imported baseline on the
/// `SourceRecord`, so no extra field is persisted.
public enum DiveStartCorrection {
    /// The computer's original reading for `dive`: the earliest imported start
    /// among its Source records. Only computer-backed dives have one; a manual
    /// or split-derived dive has no baseline (a split's second half starts later
    /// than its record).
    public static func baseline(for dive: Dive, sourceRecords: [SourceRecord]) -> LocalDateTime? {
        guard dive.identityKind == .computerSource else { return nil }
        return sourceRecords.compactMap(\.startDateTime).min()
    }

    /// True when `current` differs from the imported `baseline`.
    public static func isCorrected(current: LocalDateTime?, baseline: LocalDateTime?) -> Bool {
        current != baseline
    }

    /// The start to store for an editor value: a cleared start returns to the
    /// imported baseline, or to no start when there is none.
    public static func resolved(draft: LocalDateTime?, baseline: LocalDateTime?) -> LocalDateTime? {
        draft ?? baseline
    }

    /// The start a re-import leaves on the Dive. It follows the computer only
    /// while the Dive still equals the previously imported value; a corrected
    /// start is kept, and an incoming record without a start changes nothing.
    public static func afterReimport(
        current: LocalDateTime?,
        previousImported: LocalDateTime?,
        incoming: LocalDateTime?
    ) -> LocalDateTime? {
        guard let incoming, current == previousImported else { return current }
        return incoming
    }
}
