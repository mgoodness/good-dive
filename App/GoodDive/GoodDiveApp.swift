import GoodDiveDomain
import GoodDiveImport
import GoodDivePersistence
import GoodDiveUI
import os
import SwiftUI

@main
struct GoodDiveApp: App {
    @State private var launch = AppLaunch()

    var body: some Scene {
        WindowGroup {
            content.task { await launch.open() }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch launch.phase {
        case .openingLogbook:
            ProgressView("Opening logbook…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityIdentifier("opening-logbook")
        case .ready(let store, _):
            // Offline-first: the shell never requires iCloud or network access;
            // sync state is informational only (SPEC §3, §6.4).
            GoodDiveRootView(
                store: store,
                syncStatus: launch.syncStatus,
                syncStatusUpdates: launch.syncStatusUpdates,
                importCentral: launch.importCentral,
                importContext: launch.importContext
            )
        case .unavailable(let reason):
            // No shell, no substitute store: the logbook that failed to open is
            // the only one this app may write to (#112).
            LogbookUnavailableView(message: reason)
        }
    }
}

/// Opens the logbook and owns everything that needs it: the reconcile observer,
/// the sync-status monitor and the one-shot launch maintenance passes.
///
/// Resolution is asynchronous because a logbook written by an older build is
/// rebuilt through the archive before it is handed to the shell (#112).
@MainActor
@Observable
final class AppLaunch {
    enum Phase {
        case openingLogbook
        case ready(store: any GoodDiveStore, usesCloudKit: Bool)
        case unavailable(String)
    }

    private(set) var phase: Phase = .openingLogbook
    private(set) var syncStatus: SyncStatus = .localOnly
    private(set) var syncStatusUpdates: AsyncStream<SyncStatus>?
    let importCentral: any BleCentral = CoreBluetoothCentral()
    let importContext: ImportRunContext

    @ObservationIgnored private var syncMonitor: CloudKitSyncMonitor?
    @ObservationIgnored private var reconcileObserver: ReconcileObserver?

    init() {
        self.importContext = ImportRunContextSource.current().context
    }

    /// Opens the logbook, then starts the launch maintenance passes. A logbook
    /// that cannot be opened leaves the app on the unavailable screen: no purge,
    /// backfill or reconcile runs against a store that is not the logbook.
    func open() async {
        guard case .openingLogbook = phase else { return }
        switch await GoodDiveAppStore.make() {
        case .unavailable(let reason):
            phase = .unavailable(reason)
        case .ready(let store, let usesCloudKit):
            phase = .ready(store: store, usesCloudKit: usesCloudKit)
            reconcileObserver = ReconcileObserver(store: store)
            startSyncMonitor(cloudKitEnabled: usesCloudKit)
            runLaunchMaintenance(on: store)
        }
    }

    /// Starts the informational sync monitor for the resolved backend.
    private func startSyncMonitor(cloudKitEnabled: Bool) {
        let monitor = CloudKitSyncMonitor(
            cloudKitEnabled: cloudKitEnabled,
            containerIdentifier: GoodDiveAppStore.cloudKitContainerIdentifier
        )
        syncMonitor = monitor
        syncStatus = monitor.currentStatus
        syncStatusUpdates = monitor.updates
        monitor.start()
    }

    /// Post-v1 (UI hidden, #69): one-shot purges of stored Weight checks and
    /// Equipment configurations. Remove each with its purge enum when the
    /// feature returns.
    private func runLaunchMaintenance(on store: any GoodDiveStore) {
        Task {
            do {
                try await WeightCheckPurge.runOnce(on: store)
            } catch {
                // The completed flag is unset on failure, so the purge retries next launch.
                Logger(subsystem: "com.gooddive.GoodDive", category: "WeightCheckPurge")
                    .error("Weight check purge failed: \(error.localizedDescription, privacy: .public)")
            }
            do {
                try await EquipmentConfigurationPurge.runOnce(on: store)
            } catch {
                // The completed flag is unset on failure, so the purge retries next launch.
                Logger(subsystem: "com.gooddive.GoodDive", category: "EquipmentConfigurationPurge")
                    .error(
                        "Equipment configuration purge failed: \(error.localizedDescription, privacy: .public)"
                    )
            }
            do {
                try await AIOffPressureSeriesCleanup.runOnce(on: store)
            } catch {
                // The completed flag is unset on failure, so the cleanup retries next launch.
                Logger(subsystem: "com.gooddive.GoodDive", category: "AIOffPressureSeriesCleanup")
                    .error(
                        "AI-off pressure cleanup failed: \(error.localizedDescription, privacy: .public)"
                    )
            }
            do {
                try await DiveComputerBackfill.runOnce(on: store)
            } catch {
                // The completed flag is unset on failure, so the backfill retries next launch.
                Logger(subsystem: "com.gooddive.GoodDive", category: "DiveComputerBackfill")
                    .error(
                        "Dive computer registry backfill failed: \(error.localizedDescription, privacy: .public)"
                    )
            }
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
/// constructing a CloudKit configuration or `CKContainer`. A logbook written by
/// an older build is rebuilt through the archive first, and one that cannot be
/// opened at all is reported, never replaced (#112). CloudKit and local share
/// one store URL so local-only data is picked up if the app later runs entitled.
enum GoodDiveAppStore {
    static let cloudKitContainerIdentifier = "iCloud.com.gooddive.GoodDive"

    static func make() async -> GoodDiveStoreSetup {
        await GoodDiveStoreFactory.make(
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
