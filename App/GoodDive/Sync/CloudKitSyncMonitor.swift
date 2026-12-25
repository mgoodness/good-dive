import CoreData
import CloudKit
import Foundation
import GoodDiveUI

/// Observes CloudKit account availability and `NSPersistentCloudKitContainer`
/// sync events and publishes `SyncStatus` updates for the app-shell chip
/// (SPEC §3, §6.4). Signed-out/offline states remain informational.
final class CloudKitSyncMonitor: @unchecked Sendable {
    private let cloudKitEnabled: Bool
    private let containerIdentifier: String
    private let lock = NSLock()
    private var reducer: SyncStatusReducer
    private var observer: NSObjectProtocol?
    private let continuation: AsyncStream<SyncStatus>.Continuation
    let updates: AsyncStream<SyncStatus>

    init(cloudKitEnabled: Bool, containerIdentifier: String) {
        self.cloudKitEnabled = cloudKitEnabled
        self.containerIdentifier = containerIdentifier
        self.reducer = SyncStatusReducer(cloudKitEnabled: cloudKitEnabled)
        let (stream, continuation) = AsyncStream.makeStream(
            of: SyncStatus.self,
            bufferingPolicy: .bufferingNewest(8)
        )
        self.updates = stream
        self.continuation = continuation
        self.continuation.yield(reducer.status)
    }

    var currentStatus: SyncStatus {
        lock.lock()
        defer { lock.unlock() }
        return reducer.status
    }

    func start() {
        // Local-only/entitled-false stores never construct a CKContainer or
        // observe CloudKit events; the chip stays quietly local-only.
        guard cloudKitEnabled else { return }
        observeEvents()
        refreshAccountStatus()
    }

    private func observeEvents() {
        observer = NotificationCenter.default.addObserver(
            forName: NSPersistentCloudKitContainer.eventChangedNotification,
            object: nil,
            queue: nil
        ) { [weak self] notification in
            guard let self,
                  let event = notification.userInfo?[
                      NSPersistentCloudKitContainer.eventNotificationUserInfoKey
                  ] as? NSPersistentCloudKitContainer.Event
            else { return }
            let outcome: SyncEventOutcome
            if event.endDate == nil {
                outcome = .started
            } else if event.succeeded {
                outcome = .succeeded(at: event.endDate ?? Date())
            } else {
                outcome = .failed(
                    reason: event.error?.localizedDescription ?? "iCloud sync failed"
                )
            }
            self.apply(.event(outcome))
        }
    }

    private func refreshAccountStatus() {
        let container = CKContainer(identifier: containerIdentifier)
        container.accountStatus { [weak self] status, error in
            guard let self else { return }
            let state: SyncAccountState
            if let error {
                state = .unavailable(reason: error.localizedDescription)
            } else {
                switch status {
                case .available:
                    state = .available
                case .noAccount:
                    state = .unavailable(reason: "Signed out of iCloud")
                case .restricted:
                    state = .unavailable(reason: "iCloud restricted")
                case .couldNotDetermine:
                    state = .unavailable(reason: "iCloud unavailable")
                case .temporarilyUnavailable:
                    state = .unavailable(reason: "iCloud temporarily unavailable")
                @unknown default:
                    state = .unavailable(reason: "iCloud unavailable")
                }
            }
            self.apply(.account(state))
        }
    }

    private func apply(_ signal: SyncStatusSignal) {
        lock.lock()
        let status = reducer.apply(signal)
        lock.unlock()
        continuation.yield(status)
    }

    deinit {
        if let observer {
            NotificationCenter.default.removeObserver(observer)
        }
        continuation.finish()
    }
}
