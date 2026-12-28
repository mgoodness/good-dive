import Foundation

/// What deleting a dive removes: the dive itself, or its whole derivation
/// group when it was merged or split (GLOSSARY "Dive deletion").
public struct DiveDeletionPlan: Hashable, Sendable {
    public enum Kind: Hashable, Sendable {
        case single
        case merged
        case split
    }

    public let requestedDiveID: UUID
    public let kind: Kind
    /// Every dive the deletion removes, including hidden absorbed originals,
    /// ordered by start (nil last) then id.
    public let dives: [Dive]
    /// Source record identities the deletion removes.
    public let sourceRecordIDs: [UUID]

    public init(requestedDiveID: UUID, kind: Kind, dives: [Dive], sourceRecordIDs: [UUID]) {
        self.requestedDiveID = requestedDiveID
        self.kind = kind
        self.dives = dives
        self.sourceRecordIDs = sourceRecordIDs
    }

    /// Confirmation copy: says the dive can be re-imported while the dive
    /// computer still holds it, and names the group for merged and split dives.
    public var confirmationMessage: String {
        let reimport = "You can import it again if it is still on your dive computer."
        switch kind {
        case .single:
            return "Delete this dive? \(reimport)"
        case .merged:
            return "This dive was merged from \(dives.count) dives. "
                + "Deleting it deletes the merged dive and its \(dives.count) original dives. "
                + reimport
        case .split:
            return "This dive was split into \(dives.count) dives. "
                + "Deleting it deletes all \(dives.count) dives of the split. "
                + reimport
        }
    }
}

/// Diver-facing Dive deletion (GLOSSARY "Dive deletion"; ADR-0017).
///
/// A hard delete: the dive's Source records, sample chunks, Overrides, Gas
/// supplies and derivation records go with it, and no tombstone is left, so a
/// later import recreates the dive while the computer still holds it. Deleting
/// a merged or split dive deletes its whole derivation group, including the
/// aliases and tombstones that would otherwise resolve the originals away.
/// Composed from `GoodDiveStore` deletes so every store satisfies one contract.
public actor DiveDeletionService {
    private let store: any GoodDiveStore

    public init(store: any GoodDiveStore) {
        self.store = store
    }

    /// Describes what deleting `id` removes, or nil when the dive is unknown.
    public func plan(for id: UUID) async throws -> DiveDeletionPlan? {
        let group = try await resolveGroup(containing: id)
        guard group.diveIDs.contains(id), try await store.dive(id: id) != nil else { return nil }
        var dives: [Dive] = []
        for diveID in group.diveIDs {
            if let dive = try await store.dive(id: diveID) { dives.append(dive) }
        }
        dives.sort(by: Self.startOrder)
        let kind: DiveDeletionPlan.Kind
        if group.derivations.contains(where: { $0.kind == .merge }) {
            kind = .merged
        } else if !group.derivations.isEmpty {
            kind = .split
        } else {
            kind = .single
        }
        return DiveDeletionPlan(
            requestedDiveID: id,
            kind: kind,
            dives: dives,
            sourceRecordIDs: group.sourceRecordIDs.sorted { $0.uuidString < $1.uuidString }
        )
    }

    /// Deletes the dive and its data. Idempotent for an unknown id.
    public func deleteDive(id: UUID) async throws {
        guard try await store.dive(id: id) != nil else { return }
        let group = try await resolveGroup(containing: id)

        for diveID in group.diveIDs {
            for supply in try await store.gasSupplies(diveID: diveID) {
                try await store.deleteOverridesTargeting(supply.id)
                try await store.deleteGasSupply(id: supply.id)
            }
            try await store.deleteOverridesTargeting(diveID)
        }
        for recordID in group.sourceRecordIDs {
            try await store.deleteOverridesTargeting(recordID)
            try await store.deleteSampleChunks(sourceRecordID: recordID)
            try await store.deleteSourceRecord(id: recordID)
        }
        for derivation in group.derivations {
            try await store.deleteDiveDerivation(id: derivation.id)
        }
        for alias in group.aliases {
            try await store.deleteAlias(sourceIdentity: alias.sourceIdentity)
        }
        for tombstone in group.tombstones {
            try await store.deleteTombstone(absorbedDiveID: tombstone.absorbedDiveID)
        }
        for diveID in group.diveIDs {
            try await store.deleteDive(id: diveID)
        }
    }

    // MARK: - Group resolution

    private struct Group {
        var diveIDs: Set<UUID>
        var sourceRecordIDs: Set<UUID>
        var derivations: [DiveDerivationRecord]
        var aliases: [IdentityAlias]
        var tombstones: [DiveTombstone]
    }

    /// Closes `id` over derivation records, tombstones and aliases: the group
    /// is every dive reachable through a merge, split, alias or tombstone.
    private func resolveGroup(containing id: UUID) async throws -> Group {
        let derivations = try await store.allDiveDerivations()
        let aliases = try await store.allAliases()
        let tombstones = try await store.allTombstones()

        var diveIDs: Set<UUID> = [id]
        var changed = true
        while changed {
            let before = diveIDs
            for derivation in derivations {
                let members = Self.diveIDs(of: derivation)
                if !members.isDisjoint(with: diveIDs) { diveIDs.formUnion(members) }
            }
            for tombstone in tombstones {
                let members: Set<UUID> = [tombstone.absorbedDiveID, tombstone.mergedIntoDiveID]
                if !members.isDisjoint(with: diveIDs) { diveIDs.formUnion(members) }
            }
            for alias in aliases where !Set(alias.resolvedDiveIDs).isDisjoint(with: diveIDs) {
                diveIDs.formUnion(alias.resolvedDiveIDs)
            }
            changed = diveIDs != before
        }

        var sourceRecordIDs: Set<UUID> = []
        for diveID in diveIDs {
            if let dive = try await store.dive(id: diveID) {
                sourceRecordIDs.formUnion(dive.sourceRecordIDs)
            }
        }
        let groupDerivations = derivations.filter { !Self.diveIDs(of: $0).isDisjoint(with: diveIDs) }
        for derivation in groupDerivations {
            for dive in Self.recordedDives(of: derivation) {
                sourceRecordIDs.formUnion(dive.sourceRecordIDs)
            }
        }
        let groupAliases = aliases.filter {
            !Set($0.resolvedDiveIDs).isDisjoint(with: diveIDs)
                || diveIDs.contains($0.sourceIdentity)
                || sourceRecordIDs.contains($0.sourceIdentity)
        }
        let groupTombstones = tombstones.filter {
            diveIDs.contains($0.absorbedDiveID) || diveIDs.contains($0.mergedIntoDiveID)
        }
        return Group(
            diveIDs: diveIDs,
            sourceRecordIDs: sourceRecordIDs,
            derivations: groupDerivations,
            aliases: groupAliases,
            tombstones: groupTombstones
        )
    }

    private static func diveIDs(of derivation: DiveDerivationRecord) -> Set<UUID> {
        var ids: Set<UUID> = []
        if let split = derivation.splitRecord {
            ids.formUnion([split.originalDiveID, split.secondHalfDiveID])
        }
        if let merge = derivation.mergeRecord {
            ids.insert(merge.mergedDiveID)
            ids.formUnion(merge.orderedSourceDives.map(\.id))
        }
        return ids
    }

    private static func recordedDives(of derivation: DiveDerivationRecord) -> [Dive] {
        if let split = derivation.splitRecord {
            return [split.originalDive, split.secondHalfDive]
        }
        return derivation.mergeRecord?.orderedSourceDives ?? []
    }

    private static func startOrder(_ lhs: Dive, _ rhs: Dive) -> Bool {
        switch (lhs.startDateTime, rhs.startDateTime) {
        case let (l?, r?) where l != r: return l < r
        case (nil, _?): return false
        case (_?, nil): return true
        default: return lhs.id.uuidString < rhs.id.uuidString
        }
    }
}

private extension GoodDiveStore {
    func deleteOverridesTargeting(_ targetID: UUID) async throws {
        for override in try await overrides(targetID: targetID) {
            try await deleteOverride(id: override.id)
        }
    }
}
