import Foundation

/// Result of a successful manual **Clock sync**.
public struct ClockSyncResult: Equatable, Sendable {
    /// Local wall-clock seconds since 1970 written to the computer.
    public let localSeconds: UInt32

    public init(localSeconds: UInt32) {
        self.localSeconds = localSeconds
    }
}

/// Typed failures of a **Clock sync**. A failed sync never affects an import.
public enum ClockSyncFailure: Error, Equatable, Sendable {
    /// Another import or clock sync is already running.
    case busy
    /// The computer is not a supported Peregrine TX model; nothing was written.
    case unsupportedModel(UInt8)
    /// The bounded connect attempt timed out (~20 s).
    case connectionTimeout
    /// A command timed out after the session connected.
    case sessionTimeout
    /// The connection dropped before the sync finished.
    case disconnected
    /// The computer or protocol rejected the exchange (NAK, malformed reply).
    case rejected(code: String)

    public var errorCode: String {
        switch self {
        case .busy: "busy"
        case .unsupportedModel: "unsupported_model"
        case .connectionTimeout: "timeout"
        case .sessionTimeout: "session_timeout"
        case .disconnected: "disconnected"
        case .rejected(let code): code
        }
    }

    public var message: String {
        switch self {
        case .busy:
            return "An import is running — wait for it to finish before syncing the clock"
        case .unsupportedModel(let model):
            return "Unsupported device: unrecognised model \(model); the clock was not changed"
        case .connectionTimeout:
            return ImportFailure.connectTimeoutGuidance
        case .sessionTimeout:
            return "The computer stopped responding — the clock may not have been set. Try again"
        case .disconnected:
            return "Connection lost — the clock may not have been set. Try again"
        case .rejected:
            return "The computer rejected the clock update — the clock was not changed"
        }
    }

    public static func map(_ error: Error) -> ClockSyncFailure {
        if let failure = error as? ClockSyncFailure {
            return failure
        }
        if let failure = error as? ImportFailure {
            switch failure {
            case .connectionTimeout: return .connectionTimeout
            case .sessionTimeout: return .sessionTimeout
            case .disconnected: return .disconnected
            case .refused(let refusal):
                if case .unsupportedModel(let model?) = refusal {
                    return .unsupportedModel(model)
                }
                return .rejected(code: refusal.errorCode)
            }
        }
        if let bleError = error as? BleV1Error {
            switch bleError {
            case .unsupportedModel(let model): return .unsupportedModel(model)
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
