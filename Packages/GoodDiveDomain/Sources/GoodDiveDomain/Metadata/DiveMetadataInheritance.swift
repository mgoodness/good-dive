import Foundation

/// Snapshot of a dive's Good Dive-owned logbook metadata, used for merge/split
/// inheritance and for restoring source dives on Unmerge/Unsplit (SPEC §2.4).
public struct DiveMetadata: Hashable, Sendable, Codable {
    public var name: String?
    public var diveNumber: Int?
    public var diveSiteID: UUID?
    public var teammateIDs: [UUID]
    public var labelIDs: [UUID]
    public var notes: String?
    public var conditions: DiveConditions
    public var entry: Entry?
    public var weightCarried: WeightCarried?
    public var equipmentConfigurationID: UUID?
    public var weightCheckID: UUID?
    /// Optional so derivation records and archives written before leadership
    /// existed still decode (synthesised `Codable` needs `decodeIfPresent`).
    public var leadership: DiveLeadership?
    public var ownRole: OwnRole?
    /// Optional so derivation records and archives written before Trips
    /// existed still decode; also kept optional for the same Codable reason.
    public var tripID: UUID?
    /// The Dive's own Operator override. Optional so derivation records and
    /// archives written before Operator inheritance existed still decode.
    public var operatorOverrideID: UUID?

    public init(
        name: String? = nil,
        diveNumber: Int? = nil,
        diveSiteID: UUID? = nil,
        teammateIDs: [UUID] = [],
        labelIDs: [UUID] = [],
        notes: String? = nil,
        conditions: DiveConditions = DiveConditions(),
        entry: Entry? = nil,
        weightCarried: WeightCarried? = nil,
        equipmentConfigurationID: UUID? = nil,
        weightCheckID: UUID? = nil,
        leadership: DiveLeadership? = nil,
        ownRole: OwnRole? = nil,
        tripID: UUID? = nil,
        operatorOverrideID: UUID? = nil
    ) {
        self.name = name
        self.diveNumber = diveNumber
        self.diveSiteID = diveSiteID
        self.teammateIDs = teammateIDs
        self.labelIDs = labelIDs
        self.notes = notes
        self.conditions = conditions
        self.entry = entry
        self.weightCarried = weightCarried
        self.equipmentConfigurationID = equipmentConfigurationID
        self.weightCheckID = weightCheckID
        self.leadership = leadership
        self.ownRole = ownRole
        self.tripID = tripID
        self.operatorOverrideID = operatorOverrideID
    }

    /// Captures the metadata fields of `dive`.
    public init(dive: Dive) {
        self.init(
            name: dive.name,
            diveNumber: dive.diveNumber,
            diveSiteID: dive.diveSiteID,
            teammateIDs: dive.teammateIDs,
            labelIDs: dive.labelIDs,
            notes: dive.notes,
            conditions: dive.conditions,
            entry: dive.entry,
            weightCarried: dive.weightCarried,
            equipmentConfigurationID: dive.equipmentConfigurationID,
            weightCheckID: dive.weightCheckID,
            leadership: dive.leadership,
            ownRole: dive.ownRole,
            tripID: dive.tripID,
            operatorOverrideID: dive.operatorOverrideID
        )
    }

    /// Copies this metadata onto `dive`, leaving identity, source references,
    /// start time, units, water type and `logbookRevision` untouched.
    public func applied(to dive: Dive) -> Dive {
        var updated = dive
        updated.name = name
        updated.diveNumber = diveNumber
        updated.diveSiteID = diveSiteID
        updated.teammateIDs = teammateIDs
        updated.labelIDs = labelIDs
        updated.notes = notes
        updated.conditions = conditions
        updated.entry = entry
        updated.weightCarried = weightCarried
        updated.equipmentConfigurationID = equipmentConfigurationID
        updated.weightCheckID = weightCheckID
        updated.leadership = leadership
        updated.ownRole = ownRole
        updated.tripID = tripID
        updated.operatorOverrideID = operatorOverrideID
        return updated
    }
}

/// One source dive's own metadata captured in a merge plan.
public struct DiveMetadataSnapshot: Hashable, Sendable, Codable, Identifiable {
    public let diveID: UUID
    public let metadata: DiveMetadata

    public var id: UUID { diveID }

    public init(diveID: UUID, metadata: DiveMetadata) {
        self.diveID = diveID
        self.metadata = metadata
    }
}

/// Merge result plus the original source metadata needed to unmerge.
public struct MergeMetadataPlan: Hashable, Sendable, Codable {
    public let primaryDiveID: UUID
    /// Ordered earliest first, matching `DiveMetadataInheritance.orderedForMerge`.
    public let orderedSourceMetadata: [DiveMetadataSnapshot]
    public let mergedMetadata: DiveMetadata

    public init(
        primaryDiveID: UUID,
        orderedSourceMetadata: [DiveMetadataSnapshot],
        mergedMetadata: DiveMetadata
    ) {
        self.primaryDiveID = primaryDiveID
        self.orderedSourceMetadata = orderedSourceMetadata
        self.mergedMetadata = mergedMetadata
    }
}

/// Split inheritance plus the original dive's own metadata for Unsplit.
public struct SplitMetadataPlan: Hashable, Sendable, Codable {
    public let originalDiveID: UUID
    public let originalMetadata: DiveMetadata
    public let inheritedMetadata: DiveMetadata

    public init(originalDiveID: UUID, originalMetadata: DiveMetadata, inheritedMetadata: DiveMetadata) {
        self.originalDiveID = originalDiveID
        self.originalMetadata = originalMetadata
        self.inheritedMetadata = inheritedMetadata
    }
}

/// Pure metadata inheritance and restoration rules for merge/split (SPEC §2.1,
/// §2.4; issue #16, #17; ADR-0005).
public enum DiveMetadataInheritance {
    /// Orders dives for merge: earliest start time first (undated last), then
    /// earliest createdAt, then lowest UUID for deterministic ties.
    public static func orderedForMerge(_ dives: [Dive]) -> [Dive] {
        dives.sorted { lhs, rhs in
            switch (lhs.startDateTime, rhs.startDateTime) {
            case let (left?, right?):
                if left != right {
                    return left < right
                }
            case (nil, _?):
                return false
            case (_?, nil):
                return true
            case (nil, nil):
                break
            }
            if lhs.createdAt != rhs.createdAt {
                return lhs.createdAt < rhs.createdAt
            }
            return lhs.id.uuidString < rhs.id.uuidString
        }
    }

    /// Merged metadata: the earliest dive wins; absorbed dives only fill blank
    /// fields (including empty teammate/label collections). Unlike the
    /// reconcile pass, merge inheritance never unions collections
    /// (SPEC §2.1; ADR-0005).
    public static func mergedMetadata(from dives: [Dive]) -> DiveMetadata {
        let ordered = orderedForMerge(dives)
        guard !ordered.isEmpty else { return DiveMetadata() }

        let teammateIDs = firstNonEmpty(ordered.map(\.teammateIDs))
        let labelIDs = firstNonEmpty(ordered.map(\.labelIDs))

        return DiveMetadata(
            name: firstNonBlank(ordered.map(\.name)),
            diveNumber: firstNonNil(ordered.map(\.diveNumber)),
            diveSiteID: firstNonNil(ordered.map(\.diveSiteID)),
            teammateIDs: teammateIDs,
            labelIDs: labelIDs,
            notes: firstNonBlank(ordered.map(\.notes)),
            conditions: DiveConditions(
                weather: firstNonBlank(ordered.map(\.conditions.weather)),
                visibility: firstNonNil(ordered.map(\.conditions.visibility)),
                airTemperature: firstNonNil(ordered.map(\.conditions.airTemperature))
            ),
            entry: firstNonNil(ordered.map(\.entry)),
            weightCarried: firstNonNil(ordered.map(\.weightCarried)),
            equipmentConfigurationID: firstNonNil(ordered.map(\.equipmentConfigurationID)),
            weightCheckID: firstNonNil(ordered.map(\.weightCheckID)),
            leadership: firstNonNil(ordered.map(\.leadership)),
            ownRole: firstNonNil(ordered.map(\.ownRole)),
            tripID: firstNonNil(ordered.map(\.tripID)),
            operatorOverrideID: firstNonNil(ordered.map(\.operatorOverrideID))
        )
    }

    /// Captures a merge of two or more dives; returns nil for fewer than two.
    public static func planMerge(of dives: [Dive]) -> MergeMetadataPlan? {
        guard dives.count >= 2 else { return nil }
        let ordered = orderedForMerge(dives)
        let snapshots = ordered.map { dive in
            DiveMetadataSnapshot(diveID: dive.id, metadata: DiveMetadata(dive: dive))
        }
        return MergeMetadataPlan(
            primaryDiveID: ordered[0].id,
            orderedSourceMetadata: snapshots,
            mergedMetadata: mergedMetadata(from: ordered)
        )
    }

    /// Restores each source dive's own pre-merge metadata from `plan`, even if
    /// the merged row was edited since (the caller handles confirmation).
    public static func restoreUnmerged(_ dives: [Dive], plan: MergeMetadataPlan) -> [Dive] {
        let byID = Dictionary(uniqueKeysWithValues: plan.orderedSourceMetadata.map { ($0.diveID, $0.metadata) })
        return dives.map { dive in
            guard let metadata = byID[dive.id] else { return dive }
            return metadata.applied(to: dive)
        }
    }

    /// Both split halves inherit the original dive's metadata.
    public static func splitMetadata(from original: Dive) -> DiveMetadata {
        DiveMetadata(dive: original)
    }

    /// Captures the original dive's own metadata so Unsplit can restore it.
    public static func planSplit(of original: Dive) -> SplitMetadataPlan {
        SplitMetadataPlan(
            originalDiveID: original.id,
            originalMetadata: DiveMetadata(dive: original),
            inheritedMetadata: splitMetadata(from: original)
        )
    }

    /// Restores the retained dive's own pre-split metadata (discarding edits,
    /// as warned by the undo-confirmation rule).
    public static func restoreUnsplit(_ dive: Dive, plan: SplitMetadataPlan) -> Dive {
        plan.originalMetadata.applied(to: dive)
    }

    private static func firstNonBlank(_ values: [String?]) -> String? {
        for value in values {
            guard let value else { continue }
            if !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return value
            }
        }
        return nil
    }

    private static func firstNonNil<T>(_ values: [T?]) -> T? {
        for value in values {
            if let value {
                return value
            }
        }
        return nil
    }

    private static func firstNonEmpty<T>(_ values: [[T]]) -> [T] {
        for value in values where !value.isEmpty {
            return value
        }
        return []
    }
}

/// Undo-confirmation rule for Unmerge/Unsplit (SPEC §2.1). Undo is available
/// without confirmation while `logbookRevision` is unchanged since the derived
/// operation; otherwise the caller warns that edits will be discarded.
public enum MetadataUndo {
    public static func requiresConfirmation(operationRevision: Int, currentRevision: Int) -> Bool {
        operationRevision != currentRevision
    }
}
