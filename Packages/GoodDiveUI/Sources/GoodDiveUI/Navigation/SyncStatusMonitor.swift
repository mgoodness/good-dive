import Foundation

/// CloudKit account availability as observed by the app target.
public enum SyncAccountState: Equatable, Sendable {
    case unknown
    case available
    case unavailable(reason: String)
}

/// One persistent-store CloudKit event observation.
public enum SyncEventOutcome: Equatable, Sendable {
    case started
    case succeeded(at: Date)
    case failed(reason: String)
}

/// Inputs to the pure sync-status reducer, allowing the app target's
/// CloudKit/CoreData observer to be tested without iCloud.
public enum SyncStatusSignal: Equatable, Sendable {
    case cloudKitEnabled(Bool)
    case account(SyncAccountState)
    case event(SyncEventOutcome)
}

/// Pure state machine mapping CloudKit observations to the user-visible
/// `SyncStatus` chip. Offline / signed-out states stay informational and never
/// block local-first behaviour (SPEC §3, §6.4).
public struct SyncStatusReducer: Sendable {
    private var cloudKitEnabled: Bool
    private var account: SyncAccountState = .unknown
    private var isSyncing = false
    private var lastSynced: Date?
    private var lastFailure: String?

    public init(cloudKitEnabled: Bool) {
        self.cloudKitEnabled = cloudKitEnabled
    }

    public var status: SyncStatus {
        guard cloudKitEnabled else { return .localOnly }
        switch account {
        case .unknown:
            return .syncing(lastSynced: lastSynced)
        case .unavailable(let reason):
            return .unavailable(reason: reason)
        case .available:
            if isSyncing {
                return .syncing(lastSynced: lastSynced)
            }
            if let lastFailure {
                return .unavailable(reason: lastFailure)
            }
            return .synced(lastSynced: lastSynced)
        }
    }

    @discardableResult
    public mutating func apply(_ signal: SyncStatusSignal) -> SyncStatus {
        switch signal {
        case .cloudKitEnabled(let enabled):
            cloudKitEnabled = enabled
        case .account(let state):
            account = state
            if case .unavailable = state {
                isSyncing = false
            }
            if case .available = state {
                lastFailure = nil
            }
        case .event(let outcome):
            switch outcome {
            case .started:
                isSyncing = true
                lastFailure = nil
            case .succeeded(let date):
                isSyncing = false
                lastFailure = nil
                lastSynced = date
            case .failed(let reason):
                isSyncing = false
                lastFailure = reason
            }
        }
        return status
    }
}
