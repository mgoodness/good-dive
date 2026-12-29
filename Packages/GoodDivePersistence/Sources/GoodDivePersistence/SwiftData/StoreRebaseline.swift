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
    /// manager refuses it. The store carries a `1.0.0` identifier, but the hashes
    /// are what decide, so the version alone cannot bridge it.
    ///
    /// So the rename is delivered once, by value:
    ///
    /// 1. **Read** the old store through the migration-only superset
    ///    (`GoodDiveMigrationSchema`: current models plus the frozen
    ///    `TeammateEntity`, no plan), where additive inference opens it. Deciding
    ///    that a store *is* pre-rename happens before that, from its Core Data
    ///    metadata (`state(of:)`): opening it with the current schema alone does
    ///    not fail, it silently drops the teammate table.
    /// 2. **Adopt** each `TeammateEntity` row into a `PersonEntity` with the same
    ///    ID, so every Dive's `teammateIDsData` link keeps resolving untouched.
    /// 3. **Export** that store through `ArchiveExporter` while it is still open.
    /// 4. **Replace** the store file (with its `-wal`/`-shm` siblings) with a
    ///    timestamped backup, create a clean store at the same URL and restore the
    ///    archive into it.
    ///
    /// Steps 1–3 run against a scratch copy of the store, so the previous build's
    /// file is never opened, migrated or written before it is safely backed up.
    /// The backup stays beside the store as a named safety net. Nothing deletes it:
    /// a person removes it by hand once the rebuilt logbook looks right, which is
    /// cheaper than a policy that guesses when their data is safe. Everything here
    /// is one-time: a rebuilt store opens with the current schema alone, so a second
    /// launch never reaches this code.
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

        /// Entity name of the frozen historical people record. Its presence in a
        /// store's metadata is what marks the store as pre-rename.
        static let legacyEntityName = String(describing: TeammateEntity.self)

        enum RebaselineError: LocalizedError {
            case unreadableStore(String)
            case rebuildFailed(String)

            var errorDescription: String? {
                switch self {
                case .unreadableStore(let reason):
                    return "it could not be read as a pre-rename logbook (\(reason))"
                case .rebuildFailed(let reason):
                    return "it could not be rebuilt through the archive (\(reason))"
                }
            }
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
            /// A store this build can open with the current schema, including a
            /// zero-byte file left by an initialisation that never completed.
            case current
            /// A store holding none of this app's entities: another Core Data
            /// app's file. Opening it could only write into someone else's data.
            case foreign
            /// The file exists but its metadata could not be read, so nothing is
            /// known about what it holds. Treated as unopenable rather than as a
            /// logbook: opening it is the one path that could infer an empty person
            /// table and drop the old teammate table silently.
            case unknown
        }

        /// Entity names this app knows, used to recognise a logbook that carries no
        /// retired teammate row.
        static var knownEntityNames: Set<String> {
            Set(GoodDiveSchemaV2.models.map { String(describing: $0) })
        }

        /// Classifies a store from its `NSStoreModelVersionHashesKey` entity names.
        /// Pure, so the decision is testable without a real store file.
        static func classify(entityNames: Set<String>) -> StoreState {
            if entityNames.contains(legacyEntityName) { return .preRename }
            // A container initialises an empty store before writing anything; no
            // entities means nothing to lose.
            if entityNames.isEmpty { return .current }
            return entityNames.isDisjoint(with: knownEntityNames) ? .foreign : .current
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
            let fileManager = FileManager.default
            guard fileManager.fileExists(atPath: storeURL.path) else { return .absent }
            // A zero-byte file is an initialisation that never completed; the
            // current schema creates the tables in it, as it always has.
            let size = (try? fileManager.attributesOfItem(atPath: storeURL.path))?[.size] as? Int ?? 0
            if size == 0 { return .current }
            guard
                let metadata = try? NSPersistentStoreCoordinator.metadataForPersistentStore(
                    type: .sqlite,
                    at: storeURL
                ),
                let hashes = metadata[NSStoreModelVersionHashesKey] as? [String: Any]
            else {
                return .unknown
            }
            return classify(entityNames: Set(hashes.keys))
        }

        // MARK: - Rebuild

        /// Rebuilds `storeURL` through the archive and returns a store opened with
        /// the current schema.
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

            let archiveURL =
                storeURL
                .deletingLastPathComponent()
                .appendingPathComponent(archiveFileName)
            try archiveData.write(to: archiveURL)
            defer { try? FileManager.default.removeItem(at: archiveURL) }

            let moved = try moveStoreAside(storeURL: storeURL, now: now)
            do {
                let store = try SwiftDataGoodDiveStore.local(url: storeURL)
                do {
                    _ = try await ArchiveRestorer().restore(
                        archiveData,
                        into: store,
                        options: ArchiveRestoreOptions(mode: .merge, now: now)
                    )
                } catch {
                    throw RebaselineError.rebuildFailed(error.localizedDescription)
                }
                return store
            } catch {
                // A half-restored store must never survive at the store URL: the
                // next launch would open it and show an empty logbook. Put the
                // original back so the next launch retries the rebuild.
                try? removeStoreFiles(at: storeURL)
                putBack(moved)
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

        /// Opens the scratch copy with the migration-only superset, adopts its
        /// teammate rows as people and returns the archive of the result.
        ///
        /// The container is scoped to this function on purpose: it has to be
        /// released before the caller moves on to the store file.
        private static func exportThroughMigrationOnlyContainer(
            storeURL: URL,
            now: Date
        ) async throws -> Data {
            let store: SwiftDataGoodDiveStore
            do {
                let container = try ModelContainer(
                    for: GoodDiveMigrationSchema.schema(),
                    configurations: [GoodDivePersistenceConfiguration.migrationOnly(url: storeURL)]
                )
                let context = ModelContext(container)
                try adoptTeammatesAsPeople(in: context)
                store = SwiftDataGoodDiveStore(container: container)
            } catch {
                throw RebaselineError.unreadableStore(error.localizedDescription)
            }
            do {
                return try await ArchiveExporter().export(
                    from: store,
                    exportedAt: now,
                    appVersion: archiveAppVersion
                )
            } catch {
                throw RebaselineError.rebuildFailed(error.localizedDescription)
            }
        }

        /// Copies every `TeammateEntity` row into a `PersonEntity` and deletes the
        /// old row in the same save.
        ///
        /// The ID carries over unchanged — a Dive holds Person IDs in
        /// `teammateIDsData`, so preserving it keeps every teammate link pointing at
        /// the same person without rewriting the Dive table. `createdAt`, `name` and
        /// `notes` carry over too; the row is mapped through the same
        /// `PersonEntity` mapping every other write uses.
        static func adoptTeammatesAsPeople(in context: ModelContext) throws {
            let teammates = try context.fetch(FetchDescriptor<TeammateEntity>())
            guard !teammates.isEmpty else { return }
            for row in teammates {
                let person = PersonEntity()
                person.apply(
                    Person(
                        id: row.id,
                        createdAt: row.createdAt,
                        name: row.name,
                        notes: row.notes
                    )
                )
                context.insert(person)
                context.delete(row)
            }
            try context.save()
        }

        // MARK: - Store files

        /// Store files moved aside, each paired with its backup location.
        private struct StoreFileMoves {
            var moves: [(original: URL, backup: URL)] = []
        }

        /// Moves the store and its SQLite journal siblings to timestamped backup
        /// names, keeping the file extension and sibling suffix so the backup stays
        /// openable: `GoodDive.store-wal` becomes
        /// `GoodDive-pre-rebaseline-20261229-124900.store-wal`.
        ///
        /// If one move fails, the ones already done are undone.
        private static func moveStoreAside(storeURL: URL, now: Date) throws -> StoreFileMoves {
            let directory = storeURL.deletingLastPathComponent()
            let storeName = storeURL.lastPathComponent
            let stem = storeURL.deletingPathExtension().lastPathComponent
            let extensionPart = storeURL.pathExtension.isEmpty ? "" : ".\(storeURL.pathExtension)"
            let backupStem = "\(stem)-\(backupMarker)-\(backupStamp(now))"
            var moved = StoreFileMoves()
            do {
                for name in try storeFileNames(named: storeName, in: directory) {
                    let original = directory.appendingPathComponent(name)
                    let suffix = name.dropFirst(storeName.count)
                    let backup = directory.appendingPathComponent(backupStem + extensionPart + suffix)
                    try FileManager.default.moveItem(at: original, to: backup)
                    moved.moves.append((original: original, backup: backup))
                }
            } catch {
                putBack(moved)
                throw error
            }
            return moved
        }

        /// Puts the original store files back after a failed rebuild, best effort:
        /// the caller is already throwing the rebuild's own error.
        private static func putBack(_ moved: StoreFileMoves) {
            for move in moved.moves {
                try? FileManager.default.removeItem(at: move.original)
                try? FileManager.default.moveItem(at: move.backup, to: move.original)
            }
        }

        /// Deletes the store and any journal siblings, so a clean store can be
        /// created at the same URL.
        private static func removeStoreFiles(at storeURL: URL) throws {
            let directory = storeURL.deletingLastPathComponent()
            for name in try storeFileNames(named: storeURL.lastPathComponent, in: directory) {
                try FileManager.default.removeItem(at: directory.appendingPathComponent(name))
            }
        }

        /// The store file plus SQLite's `-wal` / `-shm` siblings, which follow the
        /// store's name: `GoodDive.store`, `GoodDive.store-wal`, `GoodDive.store-shm`.
        private static func storeFileNames(named storeName: String, in directory: URL) throws -> [String] {
            let names = try FileManager.default.contentsOfDirectory(atPath: directory.path)
            return
                names
                .filter { $0 == storeName || $0.hasPrefix(storeName + "-") }
                .sorted()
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
