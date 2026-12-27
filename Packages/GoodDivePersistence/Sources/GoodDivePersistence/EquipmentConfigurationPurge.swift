import Foundation
import GoodDiveDomain

/// One-shot launch-time purge of stored `EquipmentConfiguration` records.
///
/// Equipment configurations are hidden from v1 (SPEC §1, §2.3, §6.2, §6.4);
/// this removes the stale records through the store so CloudKit sync deletes
/// them on other devices, and clears any Dive links to them. Remove it, with
/// its call in the app launch path, when the feature returns.
public enum EquipmentConfigurationPurge {
    /// UserDefaults key recording that this device has completed the purge.
    public static let completedKey = "GoodDive.equipmentConfigurationPurge.v1.completed"

    /// Clears Dive links, deletes every `EquipmentConfiguration`, and marks
    /// the purge complete. The flag is set only after every write succeeds, so
    /// a failure retries at the next launch.
    public static func runOnce(
        on store: any GoodDiveStore,
        defaults: UserDefaults = .standard
    ) async throws {
        guard !defaults.bool(forKey: completedKey) else { return }
        for dive in try await store.allDives() where dive.equipmentConfigurationID != nil {
            var unlinked = dive
            unlinked.equipmentConfigurationID = nil
            try await store.saveDive(unlinked)
        }
        for configuration in try await store.allEquipmentConfigurations() {
            try await store.deleteEquipmentConfiguration(id: configuration.id)
        }
        defaults.set(true, forKey: completedKey)
    }
}
