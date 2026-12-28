import Foundation

/// Typed failures of the automatic **Clock sync** at the start of an import.
/// A failed sync never affects the import.
public enum ClockSyncFailure: Error, Equatable, Sendable {
    /// A command timed out after the session connected.
    case sessionTimeout
    /// The connection dropped before the sync finished.
    case disconnected
    /// The computer or protocol rejected the exchange (NAK, malformed reply).
    case rejected(code: String)

    public var errorCode: String {
        switch self {
        case .sessionTimeout: "session_timeout"
        case .disconnected: "disconnected"
        case .rejected(let code): code
        }
    }

    public var message: String {
        switch self {
        case .sessionTimeout:
            return "The dive computer stopped responding — its clock may not have been set"
        case .disconnected:
            return "Connection lost — its clock may not have been set"
        case .rejected:
            return "The dive computer rejected the clock sync — its clock was not changed"
        }
    }

    public static func map(_ error: Error) -> ClockSyncFailure {
        if let failure = error as? ClockSyncFailure {
            return failure
        }
        if let bleError = error as? BleV1Error {
            switch bleError {
            case .timeout: return .sessionTimeout
            default: return .rejected(code: bleError.diagnosticsCode)
            }
        }
        if error is SlipError {
            return .rejected(code: "slip_error")
        }
        return .disconnected
    }
}

/// The app device's current **Local date-time** as the seconds value a
/// computer clock expects: wall-clock fields read as if they were UTC
/// (ADR-0015: no zone, no UTC conversion on the wire).
public enum LocalWallClock {
    public static func seconds(at instant: Date = Date(), in zone: TimeZone = .current) -> UInt32 {
        let local = Int64(instant.timeIntervalSince1970.rounded(.down)) + Int64(zone.secondsFromGMT(for: instant))
        return UInt32(clamping: max(0, local))
    }
}
