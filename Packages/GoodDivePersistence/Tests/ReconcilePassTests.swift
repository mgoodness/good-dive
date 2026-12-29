import Foundation
import Testing
import GoodDiveDomain
@testable import GoodDivePersistence

private let passEpoch = Date(timeIntervalSince1970: 1_800_000_000)
private let passNow = Date(timeIntervalSince1970: 1_800_000_300)

private func passUUID(_ value: Int) -> UUID {
    UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", value))!
}

@Suite("GoodDive reconcile pass (protocol store)")
struct ReconcilePassTests {
    @Test(
        "protocol reconcile pass unions duplicates, writes alias/tombstone at the injected clock and deletes the loser")
    func protocolPassReconcilesDuplicates() async throws {
        let store = InMemoryGoodDiveStore()
        let source = passUUID(1)
        let winnerID = passUUID(10)
        let loserID = passUUID(11)
        let labelA = passUUID(20)
        let labelB = passUUID(21)
        let mateA = passUUID(30)
        let mateB = passUUID(31)

        let winner = Dive(
            id: winnerID,
            identityKind: .computerSource,
            sourceRecordIDs: [source],
            createdAt: passEpoch,
            startDateTime: LocalDateTime(storedWallClock: passEpoch),
            teammateIDs: [mateA],
            labelIDs: [labelA]
        )
        let loser = Dive(
            id: loserID,
            identityKind: .computerSource,
            sourceRecordIDs: [source, passUUID(2)],
            createdAt: passEpoch.addingTimeInterval(10),
            startDateTime: LocalDateTime(storedWallClock: passEpoch),
            teammateIDs: [mateB],
            labelIDs: [labelB]
        )
        try await store.saveDive(winner)
        try await store.saveDive(loser)

        let pass = GoodDiveReconcilePass()
        let summary = try await pass.run(on: store, now: passNow)

        #expect(summary.groupCount == 1)
        #expect(summary.updatedDiveIDs == [winnerID])
        #expect(summary.removedDiveIDs == [loserID])
        #expect(summary.aliasCount == 1)
        #expect(summary.tombstoneCount == 1)

        let reconciled = try #require(try await store.dive(id: winnerID))
        #expect(Set(reconciled.labelIDs) == [labelA, labelB])
        #expect(Set(reconciled.teammateIDs) == [mateA, mateB])
        #expect(Set(reconciled.sourceRecordIDs) == [source, passUUID(2)])
        #expect(try await store.dive(id: loserID) == nil)
        #expect(try await store.alias(sourceIdentity: loserID)?.resolvedDiveIDs == [winnerID])
        #expect(try await store.tombstone(absorbedDiveID: loserID)?.mergedIntoDiveID == winnerID)
        #expect(try await store.tombstone(absorbedDiveID: loserID)?.createdAt == passNow)

        // Running again is idempotent.
        let second = try await pass.run(on: store, now: passNow)
        #expect(second.groupCount == 1)
        #expect(second.updatedDiveIDs.isEmpty)
        #expect(second.removedDiveIDs.isEmpty)
        #expect(second.aliasCount == 0)
        #expect(second.tombstoneCount == 0)
    }

    @Test("protocol reconcile pass leaves distinct dives untouched")
    func protocolPassLeavesDistinctDivesUntouched() async throws {
        let store = InMemoryGoodDiveStore()
        let manualA = Dive(id: passUUID(40), identityKind: .manual, createdAt: passEpoch)
        let manualB = Dive(id: passUUID(41), identityKind: .manual, createdAt: passEpoch)
        try await store.saveDive(manualA)
        try await store.saveDive(manualB)

        let summary = try await GoodDiveReconcilePass().run(on: store, now: passNow)

        #expect(summary.groupCount == 2)
        #expect(summary.updatedDiveIDs.isEmpty)
        #expect(summary.removedDiveIDs.isEmpty)
        #expect(summary.aliasCount == 0)
        #expect(summary.tombstoneCount == 0)
        #expect(try await store.dive(id: manualA.id) == manualA)
        #expect(try await store.dive(id: manualB.id) == manualB)
    }
}
