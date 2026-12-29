#if canImport(SwiftData)
import CoreData
import Foundation
import SwiftData
import GoodDiveDomain

/// Rebuilds an on-disk logbook whose model set an older build wrote, so the app
/// opens it with the current schema (#112; ADR-0019).
///
/// The Teammate → Person rename cannot travel through `SchemaMigrationPlan`.
/// `GoodDiveSchemaV1` was never frozen: its `models` pointed at the live model
/// classes, so every additive attribute added since first release changed v1's
/// per-entity model hashes. A real device's store stamps the hashes its own
/// build had, which match no schema this build can declare, and a staged
/// manager refuses it. The store is a documented identifier (`1.0.0`) but the
/// hashes are what decide, so the version alone cannot bridge it.
///
/// So the rename is delivered once, by value:
///
/// 1. **Read** the old store through the migration-only superset
///    (`GoodDiveMigrationSchema`: current models plus the frozen
///    `TeammateEntity`, no plan), where additive inference opens it.
///    Deciding that a store *is* pre-rename happens first, from its Core Data
///    metadata (`state(of:)`): opening it with the current schema alone does
///    not fail, it silently drops the teammate table.
/// 2. **Adopt** each `TeammateEntity` row into a `PersonEntity` with the same
///    ID, so every Dive's `teammateIDsData` link keeps resolving untouched.
/// 3. **Export** that store through `ArchiveExporter` while it is still open.
/// 4. **Replace** the store file (with its `-wal`/`-shm` siblings) with a
///    timestamped backup, create a clean store at the same URL and restore the
///    archive into it.
///
/// The backup stays beside the store for one launch as a safety net. Everything
/// here is one-time: a rebuilt store opens with the current schema alone, so a
/// second launch never reaches this code.
enum StoreRebaseline {
    /// Where a rebuilt store's predecessor is kept, between the store's stem
    /// and its extension: `GoodDive-pre-rebaseline-20261229-124900.store`.
    static let backupMarker = "pre-rebaseline"

    /// Name of the transient archive inside the store's directory. Deleted on
    /// success and on failure, so a rebuild leaves nothing behind.
    static let archiveFileName = "gooddive-rebaseline.zip"

    /// App version recorded in the transient archive's manifest. The archive is
    /// deleted before it is ever read by a person, so this only names the path
    /// that wrote it.
    static let archiveAppVersion = "gooddive-rebaseline"

    enum RebaselineError: LocalizedError {
        case unreadableStore(String)
        case rebuildFailed(String)

        var errorDescription: String? {
            switch self {
            case .unreadableStore(let reason):
                return "the logbook could not be read through the migration-only schema: \(reason)"
            case .rebuildFailed(let reason):
                return "the logbook could not be rebuilt: \(reason)"
            }
        }
    }

    /// The migration-only superset schema together with the frozen historical
    /// entity: the one schema that can still read a pre-rename store.
    static var migrationOnlySchema: Schema {
        GoodDiveMigrationSchema.schema()
    }

    // MARK: - Store state

    /// What the file at a store URL holds, decided from the store's own
    /// metadata before any container opens it.
    enum StoreState: Equatable {
        /// No store file yet: a fresh logbook.
        case absent
        /// Written before the Teammate → Person rename: it still holds a
        /// `TeammateEntity` the current schema no longer maps.
        case preRename
        /// A store this build can open with the current schema, or a file that
        /// is not a logbook at all.
        case other
    }

    /// Reads the entity set a store carries without opening, migrating or
    /// rewriting it.
    ///
    /// The decision cannot be made by trying to open the store: SwiftData opens
    /// a pre-rename store with the current schema without complaining, infers a
    /// fresh empty person table and *deletes* the `TeammateEntity` table (only a
    /// Persistent History truncation warning marks it). So the entity set is
    /// read from the Core Data metadata — `NSStoreModelVersionHashesKey` maps
    /// each stored entity name to its hash — and a store that still carries the
    /// old entity is rebuilt before anything opens it.
    static func state(of storeURL: URL) -> StoreState {
        guard FileManager.default.fileExists(atPath: storeURL.path) else { return .absent }
        guard
            let metadata = try? NSPersistentStoreCoordinator.metadataForPersistentStore(
                type: .sqlite,
                at: storeURL
            ),
            let hashes = metadata[NSStoreModelVersionHashesKey] as? [String: Any]
        else {
            return .other
        }
        return hashes.keys.contains(legacyEntityName) ? .preRename : .other
    }

    /// Entity name of the frozen historical people record. Its presence in a
    /// store's metadata is what marks the store as pre-rename.
    static let legacyEntityName = "TeammateEntity"

    // MARK: - Rebuild

    /// Rebuilds `storeURL` through the archive and returns a store opened with
    /// the current schema.
    ///
    /// The old store is handled through a scratch copy so the safety net stays
    /// honest: the original file is never opened, migrated or written, and the
    /// backup taken in step 4 is the previous build's store byte for byte.
    ///
    /// - Throws: when the old store cannot be read (a corrupt or foreign file
    ///   reaches this far), or when the rebuild itself fails. In both cases the
    ///   caller must report the logbook as unavailable; the original store is
    ///   left in place or put back, never replaced by a substitute.
    static func rebuild(storeURL: URL, now: Date = Date()) async throws -> SwiftDataGoodDiveStore {
        let scratchDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("gooddive-rebaseline-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(
            at: scratchDirectory,
            withIntermediateDirectories: true
        )
        defer { try? FileManager.default.removeItem(at: scratchDirectory) }

        let workingCopy = scratchDirectory.appendingPathComponent(storeURL.lastPathComponent)
        try copyStoreFiles(from: storeURL, to: workingCopy)
        let archiveData = try await exportThroughMigrationOnlyContainer(
            storeURL: workingCopy,
            now: now
        )

        let archiveURL = storeURL
            .deletingLastPathComponent()
            .appendingPathComponent(archiveFileName)
        try archiveData.write(to: archiveURL)

        let moved: MovedStore
        do {
            moved = try moveStoreAside(storeURL: storeURL, now: now)
        } catch {
            try? FileManager.default.removeItem(at: archiveURL)
            throw error
        }
        do {
            let store = try SwiftDataGoodDiveStore.local(url: storeURL)
            do {
                _ = try await ArchiveRestorer().restore(
                    archiveData,
                    into: store,
                    options: ArchiveRestoreOptions(mode: .merge, now: now)
                )
            } catch {
                throw RebaselineError.rebuildFailed(String(describing: error))
            }
            try? FileManager.default.removeItem(at: archiveURL)
            return store
        } catch {
            // A half-restored store must never survive at the store URL: the
            // next launch would open it and show an empty logbook. Put the
            // original back so the next launch retries the rebuild.
            try? removeStoreFiles(at: storeURL)
            try? putBack(moved)
            try? FileManager.default.removeItem(at: archiveURL)
            throw error
        }
    }

    /// Copies a store and its write-ahead log to a scratch location.
    ///
    /// The `-shm` index is left behind on purpose: SQLite rebuilds it from the
    /// WAL on open, and copying a memory-mapped index that no live connection
    /// agrees with is the one way to make the copy unopenable.
    private static func copyStoreFiles(from storeURL: URL, to destination: URL) throws {
        try FileManager.default.copyItem(at: storeURL, to: destination)
        let wal = URL(fileURLWithPath: storeURL.path + "-wal")
        if FileManager.default.fileExists(atPath: wal.path) {
            try FileManager.default.copyItem(
                at: wal,
                to: URL(fileURLWithPath: destination.path + "-wal")
            )
        }
    }

    /// Opens the old store with the migration-only superset, adopts its
    /// teammate rows as people and returns the archive of the result.
    ///
    /// The container is scoped to this function on purpose: it has to be
    /// released before the caller moves the store file aside.
    private static func exportThroughMigrationOnlyContainer(
        storeURL: URL,
        now: Date
    ) async throws -> Data {
        do {
            let container = try ModelContainer(
                for: migrationOnlySchema,
                configurations: [GoodDivePersistenceConfiguration.migrationOnly(url: storeURL)]
            )
            let context = ModelContext(container)
            try adoptTeammatesAsPeople(in: context)
            let store = SwiftDataGoodDiveStore(container: container)
            return try await ArchiveExporter().export(
                from: store,
                exportedAt: now,
                appVersion: archiveAppVersion
            )
        } catch {
            throw RebaselineError.unreadableStore(String(describing: error))
        }
    }

    /// Copies every `TeammateEntity` row into a `PersonEntity` and deletes the
    /// old row in the same save.
    ///
    /// IDs, `createdAt`, `name`, `notes` and `schemaVersion` carry over as the
    /// row's values: a Dive holds Person IDs in `teammateIDsData`, so preserving
    /// the ID keeps every teammate link pointing at the same person without
    /// rewriting the Dive table.
    static func adoptTeammatesAsPeople(in context: ModelContext) throws {
        let teammates = try context.fetch(FetchDescriptor<TeammateEntity>())
        guard !teammates.isEmpty else { return }
        for row in teammates {
            let person = PersonEntity()
            person.id = row.id
            person.createdAt = row.createdAt
            person.name = row.name
            person.notes = row.notes
            person.schemaVersion = row.schemaVersion
            context.insert(person)
            context.delete(row)
        }
        try context.save()
    }

    // MARK: - Store files

    /// One store file and where its backup lives.
    private struct MovedStore {
        var moves: [(original: URL, backup: URL)]
    }

    /// Moves the store and its SQLite journal siblings to timestamped backup
    /// names, keeping the file extension and sibling suffix so the backup stays
    /// openable: `GoodDive.store-wal` becomes
    /// `GoodDive-pre-rebaseline-20261229-124900.store-wal`.
    ///
    /// If one move fails, the ones already done are undone.
    private static func moveStoreAside(storeURL: URL, now: Date) throws -> MovedStore {
        let directory = storeURL.deletingLastPathComponent()
        let storeName = storeURL.lastPathComponent
        let stem = storeURL.deletingPathExtension().lastPathComponent
        let extensionPart = storeURL.pathExtension.isEmpty ? "" : ".\(storeURL.pathExtension)"
        let backupStem = "\(stem)-\(backupMarker)-\(backupStamp(now))"
        let names = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        var moved = MovedStore(moves: [])
        do {
            for name in names where name == storeName || name.hasPrefix(storeName + "-") {
                let original = directory.appendingPathComponent(name)
                let suffix = name.dropFirst(storeName.count)
                let backup = directory.appendingPathComponent(backupStem + extensionPart + suffix)
                try FileManager.default.moveItem(at: original, to: backup)
                moved.moves.append((original: original, backup: backup))
            }
        } catch {
            try? putBack(moved)
            throw error
        }
        return moved
    }

    /// Puts the original store files back after a failed rebuild.
    private static func putBack(_ moved: MovedStore) throws {
        for move in moved.moves {
            try? FileManager.default.removeItem(at: move.original)
            try FileManager.default.moveItem(at: move.backup, to: move.original)
        }
    }

    /// Deletes the store and any journal siblings, so a clean store can be
    /// created at the same URL.
    private static func removeStoreFiles(at storeURL: URL) throws {
        let directory = storeURL.deletingLastPathComponent()
        let names = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        for name in names where name == storeURL.lastPathComponent || name.hasPrefix(storeURL.lastPathComponent + "-") {
            try FileManager.default.removeItem(at: directory.appendingPathComponent(name))
        }
    }

    /// Sortable, filename-safe stamp: `20261229-124900`.
    private static func backupStamp(_ now: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return formatter.string(from: now)
    }
}
#endif
