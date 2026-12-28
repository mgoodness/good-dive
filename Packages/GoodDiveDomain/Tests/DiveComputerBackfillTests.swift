import Foundation
import Testing
import GoodDiveDomain

private let backfillEpoch = Date(timeIntervalSince1970: 1_800_000_000)

private func backfillDefaults() -> UserDefaults {
    let name = "DiveComputerBackfillTests-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: name)!
    defaults.removePersistentDomain(forName: name)
    return defaults
}

private func backfillRecord(
    serial: String,
    fingerprint: UInt32,
    startOffset: TimeInterval?
) -> SourceRecord {
    SourceRecord(
        computerSerial: DiveComputerSerial(serial),
        fingerprint: PNFFingerprint(rawValue: fingerprint),
        rawPNF: Data([0x01]),
        createdAt: backfillEpoch.addingTimeInterval(10_000),
        startDateTime: startOffset.map {
            LocalDateTime(storedWallClock: backfillEpoch.addingTimeInterval($0))
        },
        sampleCount: 1
    )
}

@Suite("Dive computer registry backfill")
struct DiveComputerBackfillTests {
    @Test("backfills one unnamed record per source serial using its latest dive date")
    func backfillsTwoSerialsIdempotently() async throws {
        let store = InMemoryGoodDiveStore()
        try await store.saveSourceRecord(
            backfillRecord(serial: "ABC123", fingerprint: 1, startOffset: 100)
        )
        try await store.saveSourceRecord(
            backfillRecord(serial: " abc123 ", fingerprint: 2, startOffset: 900)
        )
        try await store.saveSourceRecord(
            backfillRecord(serial: "ZZ999", fingerprint: 3, startOffset: 400)
        )
        // A manual dive with no source record contributes no serial.
        try await store.saveDive(
            Dive(id: UUID(), createdAt: backfillEpoch, startDateTime: LocalDateTime(storedWallClock: backfillEpoch))
        )

        let created = try await DiveComputerBackfill.backfill(on: store)
        #expect(created.count == 2)
        #expect(try await store.allDiveComputers().count == 2)

        let first = try #require(try await store.diveComputer(serial: DiveComputerSerial("ABC123")))
        #expect(first.name == nil)
        #expect(first.model == nil)
        #expect(first.firmware == nil)
        #expect(first.lastSeen == backfillEpoch.addingTimeInterval(900))

        let second = try #require(try await store.diveComputer(serial: DiveComputerSerial("ZZ999")))
        #expect(second.name == nil)
        #expect(second.lastSeen == backfillEpoch.addingTimeInterval(400))

        // Running again adds no records.
        let again = try await DiveComputerBackfill.backfill(on: store)
        #expect(again.isEmpty)
        #expect(try await store.allDiveComputers().count == 2)
    }

    @Test("keeps an existing named record and falls back to createdAt when a dive has no start")
    func keepsExistingRecordsAndFallsBackToCreatedAt() async throws {
        let store = InMemoryGoodDiveStore()
        let serial = DiveComputerSerial("ABC123")
        try await store.upsertDiveComputerMetadata(
            serial: serial,
            model: "Peregrine TX",
            firmware: "V105",
            lastSeen: backfillEpoch
        )
        try await store.setDiveComputerName("My Peregrine TX", for: serial)
        try await store.saveSourceRecord(
            backfillRecord(serial: "ABC123", fingerprint: 1, startOffset: 900)
        )
        try await store.saveSourceRecord(
            backfillRecord(serial: "NOSTART", fingerprint: 2, startOffset: nil)
        )

        let created = try await DiveComputerBackfill.backfill(on: store)
        #expect(created.map(\.serial) == [DiveComputerSerial("NOSTART")])

        let existing = try #require(try await store.diveComputer(serial: serial))
        #expect(existing.name == "My Peregrine TX")
        #expect(existing.model == "Peregrine TX")
        #expect(existing.lastSeen == backfillEpoch)
        let fallback = try #require(try await store.diveComputer(serial: DiveComputerSerial("NOSTART")))
        #expect(fallback.lastSeen == backfillEpoch.addingTimeInterval(10_000))
    }

    @Test("two stores backfill and name the same serial identically")
    func twoStoresConvergeOnOneRecordID() async throws {
        let storeA = InMemoryGoodDiveStore()
        let storeB = InMemoryGoodDiveStore()
        for store in [storeA, storeB] {
            try await store.saveSourceRecord(
                backfillRecord(serial: "ABC123", fingerprint: 1, startOffset: 100)
            )
        }

        let createdA = try await DiveComputerBackfill.backfill(on: storeA)
        let createdB = try await DiveComputerBackfill.backfill(on: storeB)
        #expect(createdA.map(\.id) == createdB.map(\.id))
        #expect(createdA.first?.id == DeterministicUUID.diveComputer(serial: DiveComputerSerial("ABC123")))

        try await storeA.setDiveComputerName("Backplate baby", for: DiveComputerSerial("ABC123"))
        try await storeB.setDiveComputerName("Backplate baby", for: DiveComputerSerial("ABC123"))
        #expect(try await storeA.allDiveComputers() == storeB.allDiveComputers())
        #expect(try await storeA.allDiveComputers().first?.id == createdA.first?.id)
    }

    @Test("one-time runOnce sets its flag only after backfilling and skips later runs")
    func runOnceSetsFlagAndSkipsLaterRuns() async throws {
        let store = InMemoryGoodDiveStore()
        let defaults = backfillDefaults()
        try await store.saveSourceRecord(
            backfillRecord(serial: "ABC123", fingerprint: 1, startOffset: 100)
        )

        try await DiveComputerBackfill.runOnce(on: store, defaults: defaults)
        #expect(defaults.bool(forKey: DiveComputerBackfill.completedKey))
        #expect(try await store.allDiveComputers().count == 1)

        // A later source record after the one-time pass is not backfilled.
        try await store.saveSourceRecord(
            backfillRecord(serial: "ZZ999", fingerprint: 2, startOffset: 200)
        )
        try await DiveComputerBackfill.runOnce(on: store, defaults: defaults)
        #expect(try await store.allDiveComputers().count == 1)
    }

    @Test("one-time runOnce on an empty store sets the flag")
    func runOnceOnEmptyStoreSetsFlag() async throws {
        let store = InMemoryGoodDiveStore()
        let defaults = backfillDefaults()
        try await DiveComputerBackfill.runOnce(on: store, defaults: defaults)
        #expect(defaults.bool(forKey: DiveComputerBackfill.completedKey))
        #expect(try await store.allDiveComputers().isEmpty)
    }
}
