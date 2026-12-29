import Foundation

/// Errors from Dive merge operations.
public enum DiveMergeError: Error, Equatable, Sendable {
    case requiresAtLeastTwoDives
    case duplicateDive(UUID)
    case diveNotFound(UUID)
}

/// The pure result of merging two or more dives.
public struct DiveMergePlan: Hashable, Sendable {
    public let mergedDive: Dive
    /// Merged sample stream, re-timed relative to `mergedDive.startDateTime`.
    public let samples: [DiveSample]
    public let aliases: [IdentityAlias]
    public let tombstones: [DiveTombstone]
    public let metadataPlan: MergeMetadataPlan
    /// Source dives ordered earliest first.
    public let orderedDives: [Dive]

    public init(
        mergedDive: Dive,
        samples: [DiveSample],
        aliases: [IdentityAlias],
        tombstones: [DiveTombstone],
        metadataPlan: MergeMetadataPlan,
        orderedDives: [Dive]
    ) {
        self.mergedDive = mergedDive
        self.samples = samples
        self.aliases = aliases
        self.tombstones = tombstones
        self.metadataPlan = metadataPlan
        self.orderedDives = orderedDives
    }
}

/// Pure Dive merge rules (SPEC §2.1; issue #17 §3; ADR-0005).
///
/// Dives are ordered by start time, later sample streams are re-timed by the
/// start-time difference, and a seam gap over 60 s after a sample shallower
/// than 5 m gets depth-0 samples 20 s inside each edge. The earliest dive is
/// primary and keeps its identity; absorbed dives become tombstones/aliases.
public enum DiveMerger {
    public static let seamGapThreshold = DeviceDuration(seconds: 60)
    public static let seamInsertionOffset = DeviceDuration(seconds: 20)
    public static let seamPreviousDepthThreshold = Depth(millimetres: 5_000)

    public static func merge(
        _ streams: [DiveSampleStream],
        now: Date
    ) throws -> DiveMergePlan {
        guard streams.count >= 2 else {
            throw DiveMergeError.requiresAtLeastTwoDives
        }
        let ids = streams.map(\.dive.id)
        guard Set(ids).count == ids.count else {
            let duplicate = ids.first { id in ids.filter { $0 == id }.count > 1 }!
            throw DiveMergeError.duplicateDive(duplicate)
        }

        let orderedDives = DiveMetadataInheritance.orderedForMerge(streams.map(\.dive))
        let streamsByID = Dictionary(uniqueKeysWithValues: streams.map { ($0.dive.id, $0) })
        let orderedStreams = orderedDives.map { streamsByID[$0.id]! }
        guard let primary = orderedDives.first else {
            throw DiveMergeError.requiresAtLeastTwoDives
        }
        guard let metadataPlan = DiveMetadataInheritance.planMerge(of: orderedDives) else {
            throw DiveMergeError.requiresAtLeastTwoDives
        }

        let mergedStart = primary.startDateTime
        var mergedSamples: [DiveSample] = []
        for stream in orderedStreams {
            let offsetMilliseconds = timeOffset(
                from: mergedStart,
                to: stream.dive.startDateTime
            )
            let shifted = stream.samples.map { sample in
                DiveSample(
                    timeMilliseconds: sample.timeMilliseconds + offsetMilliseconds,
                    depth: sample.depth,
                    temperature: sample.temperature,
                    gasSupplyPressures: sample.gasSupplyPressures
                )
            }
            guard !shifted.isEmpty else { continue }
            if let previousLast = mergedSamples.last, let nextFirst = shifted.first {
                let gap = nextFirst.timeMilliseconds - previousLast.timeMilliseconds
                if gap > Int64(seamGapThreshold.seconds) * 1_000,
                    previousLast.depth.millimetres < seamPreviousDepthThreshold.millimetres
                {
                    let offset = Int64(seamInsertionOffset.seconds) * 1_000
                    let firstInsertedTime = previousLast.timeMilliseconds + offset
                    let secondInsertedTime = nextFirst.timeMilliseconds - offset
                    if firstInsertedTime <= secondInsertedTime {
                        mergedSamples.append(
                            DiveSample(
                                timeMilliseconds: firstInsertedTime,
                                depth: Depth(millimetres: 0)
                            )
                        )
                        mergedSamples.append(
                            DiveSample(
                                timeMilliseconds: secondInsertedTime,
                                depth: Depth(millimetres: 0)
                            )
                        )
                    }
                }
            }
            mergedSamples.append(contentsOf: shifted)
        }
        mergedSamples.sort { $0.timeMilliseconds < $1.timeMilliseconds }

        var mergedDive = metadataPlan.mergedMetadata.applied(to: primary)
        mergedDive.sourceRecordIDs = Array(
            Set(orderedDives.flatMap(\.sourceRecordIDs))
        ).sorted { $0.uuidString < $1.uuidString }
        if let firstWaterType = orderedDives.compactMap(\.waterType).first {
            mergedDive.waterType = firstWaterType
        }

        let absorbed = Array(orderedDives.dropFirst())
        let tombstones = absorbed.map { dive in
            DiveTombstone(
                absorbedDiveID: dive.id,
                mergedIntoDiveID: primary.id,
                createdAt: now
            )
        }

        var aliasBySource: [UUID: IdentityAlias] = [:]
        for dive in absorbed {
            var identities = Set([dive.id])
            identities.formUnion(dive.sourceRecordIDs)
            identities.remove(primary.id)
            for identity in identities {
                aliasBySource[identity] = IdentityAlias(
                    sourceIdentity: identity,
                    resolvedDiveIDs: [primary.id],
                    kind: .mergedIntoPrimary,
                    createdAt: now
                )
            }
        }
        let aliases = aliasBySource.values.sorted {
            $0.sourceIdentity.uuidString < $1.sourceIdentity.uuidString
        }

        return DiveMergePlan(
            mergedDive: mergedDive,
            samples: mergedSamples,
            aliases: aliases,
            tombstones: tombstones,
            metadataPlan: metadataPlan,
            orderedDives: orderedDives
        )
    }

    private static func timeOffset(from mergedStart: LocalDateTime?, to diveStart: LocalDateTime?) -> Int64 {
        guard let mergedStart, let diveStart else { return 0 }
        return Int64((diveStart.timeIntervalSince(mergedStart) * 1_000).rounded())
    }
}
