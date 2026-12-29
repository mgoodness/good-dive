import Foundation
import Testing
import GoodDiveDomain

private let reconcileEpoch = Date(timeIntervalSince1970: 1_800_000_000)
private let reconcileNow = Date(timeIntervalSince1970: 1_800_000_500)

private func reconcileUUID(_ value: Int) -> UUID {
    UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", value))!
}

private func makeDive(
    id: UUID,
    kind: DiveIdentityKind = .computerSource,
    sources: [UUID] = [],
    createdAt: Date = reconcileEpoch,
    name: String? = nil,
    labels: [UUID] = [],
    teammates: [UUID] = [],
    notes: String? = nil
) -> Dive {
    Dive(
        id: id,
        identityKind: kind,
        sourceRecordIDs: sources,
        createdAt: createdAt,
        name: name,
        teammateIDs: teammates,
        labelIDs: labels,
        notes: notes
    )
}

@Suite("Dive reconcile")
struct DiveReconcilerTests {
    @Test("leadership and Own role follow the winning row and are never unioned")
    func leadershipFollowsWinner() {
        let sharedSource = reconcileUUID(200)
        let earlyID = reconcileUUID(201)
        let lateID = reconcileUUID(202)
        let winnerLeadership = DiveLeadership(role: .diveLeader, personID: reconcileUUID(210))
        let loserLeadership = DiveLeadership(role: .instructor, personID: reconcileUUID(211))

        var early = makeDive(id: earlyID, sources: [sharedSource], createdAt: reconcileEpoch)
        early.leadership = winnerLeadership
        early.ownRole = .diveLeader
        var late = makeDive(
            id: lateID,
            sources: [sharedSource],
            createdAt: reconcileEpoch.addingTimeInterval(10)
        )
        late.leadership = loserLeadership
        late.ownRole = .student

        let result = DiveReconciler.reconcile(dives: [late, early], now: reconcileNow)
        let winner = result.dives[0]
        #expect(winner.id == earlyID)
        #expect(winner.leadership == winnerLeadership)
        #expect(winner.ownRole == .diveLeader)
    }

    @Test("the Trip link follows the winning row and is never unioned")
    func tripFollowsWinner() {
        let sharedSource = reconcileUUID(203)
        let earlyID = reconcileUUID(204)
        let lateID = reconcileUUID(205)
        let winnerTrip = reconcileUUID(212)
        let loserTrip = reconcileUUID(213)
        var early = makeDive(id: earlyID, sources: [sharedSource], createdAt: reconcileEpoch)
        early.tripID = winnerTrip
        var late = makeDive(
            id: lateID,
            sources: [sharedSource],
            createdAt: reconcileEpoch.addingTimeInterval(10)
        )
        late.tripID = loserTrip

        let result = DiveReconciler.reconcile(dives: [late, early], now: reconcileNow)
        let winner = result.dives[0]
        #expect(winner.id == earlyID)
        #expect(winner.tripID == winnerTrip)
    }

    @Test("the Operator override follows the winning row and is never unioned")
    func operatorOverrideFollowsWinner() {
        let sharedSource = reconcileUUID(206)
        let earlyID = reconcileUUID(207)
        let lateID = reconcileUUID(208)
        let winnerOperator = reconcileUUID(214)
        let loserOperator = reconcileUUID(215)
        var early = makeDive(id: earlyID, sources: [sharedSource], createdAt: reconcileEpoch)
        early.operatorOverrideID = winnerOperator
        var late = makeDive(
            id: lateID,
            sources: [sharedSource],
            createdAt: reconcileEpoch.addingTimeInterval(10)
        )
        late.operatorOverrideID = loserOperator

        let result = DiveReconciler.reconcile(dives: [late, early], now: reconcileNow)
        let winner = result.dives[0]
        #expect(winner.id == earlyID)
        #expect(winner.operatorOverrideID == winnerOperator)

        // A winner without an override does not adopt the loser's: the inherited
        // Trip value stays in charge.
        var blankEarly = makeDive(id: earlyID, sources: [sharedSource], createdAt: reconcileEpoch)
        blankEarly.operatorOverrideID = nil
        let blankResult = DiveReconciler.reconcile(dives: [late, blankEarly], now: reconcileNow)
        #expect(blankResult.dives[0].operatorOverrideID == nil)
    }

    @Test("earliest createdAt wins and keeps its scalar metadata")
    func earliestCreatedAtWinsScalarLWW() {
        let sharedSource = reconcileUUID(100)
        let earlyID = reconcileUUID(20)
        let lateID = reconcileUUID(10)
        let early = makeDive(
            id: earlyID,
            sources: [sharedSource],
            createdAt: reconcileEpoch,
            name: "Winner",
            labels: [reconcileUUID(1)],
            notes: "winner notes"
        )
        let late = makeDive(
            id: lateID,
            sources: [sharedSource],
            createdAt: reconcileEpoch.addingTimeInterval(10),
            name: "Loser",
            labels: [reconcileUUID(2)],
            notes: "loser notes"
        )

        let result = DiveReconciler.reconcile(dives: [late, early], now: reconcileNow)

        #expect(result.dives.count == 1)
        let winner = result.dives[0]
        #expect(winner.id == earlyID)
        #expect(winner.name == "Winner")
        #expect(winner.notes == "winner notes")
        #expect(winner.createdAt == reconcileEpoch)
        #expect(result.removedDiveIDs == [lateID])
        #expect(result.groups.count == 1)
        #expect(result.groups[0].losers.map(\.id) == [lateID])
    }

    @Test("equal createdAt breaks ties by lowest UUID")
    func equalCreatedAtBreaksByLowestUUID() {
        let sharedSource = reconcileUUID(101)
        let lowID = reconcileUUID(1)
        let highID = reconcileUUID(2)
        let low = makeDive(id: lowID, sources: [sharedSource], createdAt: reconcileEpoch, name: "Low")
        let high = makeDive(id: highID, sources: [sharedSource], createdAt: reconcileEpoch, name: "High")

        let result = DiveReconciler.reconcile(dives: [high, low], now: reconcileNow)

        #expect(result.dives.map(\.id) == [lowID])
        #expect(result.dives[0].name == "Low")
        #expect(result.removedDiveIDs == [highID])
    }

    @Test("collections are unioned across duplicates and sorted deterministically")
    func collectionsAreUnioned() {
        let sharedSource = reconcileUUID(102)
        let extraSource = reconcileUUID(103)
        let labelA = reconcileUUID(11)
        let labelB = reconcileUUID(12)
        let labelC = reconcileUUID(13)
        let mateA = reconcileUUID(21)
        let mateB = reconcileUUID(22)
        let winnerID = reconcileUUID(30)

        let winner = makeDive(
            id: winnerID,
            sources: [sharedSource, extraSource],
            createdAt: reconcileEpoch,
            labels: [labelB, labelA],
            teammates: [mateA]
        )
        let loser = makeDive(
            id: winnerID,
            sources: [sharedSource],
            createdAt: reconcileEpoch.addingTimeInterval(1),
            labels: [labelC, labelA],
            teammates: [mateB, mateA]
        )

        let result = DiveReconciler.reconcile(dives: [winner, loser], now: reconcileNow)

        let reconciled = try! #require(result.dives.first)
        #expect(reconciled.labelIDs == [labelA, labelB, labelC].sorted { $0.uuidString < $1.uuidString })
        #expect(reconciled.teammateIDs == [mateA, mateB].sorted { $0.uuidString < $1.uuidString })
        #expect(reconciled.sourceRecordIDs == [sharedSource, extraSource].sorted { $0.uuidString < $1.uuidString })
        #expect(reconciled.id == winnerID)
    }

    @Test("divergent duplicate identities become aliases and tombstones at the injected clock time")
    func divergentLoserBecomesAliasAndTombstone() {
        let sharedSource = reconcileUUID(104)
        let winnerID = reconcileUUID(40)
        let loserID = reconcileUUID(41)
        let winner = makeDive(id: winnerID, sources: [sharedSource], createdAt: reconcileEpoch)
        let loser = makeDive(id: loserID, sources: [sharedSource], createdAt: reconcileEpoch.addingTimeInterval(-5))

        let result = DiveReconciler.reconcile(dives: [winner, loser], now: reconcileNow)

        // The loser had the earlier creation time, so it wins; the winner becomes the alias.
        #expect(result.dives.map(\.id) == [loserID])
        #expect(result.removedDiveIDs == [winnerID])
        #expect(
            result.aliases == [
                IdentityAlias(
                    sourceIdentity: winnerID,
                    resolvedDiveIDs: [loserID],
                    kind: .mergedIntoPrimary,
                    createdAt: reconcileNow
                )
            ])
        #expect(
            result.tombstones == [
                DiveTombstone(
                    absorbedDiveID: winnerID,
                    mergedIntoDiveID: loserID,
                    createdAt: reconcileNow
                )
            ])
    }

    @Test("manual and split-derived dives reconcile by their own UUID, not shared source references")
    func manualAndSplitDivesKeepDistinctIdentities() {
        let sharedSource = reconcileUUID(105)
        let manualA = makeDive(id: reconcileUUID(50), kind: .manual, createdAt: reconcileEpoch)
        let manualB = makeDive(id: reconcileUUID(51), kind: .manual, createdAt: reconcileEpoch)
        let splitA = makeDive(
            id: reconcileUUID(52),
            kind: .splitDerived,
            sources: [sharedSource],
            createdAt: reconcileEpoch
        )
        let splitB = makeDive(
            id: reconcileUUID(53),
            kind: .splitDerived,
            sources: [sharedSource],
            createdAt: reconcileEpoch
        )

        let result = DiveReconciler.reconcile(dives: [manualA, manualB, splitA, splitB], now: reconcileNow)

        #expect(Set(result.dives.map(\.id)) == [manualA.id, manualB.id, splitA.id, splitB.id])
        #expect(result.removedDiveIDs.isEmpty)
        #expect(result.aliases.isEmpty)
        #expect(result.tombstones.isEmpty)
    }

    @Test("duplicate rows sharing one UUID delete only the extra row and never tombstone the winner")
    func duplicateRowsWithSameUUIDDoNotSelfTombstone() {
        let sharedSource = reconcileUUID(106)
        let duplicateID = reconcileUUID(60)
        let first = makeDive(id: duplicateID, sources: [sharedSource], createdAt: reconcileEpoch, name: "First")
        let second = makeDive(id: duplicateID, sources: [sharedSource], createdAt: reconcileEpoch, name: "Second")

        let result = DiveReconciler.reconcile(dives: [first, second], now: reconcileNow)

        #expect(result.dives.count == 1)
        #expect(result.groups.count == 1)
        #expect(result.groups[0].losers.count == 1)
        #expect(result.removedDiveIDs.isEmpty)
        #expect(result.aliases.isEmpty)
        #expect(result.tombstones.isEmpty)
    }

    @Test("reconcile is idempotent")
    func reconcileIsIdempotent() {
        let sharedSource = reconcileUUID(107)
        let winner = makeDive(
            id: reconcileUUID(70),
            sources: [sharedSource],
            createdAt: reconcileEpoch,
            labels: [reconcileUUID(71)]
        )
        let loser = makeDive(
            id: reconcileUUID(72),
            sources: [sharedSource],
            createdAt: reconcileEpoch.addingTimeInterval(1),
            labels: [reconcileUUID(73)]
        )

        let first = DiveReconciler.reconcile(dives: [winner, loser], now: reconcileNow)
        let second = DiveReconciler.reconcile(dives: first.dives, now: reconcileNow)

        #expect(second.dives == first.dives)
        #expect(second.groups.count == 1)
        #expect(second.groups[0].losers.isEmpty)
        #expect(second.removedDiveIDs.isEmpty)
        #expect(second.aliases.isEmpty)
        #expect(second.tombstones.isEmpty)
    }
}
