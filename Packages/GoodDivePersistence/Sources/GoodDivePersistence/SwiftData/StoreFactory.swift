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
    /// A local store written before the Teammate → Person rename is rebuilt once
    /// through the archive (`StoreRebaseline`); a store the current schema cannot
    /// open for any other reason is reported unavailable rather than replaced.
    ///
    /// The pre-rename check runs before the CloudKit attempt: an additive open —
    /// CloudKit or local — silently drops the old teammate table, so the rebuild has
    /// to happen before anything opens the file.
    public enum GoodDiveStoreFactory {
        public static func make(
            cloudKitCapable: Bool,
            containerIdentifier: String,
            storeURL: URL,
            now: Date = Date()
        ) async -> GoodDiveStoreSetup {
            switch StoreRebaseline.state(of: storeURL) {
            case .preRename:
                do {
                    let store = try await StoreRebaseline.rebuild(storeURL: storeURL, now: now)
                    // Local-only for this launch: the rebuilt store sits at the same
                    // URL, so a later entitled launch syncs through CloudKit.
                    return .ready(store: store, usesCloudKit: false)
                } catch {
                    return unavailable(error)
                }
            case .unknown:
                // The file is there but says nothing about what it holds. Opening it
                // is the one path that could drop the retired teammate table
                // without a word, so refuse and say so instead.
                return unavailable(because: "its contents could not be read")
            case .foreign:
                // Another app's store: opening it could only write into data this
                // app does not own, and would then look like an empty logbook.
                return unavailable(because: "it is not a Good Dive logbook")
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
