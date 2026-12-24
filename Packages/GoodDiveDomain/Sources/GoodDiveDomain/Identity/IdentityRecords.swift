import Foundation

/// Why an alias record exists (SPEC §2.1).
public enum AliasKind: String, Codable, Sendable, CaseIterable {
    /// Absorbed dive/source identity mapping to the merged primary dive.
    case mergedIntoPrimary
    /// Original source identity of a split dive mapping to both halves.
    case split
}

/// Maps an absorbed or split source identity to the derived dive(s) so
/// re-import and CloudKit reconciliation resolve instead of recreating
/// originals (SPEC §2.1; ADR-0005).
///
/// The record's `id` is derived deterministically from `sourceIdentity`, so
/// two devices creating the same alias converge by upsert.
public struct IdentityAlias: Identifiable, Hashable, Sendable, Codable {
    /// The canonical identity (deterministic source UUID) being aliased.
    public let sourceIdentity: UUID
    /// Derived dive IDs the source identity resolves to, in deterministic
    /// order (one for a merge, two halves for a split).
    public var resolvedDiveIDs: [UUID]
    public var kind: AliasKind
    public var createdAt: Date

    public var id: UUID {
        DeterministicUUID.alias(sourceDiveID: sourceIdentity)
    }

    public init(
        sourceIdentity: UUID,
        resolvedDiveIDs: [UUID],
        kind: AliasKind,
        createdAt: Date
    ) {
        self.sourceIdentity = sourceIdentity
        self.resolvedDiveIDs = resolvedDiveIDs
        self.kind = kind
        self.createdAt = createdAt
    }
}

/// Hides a dive absorbed by a merge as a tombstone pointing at the merged dive
/// (SPEC §2.1). The record's `id` is deterministic from `absorbedDiveID`.
public struct DiveTombstone: Identifiable, Hashable, Sendable, Codable {
    public let absorbedDiveID: UUID
    public let mergedIntoDiveID: UUID
    public let createdAt: Date

    public var id: UUID {
        DeterministicUUID.tombstone(absorbedDiveID: absorbedDiveID)
    }

    public init(absorbedDiveID: UUID, mergedIntoDiveID: UUID, createdAt: Date) {
        self.absorbedDiveID = absorbedDiveID
        self.mergedIntoDiveID = mergedIntoDiveID
        self.createdAt = createdAt
    }
}
