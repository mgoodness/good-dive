import CoreData
import GoodDiveDomain
import GoodDivePersistence
import GoodDiveUI
import SwiftUI

@main
struct GoodDiveApp: App {
    private let store: any GoodDiveStore
    private let reconcileObserver: ReconcileObserver
    private let syncMonitor: CloudKitSyncMonitor

    init() {
        let resolved = GoodDiveAppStore.make()
        self.store = resolved.store
        self.reconcileObserver = ReconcileObserver(store: resolved.store)
        let monitor = CloudKitSyncMonitor(
            cloudKitEnabled: resolved.usesCloudKit,
            containerIdentifier: GoodDiveAppStore.cloudKitContainerIdentifier
        )
        self.syncMonitor = monitor
        monitor.start()
    }

    var body: some Scene {
        WindowGroup {
            // Offline-first: the shell never requires iCloud or network access;
            // sync state is informational only (SPEC §3, §6.4).
            GoodDiveRootView(
                store: store,
                syncStatus: syncMonitor.currentStatus,
                syncStatusUpdates: syncMonitor.updates,
                importTransportProvider: CoreBluetoothTransportProvider()
            )
        }
    }
}

/// Runs the app-level reconcile pass when CloudKit delivers a remote-change
/// notification (SPEC §3; ADR-0008). The launch pass is run by
/// `AppShellViewModel.load()`.
private final class ReconcileObserver: @unchecked Sendable {
    private var token: NSObjectProtocol?

    init(store: any GoodDiveStore) {
        guard let reconciler = store as? any ReconcileRunning else { return }
        token = NotificationCenter.default.addObserver(
            forName: .NSPersistentStoreRemoteChange,
            object: nil,
            queue: nil
        ) { _ in
            Task {
                try? await reconciler.runReconcile(now: Date())
            }
        }
    }

    deinit {
        if let token {
            NotificationCenter.default.removeObserver(token)
        }
    }
}

/// Builds the app's `GoodDiveStore` with offline-safe fallbacks.
///
/// CloudKit is the primary store (ADR-0008); if the CloudKit container cannot
/// be created (for example signed out of iCloud or missing iCloud capability),
/// fall back to a local on-disk SwiftData store and finally to the in-memory
/// reference store so the app remains fully usable offline.
enum GoodDiveAppStore {
    static let cloudKitContainerIdentifier = "iCloud.com.gooddive.GoodDive"

    struct ResolvedStore {
        let store: any GoodDiveStore
        let usesCloudKit: Bool
    }

    static func make() -> ResolvedStore {
        do {
            let store = try SwiftDataGoodDiveStore.cloudKit(
                containerIdentifier: cloudKitContainerIdentifier
            )
            return ResolvedStore(store: store, usesCloudKit: true)
        } catch {
            if let local = try? SwiftDataGoodDiveStore.local(url: localStoreURL()) {
                return ResolvedStore(store: local, usesCloudKit: false)
            }
            return ResolvedStore(store: InMemoryGoodDiveStore(), usesCloudKit: false)
        }
    }

    private static func localStoreURL() -> URL {
        let base = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first ?? FileManager.default.temporaryDirectory
        let directory = base.appendingPathComponent("GoodDive", isDirectory: true)
        try? FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        return directory.appendingPathComponent("GoodDive.store")
    }
}
