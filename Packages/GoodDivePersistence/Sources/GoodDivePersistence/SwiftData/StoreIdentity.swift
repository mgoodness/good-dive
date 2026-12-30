#if canImport(SwiftData)
    import CoreData
    import Foundation

    /// What the file at a store URL holds, decided from the store's own metadata
    /// before any container opens it (ADR-0019).
    ///
    /// Opening the store cannot answer that question. SwiftData's inferred
    /// migration is additive: a file carrying entities this schema does not
    /// declare opens without an error, loses the tables it does not know and
    /// looks like an empty logbook. That silent substitution is the failure mode
    /// that shipped the empty-logbook bug, so the file is classified first and a
    /// file with none of this app's entities is never opened.
    ///
    /// The classification is by overlap, not by exact match: a store holding this
    /// app's entities *and* others reads as `.current` and is opened, dropping the
    /// extra tables. The retired `GoodDive-pre-rebaseline-*` backup has exactly
    /// that shape, so no such file may sit at the live store URL.
    enum StoreIdentity {
        /// What the file at a store URL holds.
        enum State: Equatable {
            /// No store file yet: a fresh logbook.
            case absent
            /// A store this build opens with the current schema, including a
            /// zero-byte file left by an initialisation that never completed.
            case current
            /// A store holding none of this app's entities: another Core Data
            /// app's file. Opening it could only write into someone else's data.
            case foreign
            /// The file exists but its metadata could not be read, so nothing is
            /// known about what it holds. Treated as unopenable rather than as a
            /// logbook.
            case unreadable
        }

        /// Entity names this app knows, from the current schema.
        static var knownEntityNames: Set<String> {
            Set(GoodDiveSchemaV2.models.map { String(describing: $0) })
        }

        /// Classifies a store from its `NSStoreModelVersionHashesKey` entity names.
        /// Pure, so the decision is testable without a real store file.
        static func classify(entityNames: Set<String>) -> State {
            // A container initialises an empty store before writing anything; no
            // entities means nothing to lose.
            if entityNames.isEmpty { return .current }
            return entityNames.isDisjoint(with: knownEntityNames) ? .foreign : .current
        }

        /// Reads the entity set a store carries without opening, migrating or
        /// rewriting it.
        static func state(of storeURL: URL) -> State {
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
                return .unreadable
            }
            return classify(entityNames: Set(hashes.keys))
        }
    }
#endif
