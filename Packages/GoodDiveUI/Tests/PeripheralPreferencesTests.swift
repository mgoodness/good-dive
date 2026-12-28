import Foundation
import Testing
import GoodDiveDomain
@testable import GoodDiveUI

/// Device-local, unsynced scan knowledge (ADR-0016): which CoreBluetooth
/// peripheral identifier is which **Dive computer**, and which one the diver
/// prefers. Never part of the synced store or the export archive.
@Suite("Peripheral preferences")
struct PeripheralPreferencesTests {
    private func makeDefaults() -> (UserDefaults, String) {
        let suite = "PeripheralPreferencesTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return (defaults, suite)
    }

    @Test("a peripheral identifier→serial entry round-trips through a fresh instance")
    func recordRoundTrips() {
        let (defaults, suite) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let serial = DiveComputerSerial("AB12CD34")

        PeripheralPreferences(defaults: defaults).record(
            serial: serial,
            forPeripheral: "peripheral-a"
        )

        #expect(
            PeripheralPreferences(defaults: defaults).serial(forPeripheral: "peripheral-a") == serial
        )
        #expect(PeripheralPreferences(defaults: defaults).serial(forPeripheral: "peripheral-b") == nil)
    }

    @Test("a peripheral that now maps to another serial drops the stale entry for that serial")
    func recordingReplacesStaleIdentifierForSameSerial() {
        let (defaults, suite) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let serial = DiveComputerSerial("AB12CD34")
        let preferences = PeripheralPreferences(defaults: defaults)

        preferences.record(serial: serial, forPeripheral: "peripheral-old")
        preferences.record(serial: serial, forPeripheral: "peripheral-new")

        #expect(preferences.serial(forPeripheral: "peripheral-old") == nil)
        #expect(preferences.serial(forPeripheral: "peripheral-new") == serial)
    }

    @Test("recorded serials stay distinct across peripherals")
    func distinctPeripheralsKeepDistinctSerials() {
        let (defaults, suite) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let preferences = PeripheralPreferences(defaults: defaults)

        preferences.record(serial: DiveComputerSerial("AB12CD34"), forPeripheral: "peripheral-a")
        preferences.record(serial: DiveComputerSerial("EF56AB78"), forPeripheral: "peripheral-b")

        #expect(preferences.serial(forPeripheral: "peripheral-a") == DiveComputerSerial("AB12CD34"))
        #expect(preferences.serial(forPeripheral: "peripheral-b") == DiveComputerSerial("EF56AB78"))
    }

    @Test("the preferred peripheral starts unset, persists, and clears")
    func preferencePersistsAndClears() {
        let (defaults, suite) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        #expect(PeripheralPreferences(defaults: defaults).preferredPeripheral == nil)

        PeripheralPreferences(defaults: defaults).setPreferredPeripheral("peripheral-b")
        #expect(PeripheralPreferences(defaults: defaults).preferredPeripheral == "peripheral-b")

        PeripheralPreferences(defaults: defaults).setPreferredPeripheral(nil)
        #expect(PeripheralPreferences(defaults: defaults).preferredPeripheral == nil)
    }

    @Test("the identifier→serial map is not in the export archive")
    func mapIsNotArchived() async throws {
        let (defaults, suite) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = InMemoryGoodDiveStore()
        let serial = DiveComputerSerial("AB12CD34")
        try await store.setDiveComputerName("My Peregrine TX", for: serial)
        PeripheralPreferences(defaults: defaults).record(serial: serial, forPeripheral: "peripheral-a")
        PeripheralPreferences(defaults: defaults).setPreferredPeripheral("peripheral-a")

        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("good-dive-peripheral-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = try await StoreExportArchiveService(
            store: store,
            directory: directory
        ).exportArchive()
        let zip = try ZipArchive.read(Data(contentsOf: url))
        let archivedText = zip.entries.compactMap { String(data: $0.data, encoding: .utf8) }
            .joined(separator: "\n")

        #expect(zip.paths.contains { $0.contains("dive-computers") })
        #expect(archivedText.contains("My Peregrine TX"))
        #expect(!archivedText.contains("peripheral-a"))
    }
}
