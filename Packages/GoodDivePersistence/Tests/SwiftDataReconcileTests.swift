#if canImport(SwiftData)
    import Foundation
    import SwiftData
    import Testing
    import GoodDiveDomain
    @testable import GoodDivePersistence

    private let swiftReconcileEpoch = Date(timeIntervalSince1970: 1_800_000_000)
    private let swiftReconcileNow = Date(timeIntervalSince1970: 1_800_000_400)

    private func swiftReconcileUUID(_ value: Int) -> UUID {
        UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", value))!
    }

    @Suite("SwiftData row-aware reconcile")
    struct SwiftDataReconcileTests {
        private func makeStore() throws -> (SwiftDataGoodDiveStore, ModelContainer) {
            let schema = Schema(versionedSchema: GoodDiveSchemaV2.self)
            let configuration = GoodDivePersistenceConfiguration.inMemory()
            let container = try ModelContainer(for: schema, configurations: [configuration])
            return (SwiftDataGoodDiveStore(container: container), container)
        }

        @Test("duplicate rows sharing one UUID are reduced to the earliest winner with unioned collections")
        func duplicateRowsSameUUIDReduceToOneRow() async throws {
            let (store, container) = try makeStore()
            let diveID = swiftReconcileUUID(1)
            let labelA = swiftReconcileUUID(2)
            let labelB = swiftReconcileUUID(3)
            let teammate = swiftReconcileUUID(4)

            let winner = Dive(
                id: diveID,
                identityKind: .manual,
                createdAt: swiftReconcileEpoch,
                name: "Winner",
                teammateIDs: [teammate],
                labelIDs: [labelA]
            )
            let loser = Dive(
                id: diveID,
                identityKind: .manual,
                createdAt: swiftReconcileEpoch.addingTimeInterval(20),
                name: "Loser",
                labelIDs: [labelB]
            )

            let context = ModelContext(container)
            let winnerRow = DiveRecord()
            winnerRow.apply(winner)
            let loserRow = DiveRecord()
            loserRow.apply(loser)
            context.insert(winnerRow)
            context.insert(loserRow)
            try context.save()

            #expect(try await store.dives().count == 2)

            let summary = try await store.reconcile(now: swiftReconcileNow)

            #expect(summary.groupCount == 1)
            #expect(summary.updatedDiveIDs == [diveID])
            #expect(summary.removedDiveIDs.isEmpty)
            #expect(summary.aliasCount == 0)
            #expect(summary.tombstoneCount == 0)

            let remaining = try await store.dives()
            #expect(remaining.count == 1)
            #expect(remaining[0].name == "Winner")
            #expect(Set(remaining[0].labelIDs) == [labelA, labelB])
            #expect(remaining[0].teammateIDs == [teammate])

            let second = try await store.reconcile(now: swiftReconcileNow)
            #expect(second.groupCount == 1)
            #expect(second.removedDiveIDs.isEmpty)
            #expect(second.aliasCount == 0)
            #expect(second.tombstoneCount == 0)
            #expect(try await store.dives().count == 1)
        }

        @Test("divergent duplicate IDs converge with an alias and tombstone stamped with the injected clock")
        func divergentIDsConvergeWithAliasAndTombstone() async throws {
            let (store, _) = try makeStore()
            let source = swiftReconcileUUID(10)
            let winnerID = swiftReconcileUUID(11)
            let loserID = swiftReconcileUUID(12)
            let labelA = swiftReconcileUUID(13)
            let labelB = swiftReconcileUUID(14)

            try await store.saveDive(
                Dive(
                    id: winnerID,
                    identityKind: .computerSource,
                    sourceRecordIDs: [source],
                    createdAt: swiftReconcileEpoch,
                    name: "First",
                    labelIDs: [labelA]
                )
            )
            try await store.saveDive(
                Dive(
                    id: loserID,
                    identityKind: .computerSource,
                    sourceRecordIDs: [source],
                    createdAt: swiftReconcileEpoch.addingTimeInterval(30),
                    name: "Second",
                    labelIDs: [labelB]
                )
            )
            // Keep an absorbed row hidden from reconcile.
            let absorbedID = swiftReconcileUUID(15)
            try await store.saveDive(Dive(id: absorbedID, identityKind: .manual, createdAt: swiftReconcileEpoch))
            try await store.saveTombstone(
                DiveTombstone(
                    absorbedDiveID: absorbedID,
                    mergedIntoDiveID: winnerID,
                    createdAt: swiftReconcileEpoch
                )
            )

            let summary = try await store.reconcile(now: swiftReconcileNow)

            #expect(summary.groupCount == 1)
            #expect(summary.updatedDiveIDs == [winnerID])
            #expect(summary.removedDiveIDs == [loserID])
            #expect(summary.aliasCount == 1)
            #expect(summary.tombstoneCount == 1)

            let reconciled = try #require(try await store.dive(id: winnerID))
            #expect(reconciled.name == "First")
            #expect(Set(reconciled.labelIDs) == [labelA, labelB])
            #expect(try await store.dive(id: loserID) == nil)
            #expect(try await store.dives().map(\.id) == [winnerID])
            #expect(
                try await store.dives(matching: DiveQuery(includeTombstoned: true)).map(\.id)
                    == [winnerID, absorbedID].sorted { $0.uuidString < $1.uuidString })

            let alias = try #require(try await store.alias(sourceIdentity: loserID))
            #expect(alias.resolvedDiveIDs == [winnerID])
            #expect(alias.createdAt == swiftReconcileNow)
            let tombstone = try #require(try await store.tombstone(absorbedDiveID: loserID))
            #expect(tombstone.mergedIntoDiveID == winnerID)
            #expect(tombstone.createdAt == swiftReconcileNow)
        }

        @Test("an empty or fully tombstoned store reconciles without changes")
        func emptyStoreReconcile() async throws {
            let (store, _) = try makeStore()
            let empty = try await store.reconcile(now: swiftReconcileNow)
            #expect(empty.groupCount == 0)
            #expect(empty.updatedDiveIDs.isEmpty)
            #expect(empty.removedDiveIDs.isEmpty)
        }
    }
#endif
