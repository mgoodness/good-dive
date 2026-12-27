import Foundation
import Testing
import GoodDiveDomain
@testable import GoodDivePersistence

private let equipmentPurgeEpoch = Date(timeIntervalSince1970: 1_800_000_000)

private func equipmentPurgeUUID(_ value: Int) -> UUID {
    UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", value))!
}

private func makeEquipmentDefaults() -> UserDefaults {
    let name = "EquipmentConfigurationPurgeTests-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: name)!
    defaults.removePersistentDomain(forName: name)
    return defaults
}

private func makeConfiguration(_ id: Int, name: String = "Doubles") -> EquipmentConfiguration {
    EquipmentConfiguration(id: equipmentPurgeUUID(id), createdAt: equipmentPurgeEpoch, name: name)
}

@Suite("Equipment configuration launch purge")
struct EquipmentConfigurationPurgeTests {
    @Test("deletes every stored equipment configuration and clears Dive links")
    func deletesConfigurationsAndClearsDiveLinks() async throws {
        let store = InMemoryGoodDiveStore()
        let configuration = makeConfiguration(1)
        try await store.saveEquipmentConfiguration(configuration)
        var dive = Dive(
            id: equipmentPurgeUUID(2),
            createdAt: equipmentPurgeEpoch,
            name: "Wall dive",
            equipmentConfigurationID: configuration.id
        )
        try await store.saveDive(dive)

        try await EquipmentConfigurationPurge.runOnce(on: store, defaults: makeEquipmentDefaults())

        #expect(try await store.allEquipmentConfigurations().isEmpty)
        dive.equipmentConfigurationID = nil
        #expect(try await store.dive(id: dive.id) == dive)
    }

    @Test("runs only once: configurations saved after the first purge survive")
    func runsOnce() async throws {
        let store = InMemoryGoodDiveStore()
        let defaults = makeEquipmentDefaults()
        try await store.saveEquipmentConfiguration(makeConfiguration(1))
        try await EquipmentConfigurationPurge.runOnce(on: store, defaults: defaults)
        try await store.saveEquipmentConfiguration(makeConfiguration(3, name: "Wetsuit"))

        try await EquipmentConfigurationPurge.runOnce(on: store, defaults: defaults)

        #expect(try await store.allEquipmentConfigurations().map(\.id) == [equipmentPurgeUUID(3)])
    }

    @Test("is idempotent on an empty store and still sets the flag")
    func emptyStoreSetsFlag() async throws {
        let store = InMemoryGoodDiveStore()
        let defaults = makeEquipmentDefaults()

        try await EquipmentConfigurationPurge.runOnce(on: store, defaults: defaults)

        #expect(defaults.bool(forKey: EquipmentConfigurationPurge.completedKey))
        #expect(try await store.allEquipmentConfigurations().isEmpty)
    }
}
