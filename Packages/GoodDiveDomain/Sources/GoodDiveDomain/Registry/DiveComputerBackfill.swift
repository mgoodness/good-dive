import Foundation

/// Creates unnamed **Dive computer** registry records for serials already on
/// Source records (ADR-0016). Idempotent: serials already in the registry are
/// left untouched, including any user-chosen name.
public enum DiveComputerBackfill {
    /// UserDefaults key recording that this device has completed the one-time
    /// launch backfill.
    public static let completedKey = "GoodDive.diveComputerBackfill.v1.completed"

    /// Creates one unnamed record per distinct source-record serial not
    /// already registered, with last-seen equal to that serial's latest dive
    /// date and model/firmware blank. Returns the records it created in
    /// deterministic id-ascending order.
    @discardableResult
    public static func backfill(on store: any GoodDiveStore) async throws -> [DiveComputer] {
        let existingSerials = Set(try await store.allDiveComputers().map(\.serial))
        var latestBySerial: [DiveComputerSerial: Date] = [:]
        for record in try await store.allSourceRecords() {
            let diveDate = record.startDateTime?.storedWallClock ?? record.createdAt
            if let current = latestBySerial[record.computerSerial] {
                if diveDate > current {
                    latestBySerial[record.computerSerial] = diveDate
                }
            } else {
                latestBySerial[record.computerSerial] = diveDate
            }
        }

        var created: [DiveComputer] = []
        for serial in latestBySerial.keys.sorted(by: { $0.rawValue < $1.rawValue }) {
            guard !existingSerials.contains(serial) else { continue }
            let computer = DiveComputer(serial: serial, lastSeen: latestBySerial[serial])
            try await store.saveDiveComputer(computer)
            created.append(computer)
        }
        return created.sorted { $0.id.uuidString < $1.id.uuidString }
    }

    /// Runs the backfill once per device unless `defaults` records a completed
    /// pass; the flag is set only after the backfill succeeds, so a failure
    /// retries at the next launch.
    public static func runOnce(
        on store: any GoodDiveStore,
        defaults: UserDefaults = .standard
    ) async throws {
        guard !defaults.bool(forKey: completedKey) else { return }
        _ = try await backfill(on: store)
        defaults.set(true, forKey: completedKey)
    }
}
