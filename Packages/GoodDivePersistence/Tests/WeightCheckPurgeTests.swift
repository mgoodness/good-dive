import Foundation
import Testing
import GoodDiveDomain
@testable import GoodDivePersistence

private let purgeEpoch = Date(timeIntervalSince1970: 1_800_000_000)

private func purgeUUID(_ value: Int) -> UUID {
    UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", value))!
}

private func makeDefaults() -> UserDefaults {
    let name = "WeightCheckPurgeTests-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: name)!
    defaults.removePersistentDomain(forName: name)
    return defaults
}

private func makeCheck(_ id: Int, configurationID: UUID) -> WeightCheck {
    WeightCheck(
        id: purgeUUID(id),
        createdAt: purgeEpoch,
        dateTime: purgeEpoch,
        equipmentConfigurationID: configurationID,
        waterType: .fresh,
        totalWeight: Mass(grams: 12_000),
        distribution: WeightDistribution(
            ditchable: Mass(grams: 4_000),
            backplate: Mass(grams: 4_000),
            trimPockets: Mass(grams: 4_000),
            ankleOther: Mass(grams: 0)
        ),
        tankGasState: .reserve,
        outcome: .neutral(stopDepth: Depth(millimetres: 3_000), reserveGas: Pressure(millibars: 50_000)),
        provenance: .legacyImported,
        isConfirmed: false,
        isPinned: false,
        isExcluded: false
    )
}

@Suite("Weight check launch purge")
struct WeightCheckPurgeTests {
    @Test("deletes every stored weight check and leaves equipment configurations")
    func deletesChecksKeepsConfigurations() async throws {
        let store = InMemoryGoodDiveStore()
        let configuration = EquipmentConfiguration(id: purgeUUID(1), createdAt: purgeEpoch, name: "Doubles")
        try await store.saveEquipmentConfiguration(configuration)
        try await store.saveWeightCheck(makeCheck(2, configurationID: configuration.id))
        try await store.saveWeightCheck(makeCheck(3, configurationID: configuration.id))

        try await WeightCheckPurge.runOnce(on: store, defaults: makeDefaults())

        #expect(try await store.allWeightChecks().isEmpty)
        #expect(try await store.allEquipmentConfigurations() == [configuration])
    }

    @Test("runs only once: checks saved after the first purge survive")
    func runsOnce() async throws {
        let store = InMemoryGoodDiveStore()
        let defaults = makeDefaults()
        let configurationID = purgeUUID(1)
        try await store.saveWeightCheck(makeCheck(2, configurationID: configurationID))

        try await WeightCheckPurge.runOnce(on: store, defaults: defaults)
        try await store.saveWeightCheck(makeCheck(3, configurationID: configurationID))
        try await WeightCheckPurge.runOnce(on: store, defaults: defaults)

        #expect(try await store.allWeightChecks().map(\.id) == [purgeUUID(3)])
    }

    @Test("is idempotent on an empty store and still sets the flag")
    func emptyStoreSetsFlag() async throws {
        let store = InMemoryGoodDiveStore()
        let defaults = makeDefaults()

        try await WeightCheckPurge.runOnce(on: store, defaults: defaults)

        #expect(defaults.bool(forKey: WeightCheckPurge.completedKey))
        #expect(try await store.allWeightChecks().isEmpty)
    }
}
