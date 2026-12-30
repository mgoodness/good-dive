#if canImport(SwiftData)
    import Foundation
    import GoodDiveDomain

    /// Builds the app's `GoodDiveStore` (SPEC §3; ADR-0008, ADR-0019).
    ///
    /// CloudKit is only attempted when the process actually carries the CloudKit
    /// entitlement (`CloudKitCapability`): a missing entitlement does not reliably
    /// make `ModelContainer` throw, so constructing a CloudKit configuration
    /// without it would log `CKContainer` errors and report `usesCloudKit == true`
    /// while never syncing. Otherwise the local on-disk store is opened directly.
    /// The CloudKit and local configurations share the same store URL, so data
    /// logged while local-only is picked up if a later signed build syncs.
    ///
    /// A file holding none of this app's entities, or one whose metadata cannot
    /// be read, is reported unavailable rather than opened: additive inference
    /// would open either without an error and leave it looking like an empty
    /// logbook. A file this build does understand opens straight with the current
    /// schema — no migration stage, no rebuild.
    ///
    /// The guard is not a general model check: a file that carries both this
    /// app's entities and ones it does not declare classifies as current and is
    /// opened, so a shape like the retired `GoodDive-pre-rebaseline-*` backup
    /// still depends on no such store being left at the live URL.
    public enum GoodDiveStoreFactory {
        public static func make(
            cloudKitCapable: Bool,
            containerIdentifier: String,
            storeURL: URL
        ) async -> GoodDiveStoreSetup {
            switch StoreIdentity.state(of: storeURL) {
            case .foreign:
                // Another app's store: opening it could only write into data this
                // app does not own, and would then look like an empty logbook.
                return unavailable(because: "it is not a Good Dive logbook")
            case .unreadable:
                // The file is there but says nothing about what it holds, so
                // opening it would infer an empty logbook over whatever it is.
                return unavailable(because: "its contents could not be read")
            case .absent, .current:
                break
            }
            if cloudKitCapable {
                do {
                    let store = try SwiftDataGoodDiveStore.cloudKit(
                        containerIdentifier: containerIdentifier,
                        url: storeURL
                    )
                    // The first fetch, not the container, proves the store opens:
                    // `ModelContainer` defers touching the file, so a broken URL or
                    // an unreadable file only shows up here.
                    _ = try await store.settings()
                    return .ready(store: store, usesCloudKit: true)
                } catch {
                    // Entitled but the CloudKit container failed to open; fall back
                    // to the local store below.
                }
            }
            do {
                let store = try SwiftDataGoodDiveStore.local(url: storeURL)
                _ = try await store.settings()
                return .ready(store: store, usesCloudKit: false)
            } catch {
                return unavailable(error)
            }
        }

        /// The one wording shown on the unavailable-logbook screen.
        private static func unavailable(because reason: String) -> GoodDiveStoreSetup {
            .unavailable(reason: "The logbook could not be opened: \(reason).")
        }

        private static func unavailable(_ error: any Error) -> GoodDiveStoreSetup {
            .unavailable(reason: "The logbook could not be opened: \(error.localizedDescription)")
        }
    }
#endif
