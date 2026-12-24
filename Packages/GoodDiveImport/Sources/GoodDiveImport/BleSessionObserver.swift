import Foundation

/// Outcome of one BLE command exchange recorded for diagnostics.
public enum BleStepOutcome: String, Equatable, Sendable {
    case ok
    case error
}

/// One command-level BLE session step. Contains only protocol metadata: no
/// dive content, sites, teammates, notes or pressure data.
public struct BleSessionStep: Equatable, Sendable {
    public let command: String
    public let outcome: BleStepOutcome
    public let requestBytes: Int
    public let responseBytes: Int
    public let errorCode: String?

    public init(
        command: String,
        outcome: BleStepOutcome,
        requestBytes: Int,
        responseBytes: Int,
        errorCode: String?
    ) {
        self.command = command
        self.outcome = outcome
        self.requestBytes = requestBytes
        self.responseBytes = responseBytes
        self.errorCode = errorCode
    }
}

/// Observer seam for recording protocol-level session steps.
public protocol BleSessionObserver: Sendable {
    func recordStep(_ step: BleSessionStep) async
}
