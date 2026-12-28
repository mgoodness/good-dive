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

/// How the Import screen names one dive: its computer-reported **Dive number**
/// (when the computer reported one) and **Local date-time**. Neither the serial
/// nor the fingerprint appears on screen.
public struct ImportDiveName: Equatable, Sendable {
    /// The computer's as-reported number; `nil` when it reported none or the
    /// log is corrupt.
    public let number: Int?
    /// The dive's start, read from the fingerprint's opening-record timestamp.
    public let startedAt: LocalDateTime

    public init(number: Int?, startedAt: LocalDateTime) {
        self.number = number
        self.startedAt = startedAt
    }

    /// A name whose date derives from the fingerprint (ADR-0002, ADR-0015).
    public init(number: Int?, fingerprint: PNFFingerprint) {
        self.init(
            number: number,
            startedAt: LocalDateTime(wallClockSeconds: TimeInterval(fingerprint.rawValue))
        )
    }
}

/// The dive computer an import is using, shown on the Import screen as its
/// name or, when unnamed, "Serial …" (ADR-0016).
public struct ImportComputer: Equatable, Sendable {
    public let serial: DiveComputerSerial
    public let name: String?

    public init(serial: DiveComputerSerial, name: String? = nil) {
        self.serial = serial
        self.name = name
    }

    /// User-facing label: the computer's name or "Serial <serial>".
    public var displayName: String {
        DiveComputer.displayName(serial: serial, name: name)
    }
}

/// Live progress events emitted by a manifest-driven BLE import session.
public enum ImportProgressEvent: Equatable, Sendable {
    /// Starting a bounded scan/connect attempt (~20 s timeout).
    case connecting
    /// Reading the dive computer's identity and manifest.
    case readingManifest
    /// The connected computer passed the naming guard; the import uses it.
    case computerIdentified(ImportComputer)
    /// The manifest was parsed; `diveCount` dives will be processed.
    case manifestLoaded(diveCount: Int)
    /// Started processing one manifest entry.
    case diveStarted(index: Int, total: Int, identity: SourceRecordIdentity)
    /// Finished processing one manifest entry (committed or skipped).
    case diveFinished(
        index: Int,
        total: Int,
        identity: SourceRecordIdentity,
        name: ImportDiveName,
        outcome: ImportProgressDiveOutcome
    )
}
