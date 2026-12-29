import Foundation
#if canImport(Security)
    import Security
#endif

/// Probes whether the running process is signed with the iCloud/CloudKit
/// entitlement for the app's private container.
///
/// SwiftData's CloudKit configuration does not reliably throw when the
/// entitlement is missing: CoreData logs a `CKContainer` entitlement error and
/// the container still appears to initialise. Unsigned/"Sign to Run Locally"
/// builds, test bundles and Linux therefore must be gated on this pure probe
/// before constructing a CloudKit configuration, so they take the local
/// on-disk store path with `usesCloudKit == false`.
public enum CloudKitCapability {
    public static let servicesEntitlementKey = "com.apple.developer.icloud-services"
    public static let containerIdentifiersEntitlementKey = "com.apple.developer.icloud-container-identifiers"
    public static let cloudKitServiceValue = "CloudKit"

    /// Whether the `com.apple.developer.icloud-services` values include
    /// `CloudKit`. `CloudKit-Anonymous` alone is not enough for the private
    /// database the app syncs through.
    public static func includesCloudKit(services: [String]) -> Bool {
        services.contains(cloudKitServiceValue)
    }

    /// Whether both the service entitlement and the container identifier
    /// entitlement permit the app's CloudKit container.
    public static func supportsCloudKit(
        services: [String],
        containerIdentifiers: [String],
        containerIdentifier: String
    ) -> Bool {
        includesCloudKit(services: services)
            && containerIdentifiers.contains(containerIdentifier)
    }

    /// Reads the current process's code-signing entitlements. Returns `false`
    /// when the process is unsigned/unentitled or the platform cannot probe
    /// entitlements.
    ///
    /// `SecTask` is only exposed by the macOS Security SDK; on iOS (including
    /// iOS Simulator) `canImport(Security)` is true without `SecTask`. Signed
    /// iOS device builds can only be installed through a provisioning profile
    /// carrying the app's entitlements, so they assume CloudKit is available;
    /// Simulator builds are unsigned and take the local-only path.
    public static func isAvailable(containerIdentifier: String? = nil) -> Bool {
        #if os(macOS) && canImport(Security)
            guard let task = SecTaskCreateFromSelf(nil) else { return false }
            guard
                let services = SecTaskCopyValueForEntitlement(
                    task,
                    servicesEntitlementKey as CFString,
                    nil
                ) as? [String]
            else {
                return false
            }
            guard let containerIdentifier else {
                return includesCloudKit(services: services)
            }
            guard
                let containerIdentifiers = SecTaskCopyValueForEntitlement(
                    task,
                    containerIdentifiersEntitlementKey as CFString,
                    nil
                ) as? [String]
            else {
                return false
            }
            return supportsCloudKit(
                services: services,
                containerIdentifiers: containerIdentifiers,
                containerIdentifier: containerIdentifier
            )
        #elseif os(iOS) && !targetEnvironment(simulator)
            return true
        #else
            return false
        #endif
    }
}
