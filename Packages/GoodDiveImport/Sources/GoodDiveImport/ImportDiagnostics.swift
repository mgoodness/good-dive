import Foundation

/// Recovery action paired with a permission/environment state.
public enum ImportRecoveryAction: String, Equatable, Sendable, CaseIterable {
    case none
    case turnOnBluetooth
    case openSettings
}

/// Boundary-set permission/environment states presented as preconditions with
/// a plain recovery path, not failure alerts (SPEC §4.3; ADR-0012).
public enum ImportEnvironmentState: Equatable, Sendable, CaseIterable {
    case ready
    case bluetoothOff
    case bluetoothAccessDenied

    public var message: String {
        switch self {
        case .ready:
            return "Bluetooth ready. Connect your dive computer to import dives."
        case .bluetoothOff:
            return "Bluetooth is off. Turn on Bluetooth to import dives."
        case .bluetoothAccessDenied:
            return "Bluetooth access is denied. Open Settings and allow Bluetooth access to import dives."
        }
    }

    public var recoveryAction: ImportRecoveryAction {
        switch self {
        case .ready:
            return .none
        case .bluetoothOff:
            return .turnOnBluetooth
        case .bluetoothAccessDenied:
            return .openSettings
        }
    }
}

/// Final outcome recorded for an import diagnostics session.
public enum ImportDiagnosticsOutcome: String, Equatable, Sendable {
    case completed
    case cancelled
    case failed
}

/// What kind of session a diagnostics entry records.
public enum ImportDiagnosticsKind: String, Equatable, Sendable {
    case importSession = "import"
    case clockSync = "clock sync"
}

/// One command or pipeline step recorded in local diagnostics. Deliberately
/// carries only protocol metadata — never dive content, sites, teammates,
/// notes or pressure values.
public struct ImportDiagnosticsStep: Equatable, Sendable {
    public let command: String
    public let outcome: String
    public let requestBytes: Int
    public let responseBytes: Int
    public let errorCode: String?

    public init(
        command: String,
        outcome: String,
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

/// One local-only diagnostics session: timestamps, app/OS versions, device
/// identity/firmware/logversion, step outcomes, byte counts and error codes.
/// Excluded from CloudKit and the user archive.
public struct ImportDiagnosticsSession: Equatable, Sendable {
    public let kind: ImportDiagnosticsKind
    public let startedAt: Date
    public var endedAt: Date?
    public let appVersion: String
    public let osVersion: String
    public let deviceName: String?
    public var deviceSerial: String?
    public var deviceModel: Int?
    public var firmware: String?
    public var logversion: Int?
    public var steps: [ImportDiagnosticsStep]
    public var totalBytesReceived: Int
    public var errorCodes: [String]
    public var outcome: ImportDiagnosticsOutcome?

    public init(
        kind: ImportDiagnosticsKind = .importSession,
        startedAt: Date,
        endedAt: Date? = nil,
        appVersion: String,
        osVersion: String,
        deviceName: String? = nil,
        deviceSerial: String? = nil,
        deviceModel: Int? = nil,
        firmware: String? = nil,
        logversion: Int? = nil,
        steps: [ImportDiagnosticsStep] = [],
        totalBytesReceived: Int = 0,
        errorCodes: [String] = [],
        outcome: ImportDiagnosticsOutcome? = nil
    ) {
        self.kind = kind
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.appVersion = appVersion
        self.osVersion = osVersion
        self.deviceName = deviceName
        self.deviceSerial = deviceSerial
        self.deviceModel = deviceModel
        self.firmware = firmware
        self.logversion = logversion
        self.steps = steps
        self.totalBytesReceived = totalBytesReceived
        self.errorCodes = errorCodes
        self.outcome = outcome
    }
}

/// Local-only ring buffer of the last ~10 import sessions, exportable as
/// plain text via a share sheet. Never persisted in CloudKit or the user
/// archive.
public actor ImportDiagnosticsLog {
    public static let defaultMaxSessions = 10

    private var storage: [ImportDiagnosticsSession] = []
    public let maxSessions: Int

    public init(maxSessions: Int = ImportDiagnosticsLog.defaultMaxSessions) {
        self.maxSessions = max(1, maxSessions)
    }

    public func append(_ session: ImportDiagnosticsSession) {
        storage.append(session)
        if storage.count > maxSessions {
            storage.removeFirst(storage.count - maxSessions)
        }
    }

    public func sessions() -> [ImportDiagnosticsSession] {
        storage
    }

    public func latestSession() -> ImportDiagnosticsSession? {
        storage.last
    }

    public func clear() {
        storage.removeAll()
    }

    public func exportText() -> String {
        var lines = ["Good Dive Import Diagnostics"]
        let formatter = ISO8601DateFormatter()
        for (index, session) in storage.enumerated() {
            lines.append("")
            lines.append("Session \(index + 1) — \(formatter.string(from: session.startedAt))")
            if let endedAt = session.endedAt {
                lines.append("Ended: \(formatter.string(from: endedAt))")
            }
            lines.append("Kind: \(session.kind.rawValue)")
            lines.append("App: \(session.appVersion); OS: \(session.osVersion)")
            var deviceParts: [String] = []
            if let deviceName = session.deviceName {
                deviceParts.append("name=\(deviceName)")
            }
            if let deviceSerial = session.deviceSerial {
                deviceParts.append("serial=\(deviceSerial)")
            }
            if let deviceModel = session.deviceModel {
                deviceParts.append("model=\(deviceModel)")
            }
            if let firmware = session.firmware {
                deviceParts.append("firmware=\(firmware)")
            }
            if let logversion = session.logversion {
                deviceParts.append("logversion=\(logversion)")
            }
            lines.append(
                "Device: \(deviceParts.isEmpty ? "unknown" : deviceParts.joined(separator: ", "))"
            )
            lines.append("Outcome: \(session.outcome?.rawValue ?? "incomplete")")
            if session.steps.isEmpty {
                lines.append("Steps: none")
            } else {
                lines.append("Steps:")
                for step in session.steps {
                    var line =
                        "  - \(step.command): \(step.outcome) (request \(step.requestBytes) B, response \(step.responseBytes) B)"
                    if let errorCode = step.errorCode {
                        line += " error=\(errorCode)"
                    }
                    lines.append(line)
                }
            }
            lines.append("Total bytes received: \(session.totalBytesReceived)")
            lines.append(
                "Error codes: \(session.errorCodes.isEmpty ? "none" : session.errorCodes.joined(separator: ", "))"
            )
        }
        return lines.joined(separator: "\n")
    }
}

/// Collects BLE command steps for one pipeline run.
actor ImportStepCollector: BleSessionObserver {
    private var steps: [BleSessionStep] = []

    func recordStep(_ step: BleSessionStep) async {
        steps.append(step)
    }

    func snapshot() -> [BleSessionStep] {
        steps
    }
}

enum ImportDiagnosticsRecorder {
    /// Entry for a connect attempt that ended before any BLE step ran: no
    /// steps, byte counts or device identity were observed.
    static func preStepSession(
        kind: ImportDiagnosticsKind,
        startedAt: Date,
        endedAt: Date,
        context: ImportRunContext,
        outcome: ImportDiagnosticsOutcome,
        failureCode: String?
    ) -> ImportDiagnosticsSession {
        ImportDiagnosticsSession(
            kind: kind,
            startedAt: startedAt,
            endedAt: endedAt,
            appVersion: context.appVersion,
            osVersion: context.osVersion,
            deviceName: context.deviceName,
            steps: [],
            totalBytesReceived: 0,
            errorCodes: failureCode.map { [$0] } ?? [],
            outcome: outcome
        )
    }

    static func finalized(
        _ initial: ImportDiagnosticsSession,
        collector: ImportStepCollector,
        endedAt: Date,
        outcome: ImportDiagnosticsOutcome,
        failureCode: String?
    ) async -> ImportDiagnosticsSession {
        var session = initial
        let collected = await collector.snapshot()
        session.steps.append(
            contentsOf: collected.map { step in
                ImportDiagnosticsStep(
                    command: step.command,
                    outcome: step.outcome.rawValue,
                    requestBytes: step.requestBytes,
                    responseBytes: step.responseBytes,
                    errorCode: step.errorCode
                )
            }
        )
        session.totalBytesReceived = session.steps.reduce(0) { $0 + $1.responseBytes }
        var codes: [String] = []
        for step in session.steps {
            if let code = step.errorCode, !codes.contains(code) {
                codes.append(code)
            }
        }
        if let failureCode, !codes.contains(failureCode) {
            codes.append(failureCode)
        }
        session.errorCodes = codes
        session.endedAt = endedAt
        session.outcome = outcome
        return session
    }
}
