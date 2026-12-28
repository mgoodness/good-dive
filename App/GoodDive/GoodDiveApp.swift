import CoreData
import GoodDiveDomain
import GoodDiveImport
import GoodDivePersistence
import GoodDiveUI
import os
import SwiftUI

@main
struct GoodDiveApp: App {
    private let store: any GoodDiveStore
    private let reconcileObserver: ReconcileObserver
    private let syncMonitor: CloudKitSyncMonitor
    private let importContext: ImportRunContext

    init() {
        let resolved = GoodDiveAppStore.make()
        self.store = resolved.store
        self.importContext = ImportRunContextSource.current().context
        // Post-v1 (UI hidden, #69): one-shot purges of stored Weight checks and
        // Equipment configurations. Remove each with its purge enum when the
        // feature returns.
        let purgeStore = resolved.store
        Task {
            do {
                try await WeightCheckPurge.runOnce(on: purgeStore)
            } catch {
                // The completed flag is unset on failure, so the purge retries next launch.
                Logger(subsystem: "com.gooddive.GoodDive", category: "WeightCheckPurge")
                    .error("Weight check purge failed: \(error.localizedDescription, privacy: .public)")
            }
            do {
                try await EquipmentConfigurationPurge.runOnce(on: purgeStore)
            } catch {
                // The completed flag is unset on failure, so the purge retries next launch.
                Logger(subsystem: "com.gooddive.GoodDive", category: "EquipmentConfigurationPurge")
                    .error(
                        "Equipment configuration purge failed: \(error.localizedDescription, privacy: .public)"
                    )
            }
            do {
                try await AIOffPressureSeriesCleanup.runOnce(on: purgeStore)
            } catch {
                // The completed flag is unset on failure, so the cleanup retries next launch.
                Logger(subsystem: "com.gooddive.GoodDive", category: "AIOffPressureSeriesCleanup")
                    .error(
                        "AI-off pressure cleanup failed: \(error.localizedDescription, privacy: .public)"
                    )
            }
            do {
                try await DiveComputerBackfill.runOnce(on: purgeStore)
            } catch {
                // The completed flag is unset on failure, so the backfill retries next launch.
                Logger(subsystem: "com.gooddive.GoodDive", category: "DiveComputerBackfill")
                    .error(
                        "Dive computer registry backfill failed: \(error.localizedDescription, privacy: .public)"
                    )
            }
        }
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
                importCentral: CoreBluetoothCentral(),
                importContext: importContext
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
/// CloudKit is the primary store only when this process carries the CloudKit
/// entitlement (ADR-0008); unsigned, "Sign to Run Locally" and Linux/test
/// builds go straight to the local on-disk SwiftData store without
/// constructing a CloudKit configuration or `CKContainer`. If the on-disk
/// store cannot open, the in-memory reference store keeps the app usable
/// offline. CloudKit and local share one store URL so local-only data is
/// picked up if the app later runs entitled.
enum GoodDiveAppStore {
    static let cloudKitContainerIdentifier = "iCloud.com.gooddive.GoodDive"

    static func make() -> GoodDiveStoreSetup {
        GoodDiveStoreFactory.make(
            cloudKitCapable: CloudKitCapability.isAvailable(
                containerIdentifier: cloudKitContainerIdentifier
            ),
            containerIdentifier: cloudKitContainerIdentifier,
            storeURL: storeURL()
        )
    }

    private static func storeURL() -> URL {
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
