#if canImport(SwiftData)
import Foundation
import GoodDiveDomain

/// The app's resolved persistence backend and whether it syncs through
/// CloudKit (`usesCloudKit == false` means local-only, informational chip).
public struct GoodDiveStoreSetup: Sendable {
    public let store: any GoodDiveStore
    public let usesCloudKit: Bool

    public init(store: any GoodDiveStore, usesCloudKit: Bool) {
        self.store = store
        self.usesCloudKit = usesCloudKit
    }
}

/// Builds the app's `GoodDiveStore` with offline-safe fallbacks (SPEC §3;
/// ADR-0008).
///
/// CloudKit is only attempted when the process actually carries the CloudKit
/// entitlement (`CloudKitCapability`): a missing entitlement does not reliably
/// make `ModelContainer` throw, so constructing a CloudKit configuration
/// without it would log `CKContainer` errors and report `usesCloudKit == true`
/// while never syncing. Otherwise the local on-disk store is opened directly.
/// The CloudKit and local configurations share the same store URL, so data
/// logged while local-only is picked up if a later signed build syncs.
/// If the on-disk store cannot open, the in-memory reference store keeps the
/// app usable.
public enum GoodDiveStoreFactory {
    public static func make(
        cloudKitCapable: Bool,
        containerIdentifier: String,
        storeURL: URL
    ) -> GoodDiveStoreSetup {
        if cloudKitCapable {
            do {
                let store = try SwiftDataGoodDiveStore.cloudKit(
                    containerIdentifier: containerIdentifier,
                    url: storeURL
                )
                return GoodDiveStoreSetup(store: store, usesCloudKit: true)
            } catch {
                // Entitled but the CloudKit container failed to open; fall back
                // to the local store below.
            }
        }
        do {
            let store = try SwiftDataGoodDiveStore.local(url: storeURL)
            return GoodDiveStoreSetup(store: store, usesCloudKit: false)
        } catch {
            return GoodDiveStoreSetup(
                store: InMemoryGoodDiveStore(),
                usesCloudKit: false
            )
        }
    }
}
#endif
