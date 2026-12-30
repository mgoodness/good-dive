#if canImport(SwiftData)
    import Foundation
    import Testing
    @testable import GoodDivePersistence

    /// What the factory decides about a store file before anything opens it.
    ///
    /// The decision is pure over the entity names a store's metadata carries, so
    /// it is testable without a real store file; deciding wrongly is what once
    /// let an empty logbook stand in for real data.
    @Suite("Store identity")
    struct StoreIdentityTests {
        @Test("a store carrying this app's entities is current")
        func knownEntitiesMeanCurrent() {
            #expect(StoreIdentity.classify(entityNames: ["DiveRecord", "PersonEntity"]) == .current)
        }

        @Test("a store carrying none of this app's entities is foreign, not current")
        func unknownEntitiesMeanForeign() {
            #expect(
                StoreIdentity.classify(entityNames: ["RemindersRecord", "NoteAttachment"]) == .foreign
            )
        }

        @Test("an initialised but empty store has nothing to lose")
        func emptyEntitySetMeansCurrent() {
            #expect(StoreIdentity.classify(entityNames: []) == .current)
        }

        @Test("no store file yet is absent")
        func missingFileIsAbsent() throws {
            let directory = FileManager.default.temporaryDirectory
                .appendingPathComponent("gooddive-absent-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: directory) }

            #expect(
                StoreIdentity.state(of: directory.appendingPathComponent("GoodDive.store")) == .absent
            )
        }

        @Test("a zero-byte store is an initialisation that never finished, not a foreign file")
        func zeroByteFileIsCurrent() throws {
            let directory = FileManager.default.temporaryDirectory
                .appendingPathComponent("gooddive-empty-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: directory) }
            let storeURL = directory.appendingPathComponent("GoodDive.store")
            try Data().write(to: storeURL)

            #expect(StoreIdentity.state(of: storeURL) == .current)
        }
    }
#endif
