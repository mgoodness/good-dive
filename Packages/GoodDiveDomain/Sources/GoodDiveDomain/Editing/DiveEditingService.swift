import Foundation

/// Errors from store-backed dive editing operations.
public enum DiveEditingError: Error, Equatable, Sendable {
    case diveNotFound(UUID)
    case operationNotFound(UUID)
    case invalidSampleSeries
}

/// Recorded Split operation, kept so Unsplit can restore metadata and
/// detect edits made since the split.
public struct DiveSplitRecord: Hashable, Sendable, Codable {
    public let originalDiveID: UUID
    public let secondHalfDiveID: UUID
    public let splitPoint: DiveSplitPoint
    public let candidate: DiveSplitCandidate
    public let metadataPlan: SplitMetadataPlan
    public let originalDive: Dive
    public let secondHalfDive: Dive
    public let firstHalfRevision: Int
    public let secondHalfRevision: Int
    public let aliasSourceIdentities: [UUID]
    public let createdAt: Date

    public init(
        originalDiveID: UUID,
        secondHalfDiveID: UUID,
        splitPoint: DiveSplitPoint,
        candidate: DiveSplitCandidate,
        metadataPlan: SplitMetadataPlan,
        originalDive: Dive,
        secondHalfDive: Dive,
        firstHalfRevision: Int,
        secondHalfRevision: Int,
        aliasSourceIdentities: [UUID],
        createdAt: Date
    ) {
        self.originalDiveID = originalDiveID
        self.secondHalfDiveID = secondHalfDiveID
        self.splitPoint = splitPoint
        self.candidate = candidate
        self.metadataPlan = metadataPlan
        self.originalDive = originalDive
        self.secondHalfDive = secondHalfDive
        self.firstHalfRevision = firstHalfRevision
        self.secondHalfRevision = secondHalfRevision
        self.aliasSourceIdentities = aliasSourceIdentities
        self.createdAt = createdAt
    }
}

/// Recorded Merge operation, kept so Unmerge can restore the original dives,
/// aliases and tombstones.
public struct DiveMergeRecord: Hashable, Sendable, Codable {
    public let mergedDiveID: UUID
    public let orderedSourceDives: [Dive]
    public let metadataPlan: MergeMetadataPlan
    public let mergedRevision: Int
    public let aliasSourceIdentities: [UUID]
    public let removedSplitAliases: [IdentityAlias]
    public let createdAt: Date

    public init(
        mergedDiveID: UUID,
        orderedSourceDives: [Dive],
        metadataPlan: MergeMetadataPlan,
        mergedRevision: Int,
        aliasSourceIdentities: [UUID],
        removedSplitAliases: [IdentityAlias] = [],
        createdAt: Date
    ) {
        self.mergedDiveID = mergedDiveID
        self.orderedSourceDives = orderedSourceDives
        self.metadataPlan = metadataPlan
        self.mergedRevision = mergedRevision
        self.aliasSourceIdentities = aliasSourceIdentities
        self.removedSplitAliases = removedSplitAliases
        self.createdAt = createdAt
    }
}

/// Which derived operation can be undone for a dive (SPEC §2.1).
public enum DiveUndoKind: String, Hashable, Sendable, Codable {
    case split
    case merge
}

/// Durable record of one split or merge recipe (SPEC §2.1; ADR-0005).
public struct DiveDerivationRecord: Identifiable, Hashable, Sendable, Codable {
    public let id: UUID
    public let kind: DiveUndoKind
    public let splitRecord: DiveSplitRecord?
    public let mergeRecord: DiveMergeRecord?
    public let createdAt: Date

    public init(splitRecord: DiveSplitRecord) {
        self.id = splitRecord.secondHalfDiveID
        self.kind = .split
        self.splitRecord = splitRecord
        self.mergeRecord = nil
        self.createdAt = splitRecord.createdAt
    }

    public init(mergeRecord: DiveMergeRecord) {
        self.id = mergeRecord.mergedDiveID
        self.kind = .merge
        self.splitRecord = nil
        self.mergeRecord = mergeRecord
        self.createdAt = mergeRecord.createdAt
    }
}

/// Outcome of an Unmerge request.
public enum DiveUnmergeOutcome: Hashable, Sendable {
    case unmerged(restoredDives: [Dive])
    case requiresConfirmation(message: String)
}

/// Outcome of an Unsplit request.
public enum DiveUnsplitOutcome: Hashable, Sendable {
    case unsplit(Dive)
    case requiresConfirmation(message: String)
}

/// Store-backed Dive editing rules: in-water summaries, surface intervals,
/// manual split/merge, and reversible Unsplit/Unmerge (SPEC §2.1; ADR-0005).
///
/// The service holds the derived-operation ledger for Split/Merge recipes and
/// metadata restoration; source records and their sample chunks stay
/// untouched. Aliases and tombstones are written through `GoodDiveStore` so
/// re-import resolves derived dives.
public actor DiveEditingService {
    public typealias Clock = @Sendable () -> Date

    private let store: any GoodDiveStore
    private let now: Clock

    public init(
        store: any GoodDiveStore,
        now: @escaping Clock = { Date() }
    ) {
        self.store = store
        self.now = now
    }

    // MARK: - Queries

    /// Returns which undo operation (Unsplit or Unmerge) is recorded for
    /// `diveID`, or nil when no derived operation can be undone on it.
    public func pendingUndo(for diveID: UUID) async -> DiveUndoKind? {
        let derivations = try? await loadDerivations()
        if let merges = derivations?.merges,
            merges.contains(where: { $0.mergedDiveID == diveID })
        {
            return .merge
        }
        if let splits = derivations?.splits,
            splits.contains(where: { $0.originalDiveID == diveID || $0.secondHalfDiveID == diveID })
        {
            return .split
        }
        return nil
    }

    /// Current sample stream for a dive, including split slices and merged
    /// re-timed/seam-inserted samples. Times are relative to `dive.startDateTime`.
    public func samples(for diveID: UUID) async throws -> [DiveSample] {
        let dive = try await store.dive(id: diveID)
        let derivations = try await loadDerivations()
        return try await resolveSamples(
            for: diveID,
            dive: dive,
            visited: [],
            splits: derivations.splits,
            merges: derivations.merges
        )
    }

    /// Eligible split candidates detected in the dive's current sample stream.
    public func splitCandidates(for diveID: UUID) async throws -> [DiveSplitCandidate] {
        let stream = try await samples(for: diveID)
        return DiveSplitter.candidates(in: stream)
    }

    /// Canonical derived values for a dive over its in-water window.
    public func derivedSummary(
        for diveID: UUID,
        supplies: [GasSupply]? = nil,
        overrides: [Override]? = nil,
        threshold: Depth = InWaterWindow.defaultSurfaceThreshold
    ) async throws -> DerivedDiveSummary? {
        guard let dive = try await store.dive(id: diveID) else { return nil }
        let derivations = try await loadDerivations()
        let stream = try await resolveSamples(
            for: diveID,
            dive: dive,
            visited: [],
            splits: derivations.splits,
            merges: derivations.merges
        )
        let resolvedSupplies: [GasSupply]
        if let supplies {
            resolvedSupplies = supplies
        } else {
            resolvedSupplies = try await store.gasSupplies(diveID: diveID)
        }
        let resolvedOverrides: [Override]
        if let overrides {
            resolvedOverrides = overrides
        } else {
            resolvedOverrides = try await store.overrides(targetID: diveID)
        }
        let deviceDuration: DeviceDuration?
        if dive.sourceRecordIDs.count == 1,
            let record = try await store.sourceRecord(id: dive.sourceRecordIDs[0])
        {
            deviceDuration = record.deviceDuration
        } else {
            deviceDuration = nil
        }
        return InWaterWindowCalculator.summary(
            samples: stream,
            deviceDuration: deviceDuration,
            diveID: diveID,
            unitSystem: dive.unitSystem,
            supplies: resolvedSupplies,
            overrides: resolvedOverrides,
            threshold: threshold
        )
    }

    /// Surface intervals for visible dives, ordered chronologically.
    public func surfaceIntervals() async throws -> [DiveSurfaceInterval] {
        let dives = try await store.dives()
        let derivations = try await loadDerivations()
        var streams: [DiveSampleStream] = []
        streams.reserveCapacity(dives.count)
        for dive in dives {
            let stream = try await resolveSamples(
                for: dive.id,
                dive: dive,
                visited: [],
                splits: derivations.splits,
                merges: derivations.merges
            )
            streams.append(DiveSampleStream(dive: dive, samples: stream))
        }
        return SurfaceIntervalCalculator.surfaceIntervals(for: streams)
    }

    // MARK: - Split / Unsplit

    /// Splits a dive at an eligible detected surface interval and saves both
    /// halves plus the split alias. Returns the pure split plan.
    public func split(
        diveID: UUID,
        at candidate: DiveSplitCandidate
    ) async throws -> DiveSplitPlan {
        guard let dive = try await store.dive(id: diveID) else {
            throw DiveSplitError.diveNotFound(diveID)
        }
        let derivations = try await loadDerivations()
        let stream = try await resolveSamples(
            for: diveID,
            dive: dive,
            visited: [],
            splits: derivations.splits,
            merges: derivations.merges
        )
        let timestamp = now()
        let plan = try DiveSplitter.split(
            dive: dive,
            samples: stream,
            at: candidate,
            now: timestamp
        )
        try await store.saveDive(plan.firstHalfDive)
        try await store.saveDive(plan.secondHalfDive)

        let identities: [UUID]
        if dive.identityKind == .splitDerived {
            identities = [dive.id]
        } else {
            identities = Array(
                Set(dive.sourceRecordIDs + [dive.id])
            ).sorted { $0.uuidString < $1.uuidString }
        }
        for identity in identities {
            try await store.saveAlias(
                IdentityAlias(
                    sourceIdentity: identity,
                    resolvedDiveIDs: [plan.firstHalfDive.id, plan.secondHalfDive.id],
                    kind: .split,
                    createdAt: timestamp
                )
            )
        }

        let record = DiveSplitRecord(
            originalDiveID: plan.firstHalfDive.id,
            secondHalfDiveID: plan.secondHalfDive.id,
            splitPoint: candidate.splitPoint,
            candidate: candidate,
            metadataPlan: plan.metadataPlan,
            originalDive: plan.firstHalfDive,
            secondHalfDive: plan.secondHalfDive,
            firstHalfRevision: plan.firstHalfDive.logbookRevision,
            secondHalfRevision: plan.secondHalfDive.logbookRevision,
            aliasSourceIdentities: identities,
            createdAt: timestamp
        )
        try await store.saveDiveDerivation(DiveDerivationRecord(splitRecord: record))
        return plan
    }

    /// Reverses a Split. Requires confirmation when either half's logbook
    /// fields were edited after the split; source records stay intact.
    public func unsplit(
        diveID: UUID,
        confirmDiscardEdits: Bool = false
    ) async throws -> DiveUnsplitOutcome {
        let derivations = try await loadDerivations()
        guard
            let record = derivations.splits.last(where: {
                $0.originalDiveID == diveID || $0.secondHalfDiveID == diveID
            })
        else {
            throw DiveEditingError.operationNotFound(diveID)
        }
        guard let firstHalf = try await store.dive(id: record.originalDiveID),
            let secondHalf = try await store.dive(id: record.secondHalfDiveID)
        else {
            throw DiveEditingError.diveNotFound(diveID)
        }

        let edited =
            MetadataUndo.requiresConfirmation(
                operationRevision: record.firstHalfRevision,
                currentRevision: firstHalf.logbookRevision
            )
            || MetadataUndo.requiresConfirmation(
                operationRevision: record.secondHalfRevision,
                currentRevision: secondHalf.logbookRevision
            )
        if edited, !confirmDiscardEdits {
            return .requiresConfirmation(
                message: "Unsplit will discard edits made since the split. Confirm to continue."
            )
        }

        let restored = DiveMetadataInheritance.restoreUnsplit(
            firstHalf,
            plan: record.metadataPlan
        )
        try await store.saveDive(restored)
        try await store.deleteDive(id: record.secondHalfDiveID)
        for identity in record.aliasSourceIdentities {
            try await store.deleteAlias(sourceIdentity: identity)
        }
        try await store.deleteDiveDerivation(
            id: DiveDerivationRecord(splitRecord: record).id
        )
        return .unsplit(restored)
    }

    // MARK: - Merge / Unmerge

    /// Merges two or more dives, keeping the earliest dive primary and hiding
    /// absorbed dives behind tombstones/aliases. Returns the pure merge plan.
    public func merge(diveIDs: [UUID]) async throws -> DiveMergePlan {
        guard diveIDs.count >= 2 else {
            throw DiveMergeError.requiresAtLeastTwoDives
        }
        guard Set(diveIDs).count == diveIDs.count else {
            let duplicate = diveIDs.first { id in diveIDs.filter { $0 == id }.count > 1 }!
            throw DiveMergeError.duplicateDive(duplicate)
        }
        let derivations = try await loadDerivations()
        var streams: [DiveSampleStream] = []
        for diveID in diveIDs {
            guard let dive = try await store.dive(id: diveID) else {
                throw DiveMergeError.diveNotFound(diveID)
            }
            let stream = try await resolveSamples(
                for: diveID,
                dive: dive,
                visited: [],
                splits: derivations.splits,
                merges: derivations.merges
            )
            streams.append(DiveSampleStream(dive: dive, samples: stream))
        }
        let timestamp = now()
        let plan = try DiveMerger.merge(streams, now: timestamp)

        // A split alias on the primary identity would shadow the merged dive.
        var removedSplitAliases: [IdentityAlias] = []
        if let existing = try await store.alias(sourceIdentity: plan.mergedDive.id),
            existing.kind == .split
        {
            try await store.deleteAlias(sourceIdentity: plan.mergedDive.id)
            removedSplitAliases.append(existing)
        }

        try await store.saveDive(plan.mergedDive)
        for tombstone in plan.tombstones {
            try await store.saveTombstone(tombstone)
        }
        for alias in plan.aliases {
            try await store.saveAlias(alias)
        }

        let record = DiveMergeRecord(
            mergedDiveID: plan.mergedDive.id,
            orderedSourceDives: plan.orderedDives,
            metadataPlan: plan.metadataPlan,
            mergedRevision: plan.mergedDive.logbookRevision,
            aliasSourceIdentities: plan.aliases.map(\.sourceIdentity),
            removedSplitAliases: removedSplitAliases,
            createdAt: timestamp
        )
        try await store.saveDiveDerivation(DiveDerivationRecord(mergeRecord: record))
        return plan
    }

    /// Reverses a Merge. Requires confirmation when the merged dive's logbook
    /// fields were edited after the merge; source records stay intact.
    public func unmerge(
        mergedDiveID: UUID,
        confirmDiscardEdits: Bool = false
    ) async throws -> DiveUnmergeOutcome {
        let derivations = try await loadDerivations()
        guard
            let record = derivations.merges.last(where: {
                $0.mergedDiveID == mergedDiveID
            })
        else {
            throw DiveEditingError.operationNotFound(mergedDiveID)
        }
        guard let current = try await store.dive(id: mergedDiveID) else {
            throw DiveEditingError.diveNotFound(mergedDiveID)
        }
        let edited = MetadataUndo.requiresConfirmation(
            operationRevision: record.mergedRevision,
            currentRevision: current.logbookRevision
        )
        if edited, !confirmDiscardEdits {
            return .requiresConfirmation(
                message: "Unmerge will discard edits made since the merge. Confirm to continue."
            )
        }

        let restored = DiveMetadataInheritance.restoreUnmerged(
            record.orderedSourceDives,
            plan: record.metadataPlan
        )
        for dive in restored {
            try await store.saveDive(dive)
        }
        for identity in record.aliasSourceIdentities {
            try await store.deleteAlias(sourceIdentity: identity)
        }
        for tombstone in record.metadataPlan.orderedSourceMetadata.dropFirst() {
            try await store.deleteTombstone(absorbedDiveID: tombstone.diveID)
        }
        for alias in record.removedSplitAliases {
            try await store.saveAlias(alias)
        }
        try await store.deleteDiveDerivation(
            id: DiveDerivationRecord(mergeRecord: record).id
        )
        return .unmerged(restoredDives: restored)
    }

    // MARK: - Sample resolution

    private func loadDerivations() async throws -> (
        splits: [DiveSplitRecord], merges: [DiveMergeRecord]
    ) {
        let all = try await store.allDiveDerivations()
        let splits = all.compactMap(\.splitRecord).sorted { lhs, rhs in
            if lhs.createdAt != rhs.createdAt { return lhs.createdAt < rhs.createdAt }
            return lhs.secondHalfDiveID.uuidString < rhs.secondHalfDiveID.uuidString
        }
        let merges = all.compactMap(\.mergeRecord).sorted { lhs, rhs in
            if lhs.createdAt != rhs.createdAt { return lhs.createdAt < rhs.createdAt }
            return lhs.mergedDiveID.uuidString < rhs.mergedDiveID.uuidString
        }
        return (splits, merges)
    }

    private func resolveSamples(
        for diveID: UUID,
        dive: Dive?,
        visited: Set<UUID>,
        splits: [DiveSplitRecord],
        merges: [DiveMergeRecord],
        ignoringSplit: DiveSplitRecord? = nil,
        ignoringMerge: DiveMergeRecord? = nil
    ) async throws -> [DiveSample] {
        guard !visited.contains(diveID) else {
            throw DiveEditingError.invalidSampleSeries
        }
        var nextVisited = visited
        nextVisited.insert(diveID)

        if let mergeRecord = merges.last(where: {
            $0.mergedDiveID == diveID && $0 != ignoringMerge
        }) {
            var streams: [DiveSampleStream] = []
            for sourceDive in mergeRecord.orderedSourceDives {
                let sourceSamples = try await resolveSamples(
                    for: sourceDive.id,
                    dive: sourceDive,
                    visited: sourceDive.id == diveID ? visited : nextVisited,
                    splits: splits,
                    merges: merges,
                    ignoringMerge: mergeRecord
                )
                streams.append(DiveSampleStream(dive: sourceDive, samples: sourceSamples))
            }
            return try DiveMerger.merge(streams, now: mergeRecord.createdAt).samples
        }

        if let splitRecord = splits.last(where: {
            ($0.secondHalfDiveID == diveID || $0.originalDiveID == diveID)
                && $0 != ignoringSplit
        }) {
            if splitRecord.secondHalfDiveID == diveID {
                let parent = try await resolveSamples(
                    for: splitRecord.originalDiveID,
                    dive: try await store.dive(id: splitRecord.originalDiveID),
                    visited: nextVisited,
                    splits: splits,
                    merges: merges,
                    ignoringSplit: splitRecord,
                    ignoringMerge: ignoringMerge
                )
                let start = min(max(0, splitRecord.splitPoint.sampleIndex), parent.count)
                let slice = Array(parent[start...])
                guard let first = slice.first else { return [] }
                return slice.map { sample in
                    DiveSample(
                        timeMilliseconds: sample.timeMilliseconds - first.timeMilliseconds,
                        depth: sample.depth,
                        temperature: sample.temperature,
                        gasSupplyPressures: sample.gasSupplyPressures
                    )
                }
            }

            let base: [DiveSample]
            if let parentSplit = splits.last(where: { $0.secondHalfDiveID == diveID }) {
                let parent = try await resolveSamples(
                    for: parentSplit.originalDiveID,
                    dive: try await store.dive(id: parentSplit.originalDiveID),
                    visited: nextVisited,
                    splits: splits,
                    merges: merges,
                    ignoringSplit: parentSplit,
                    ignoringMerge: ignoringMerge
                )
                let start = min(max(0, parentSplit.splitPoint.sampleIndex), parent.count)
                let slice = Array(parent[start...])
                let shift = slice.first?.timeMilliseconds ?? 0
                base = slice.map { sample in
                    DiveSample(
                        timeMilliseconds: sample.timeMilliseconds - shift,
                        depth: sample.depth,
                        temperature: sample.temperature,
                        gasSupplyPressures: sample.gasSupplyPressures
                    )
                }
            } else {
                base = try await rawSourceSamples(for: diveID, dive: dive)
            }
            let end = min(max(0, splitRecord.candidate.surfaceRunStartIndex), base.count)
            return Array(base[0..<end])
        }

        return try await rawSourceSamples(for: diveID, dive: dive)
    }

    private func rawSourceSamples(for diveID: UUID, dive: Dive?) async throws -> [DiveSample] {
        let resolvedDive: Dive
        if let dive {
            resolvedDive = dive
        } else if let stored = try await store.dive(id: diveID) {
            resolvedDive = stored
        } else {
            throw DiveEditingError.diveNotFound(diveID)
        }
        guard !resolvedDive.sourceRecordIDs.isEmpty else { return [] }
        if resolvedDive.sourceRecordIDs.count == 1 {
            let chunks = try await store.sampleChunks(
                sourceRecordID: resolvedDive.sourceRecordIDs[0]
            )
            return try decodeChunks(chunks)
        }

        var streams: [DiveSampleStream] = []
        for recordID in resolvedDive.sourceRecordIDs {
            let chunks = try await store.sampleChunks(sourceRecordID: recordID)
            let samples = try decodeChunks(chunks)
            guard let record = try await store.sourceRecord(id: recordID) else { continue }
            let sourceDive = Dive(
                id: recordID,
                identityKind: .computerSource,
                sourceRecordIDs: [recordID],
                createdAt: record.createdAt,
                startDateTime: record.startDateTime,
                unitSystem: resolvedDive.unitSystem
            )
            streams.append(DiveSampleStream(dive: sourceDive, samples: samples))
        }
        guard streams.count >= 2 else { return streams.first?.samples ?? [] }
        let merged = try DiveMerger.merge(streams, now: resolvedDive.createdAt)
        return merged.samples.rebased(by: merged.mergedDive.startDateTime, to: resolvedDive.startDateTime)
    }

    private func decodeChunks(_ chunks: [SampleChunk]) throws -> [DiveSample] {
        do {
            return try SampleSeriesCodec.decode(chunks)
        } catch {
            throw DiveEditingError.invalidSampleSeries
        }
    }
}

private extension Array where Element == DiveSample {
    /// Shifts a sample stream from one dive start time to another.
    func rebased(by sourceStart: LocalDateTime?, to targetStart: LocalDateTime?) -> [DiveSample] {
        guard let sourceStart, let targetStart else { return self }
        let offset = Int64((sourceStart.timeIntervalSince(targetStart) * 1_000).rounded())
        guard offset != 0 else { return self }
        return map { sample in
            DiveSample(
                timeMilliseconds: sample.timeMilliseconds + offset,
                depth: sample.depth,
                temperature: sample.temperature,
                gasSupplyPressures: sample.gasSupplyPressures
            )
        }
    }
}
