import Foundation

/// Canonical identity used to group duplicate `Dive` rows during reconcile
/// (SPEC §3; ADR-0008).
public enum DiveCanonicalIdentity: Hashable, Sendable {
    /// Computer-backed dives are keyed by their canonical source-record
    /// identities so two offline imports of the same computer record converge
    /// even if a duplicate row carries a different UUID.
    case sourceRecords([UUID])
    /// Manual and split-derived dives carry their own deterministic/local UUID.
    case dive(UUID)
}

/// One canonical-identity group resolved by `DiveReconciler`.
public struct DiveReconcileGroup: Hashable, Sendable {
    public let canonicalIdentity: DiveCanonicalIdentity
    public let winner: Dive
    public let losers: [Dive]

    public init(canonicalIdentity: DiveCanonicalIdentity, winner: Dive, losers: [Dive]) {
        self.canonicalIdentity = canonicalIdentity
        self.winner = winner
        self.losers = losers
    }
}

/// Deterministic outcome of a reconcile pass over duplicate `Dive` rows.
public struct DiveReconcileResult: Hashable, Sendable {
    /// Every canonical-identity group in deterministic order.
    public let groups: [DiveReconcileGroup]
    /// Reconciled winner rows (winner scalars, unioned collections).
    public let dives: [Dive]
    /// Loser IDs that differ from their winner and are safe to delete by ID.
    /// Extra rows sharing a winner's UUID are reported in `groups` instead so
    /// a delete-by-ID never removes the winner.
    public let removedDiveIDs: [UUID]
    /// Alias records mapping divergent loser IDs to the winning dive.
    public let aliases: [IdentityAlias]
    /// Tombstones mapping divergent loser IDs to the winning dive.
    public let tombstones: [DiveTombstone]

    public init(
        groups: [DiveReconcileGroup],
        dives: [Dive],
        removedDiveIDs: [UUID],
        aliases: [IdentityAlias],
        tombstones: [DiveTombstone]
    ) {
        self.groups = groups
        self.dives = dives
        self.removedDiveIDs = removedDiveIDs
        self.aliases = aliases
        self.tombstones = tombstones
    }
}

/// A store that can run the app-level reconcile pass (launch and remote-change
/// notifications, SPEC §3; ADR-0008).
public protocol ReconcileRunning: Sendable {
    func runReconcile(now: Date) async throws
}

/// Pure reconcile decision for duplicate same-identity dive rows (SPEC §3,
/// §7.3; ADR-0008).
///
/// Rules:
/// - Group by canonical identity.
/// - Winner is the earliest `createdAt`, then lowest UUID, then a
///   deterministic content tie-break for rows that share both.
/// - Scalar metadata is last-writer-wins: the winner's scalars are kept.
/// - Collections (`labelIDs`, `teammateIDs`, `sourceRecordIDs`) are unioned
///   and sorted deterministically.
/// - Losers are removed; losers with a distinct UUID also get an alias and a
///   tombstone pointing at the winner, timestamped with the injected clock.
public enum DiveReconciler {
    /// Returns the grouping key for a dive.
    public static func canonicalIdentity(for dive: Dive) -> DiveCanonicalIdentity {
        if dive.identityKind == .computerSource, !dive.sourceRecordIDs.isEmpty {
            return .sourceRecords(sortedUnique(dive.sourceRecordIDs))
        }
        return .dive(dive.id)
    }

    /// Winner ordering: earliest `createdAt`, then lowest UUID, then
    /// deterministic content bytes.
    public static func winnerOrder(_ lhs: Dive, _ rhs: Dive) -> Bool {
        if lhs.createdAt != rhs.createdAt {
            return lhs.createdAt < rhs.createdAt
        }
        if lhs.id.uuidString != rhs.id.uuidString {
            return lhs.id.uuidString < rhs.id.uuidString
        }
        return contentKey(lhs) < contentKey(rhs)
    }

    /// Reconciles duplicate dives using the injected clock for any alias and
    /// tombstone `createdAt` values it emits.
    ///
    /// Rows are grouped when they share a canonical identity: the same dive
    /// UUID, or — for computer-backed dives only — any shared source-record
    /// identity. Split-derived and manual rows only group with their own UUID,
    /// so split halves referencing one source record stay distinct.
    public static func reconcile(dives: [Dive], now: Date) -> DiveReconcileResult {
        let components = groupedIndices(for: dives).map { indices in
            indices.map { dives[$0] }
        }

        var groups: [DiveReconcileGroup] = []
        var removedIDs = Set<UUID>()
        var aliasBySource: [UUID: IdentityAlias] = [:]
        var tombstoneByAbsorbed: [UUID: DiveTombstone] = [:]

        for members in components {
            let sorted = members.sorted(by: winnerOrder)
            guard var winner = sorted.first else { continue }
            let losers = Array(sorted.dropFirst())

            winner.labelIDs = sortedUnique(members.flatMap(\.labelIDs))
            winner.teammateIDs = sortedUnique(members.flatMap(\.teammateIDs))
            winner.sourceRecordIDs = sortedUnique(members.flatMap(\.sourceRecordIDs))

            for loser in losers where loser.id != winner.id {
                removedIDs.insert(loser.id)
                aliasBySource[loser.id] = IdentityAlias(
                    sourceIdentity: loser.id,
                    resolvedDiveIDs: [winner.id],
                    kind: .mergedIntoPrimary,
                    createdAt: now
                )
                tombstoneByAbsorbed[loser.id] = DiveTombstone(
                    absorbedDiveID: loser.id,
                    mergedIntoDiveID: winner.id,
                    createdAt: now
                )
            }

            groups.append(
                DiveReconcileGroup(
                    canonicalIdentity: canonicalIdentity(for: winner),
                    winner: winner,
                    losers: losers
                )
            )
        }

        groups.sort { lhs, rhs in
            let lhsKey = sortKey(lhs.canonicalIdentity)
            let rhsKey = sortKey(rhs.canonicalIdentity)
            if lhsKey != rhsKey { return lhsKey < rhsKey }
            return lhs.winner.id.uuidString < rhs.winner.id.uuidString
        }

        return DiveReconcileResult(
            groups: groups,
            dives: groups.map(\.winner),
            removedDiveIDs: removedIDs.sorted { $0.uuidString < $1.uuidString },
            aliases: aliasBySource.values.sorted { $0.sourceIdentity.uuidString < $1.sourceIdentity.uuidString },
            tombstones: tombstoneByAbsorbed.values.sorted {
                $0.absorbedDiveID.uuidString < $1.absorbedDiveID.uuidString
            }
        )
    }

    /// Groups dive indices into connected duplicate components: equal dive
    /// UUIDs always connect; computer-backed dives also connect when they share
    /// any source-record identity. Components and their indices are returned in
    /// deterministic order.
    public static func groupedIndices(for dives: [Dive]) -> [[Int]] {
        guard !dives.isEmpty else { return [] }
        var parent = Array(0..<dives.count)

        func find(_ index: Int) -> Int {
            var current = index
            while parent[current] != current {
                parent[current] = parent[parent[current]]
                current = parent[current]
            }
            return current
        }

        func union(_ lhs: Int, _ rhs: Int) {
            let leftRoot = find(lhs)
            let rightRoot = find(rhs)
            if leftRoot != rightRoot {
                parent[rightRoot] = leftRoot
            }
        }

        var firstByID: [UUID: Int] = [:]
        var firstBySource: [UUID: Int] = [:]
        for (index, dive) in dives.enumerated() {
            if let existing = firstByID[dive.id] {
                union(existing, index)
            } else {
                firstByID[dive.id] = index
            }
            guard dive.identityKind == .computerSource else { continue }
            for sourceID in dive.sourceRecordIDs {
                if let existing = firstBySource[sourceID] {
                    union(existing, index)
                } else {
                    firstBySource[sourceID] = index
                }
            }
        }

        var components: [Int: [Int]] = [:]
        for index in dives.indices {
            components[find(index), default: []].append(index)
        }
        return components.values.map { indices in
            indices.sorted { lhs, rhs in
                let lhsKey = dives[lhs].id.uuidString
                let rhsKey = dives[rhs].id.uuidString
                if lhsKey != rhsKey { return lhsKey < rhsKey }
                return lhs < rhs
            }
        }.sorted { lhs, rhs in
            let lhsKey = lhs.map { dives[$0].id.uuidString }.joined(separator: ",")
            let rhsKey = rhs.map { dives[$0].id.uuidString }.joined(separator: ",")
            if lhsKey != rhsKey { return lhsKey < rhsKey }
            return (lhs.first ?? 0) < (rhs.first ?? 0)
        }
    }

    private static func sortedUnique(_ ids: [UUID]) -> [UUID] {
        Array(Set(ids)).sorted { $0.uuidString < $1.uuidString }
    }

    private static func sortKey(_ identity: DiveCanonicalIdentity) -> String {
        switch identity {
        case .sourceRecords(let ids):
            return "s:" + ids.map(\.uuidString).joined(separator: ",")
        case .dive(let id):
            return "d:" + id.uuidString
        }
    }

    private static func contentKey(_ dive: Dive) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(dive) else { return "" }
        return String(decoding: data, as: UTF8.self)
    }
}
