import Foundation
import GoodDiveDomain

/// One-shot launch-time purge of stored `WeightCheck` records (#69).
///
/// Weight checks are hidden from v1 (SPEC §1, §2.3, §6.2, §6.4); this removes
/// the stale test records through the store so CloudKit sync deletes them on
/// other devices. It touches `WeightCheck` only; Equipment configurations
/// have their own `EquipmentConfigurationPurge`. Remove it, with its call in
/// the app launch path, when the feature returns.
public enum WeightCheckPurge {
    /// UserDefaults key recording that this device has completed the purge.
    public static let completedKey = "GoodDive.weightCheckPurge.v1.completed"

    /// Deletes every `WeightCheck` unless `defaults` records a completed purge.
    /// The flag is set only after every delete succeeds, so a failure retries
    /// at the next launch.
    public static func runOnce(
        on store: any GoodDiveStore,
        defaults: UserDefaults = .standard
    ) async throws {
        guard !defaults.bool(forKey: completedKey) else { return }
        for check in try await store.allWeightChecks() {
            try await store.deleteWeightCheck(id: check.id)
        }
        defaults.set(true, forKey: completedKey)
    }
}
