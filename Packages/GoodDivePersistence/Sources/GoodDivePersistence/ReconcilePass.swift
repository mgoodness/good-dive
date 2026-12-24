import Foundation
import GoodDiveDomain

/// Outcome of an app-level reconcile pass.
public struct ReconcileSummary: Hashable, Sendable {
    public let groupCount: Int
    public let updatedDiveIDs: [UUID]
    public let removedDiveIDs: [UUID]
    public let aliasCount: Int
    public let tombstoneCount: Int

    public init(
        groupCount: Int,
        updatedDiveIDs: [UUID],
        removedDiveIDs: [UUID],
        aliasCount: Int,
        tombstoneCount: Int
    ) {
        self.groupCount = groupCount
        self.updatedDiveIDs = updatedDiveIDs
        self.removedDiveIDs = removedDiveIDs
        self.aliasCount = aliasCount
        self.tombstoneCount = tombstoneCount
    }
}

/// Protocol-level reconcile pass usable with any `GoodDiveStore`
/// implementation. The SwiftData store uses its row-aware equivalent so
/// duplicate rows sharing one UUID are removed individually.
public struct GoodDiveReconcilePass: Sendable {
    public init() {}

    @discardableResult
    public func run(on store: any GoodDiveStore, now: Date) async throws -> ReconcileSummary {
        let dives = try await store.dives()
        let result = DiveReconciler.reconcile(dives: dives, now: now)

        var updatedIDs: [UUID] = []
        for winner in result.dives {
            if let existing = try await store.dive(id: winner.id), existing == winner {
                continue
            }
            try await store.saveDive(winner)
            updatedIDs.append(winner.id)
        }

        for alias in result.aliases {
            try await store.saveAlias(alias)
        }
        for tombstone in result.tombstones {
            try await store.saveTombstone(tombstone)
        }
        for removedID in result.removedDiveIDs {
            try await store.deleteDive(id: removedID)
        }

        return ReconcileSummary(
            groupCount: result.groups.count,
            updatedDiveIDs: updatedIDs.sorted { $0.uuidString < $1.uuidString },
            removedDiveIDs: result.removedDiveIDs,
            aliasCount: result.aliases.count,
            tombstoneCount: result.tombstones.count
        )
    }
}
