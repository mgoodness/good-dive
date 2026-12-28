import Foundation

/// A timeline event carried in a dive's sample time base, used by split so
/// events can be assigned to the half they belong to.
public struct DiveTimelineEvent: Identifiable, Hashable, Sendable, Codable {
    public let id: UUID
    public let timeMilliseconds: Int64
    public let payload: String

    public init(id: UUID = UUID(), timeMilliseconds: Int64, payload: String) {
        self.id = id
        self.timeMilliseconds = timeMilliseconds
        self.payload = payload
    }
}

/// A detected surface interval eligible for a manual Dive split.
public struct DiveSplitCandidate: Hashable, Sendable, Codable {
    /// First sample of the second half (also the deterministic split point).
    public let splitPoint: DiveSplitPoint
    public let surfaceRunStartIndex: Int
    public let surfaceRunEndIndex: Int
    public let surfaceDuration: DeviceDuration
    public let firstHalfSampleCount: Int
    public let secondHalfSampleCount: Int

    public init(
        splitPoint: DiveSplitPoint,
        surfaceRunStartIndex: Int,
        surfaceRunEndIndex: Int,
        surfaceDuration: DeviceDuration,
        firstHalfSampleCount: Int,
        secondHalfSampleCount: Int
    ) {
        self.splitPoint = splitPoint
        self.surfaceRunStartIndex = surfaceRunStartIndex
        self.surfaceRunEndIndex = surfaceRunEndIndex
        self.surfaceDuration = surfaceDuration
        self.firstHalfSampleCount = firstHalfSampleCount
        self.secondHalfSampleCount = secondHalfSampleCount
    }
}

/// Errors from Dive split operations.
public enum DiveSplitError: Error, Equatable, Sendable {
    case noEligibleSurfaceInterval
    case ineligibleSplitPoint(DiveSplitPoint)
    case diveNotFound(UUID)
}

/// The pure result of splitting a Dive at an eligible surface interval.
public struct DiveSplitPlan: Hashable, Sendable {
    public let firstHalfDive: Dive
    public let secondHalfDive: Dive
    public let firstHalfSamples: [DiveSample]
    public let secondHalfSamples: [DiveSample]
    public let firstHalfEvents: [DiveTimelineEvent]
    public let secondHalfEvents: [DiveTimelineEvent]
    public let candidate: DiveSplitCandidate
    public let metadataPlan: SplitMetadataPlan

    public init(
        firstHalfDive: Dive,
        secondHalfDive: Dive,
        firstHalfSamples: [DiveSample],
        secondHalfSamples: [DiveSample],
        firstHalfEvents: [DiveTimelineEvent],
        secondHalfEvents: [DiveTimelineEvent],
        candidate: DiveSplitCandidate,
        metadataPlan: SplitMetadataPlan
    ) {
        self.firstHalfDive = firstHalfDive
        self.secondHalfDive = secondHalfDive
        self.firstHalfSamples = firstHalfSamples
        self.secondHalfSamples = secondHalfSamples
        self.firstHalfEvents = firstHalfEvents
        self.secondHalfEvents = secondHalfEvents
        self.candidate = candidate
        self.metadataPlan = metadataPlan
    }
}

/// Detects eligible surface intervals and performs the pure Dive split rules
/// (SPEC §2.1; issue #17 §2; ADR-0005).
///
/// A surface run is a contiguous run of samples at or above the surface
/// threshold (not in-water). It is eligible when its first-to-last sample span
/// is at least 60 s and at least 3 in-water samples precede and follow it.
/// The middle surface samples are discarded; the first half keeps the original
/// identity and the second half gets the deterministic split identity.
public enum DiveSplitter {
    public static let minimumSurfaceDuration = DeviceDuration(seconds: 60)
    public static let minimumSamplesPerSide = 3

    /// All eligible split candidates in sample order.
    public static func candidates(
        in samples: [DiveSample],
        threshold: Depth = InWaterWindow.defaultSurfaceThreshold
    ) -> [DiveSplitCandidate] {
        let inWater = samples.map { InWaterWindowCalculator.isInWater($0, threshold: threshold) }
        var result: [DiveSplitCandidate] = []
        var index = 0
        while index < samples.count {
            guard !inWater[index] else {
                index += 1
                continue
            }
            let runStart = index
            while index < samples.count, !inWater[index] {
                index += 1
            }
            let runEnd = index - 1
            guard runStart >= minimumSamplesPerSide,
                  samples.count - (runEnd + 1) >= minimumSamplesPerSide
            else {
                continue
            }
            // Count adjacent in-water samples immediately before and after.
            var before = 0
            var cursor = runStart - 1
            while cursor >= 0, inWater[cursor] {
                before += 1
                cursor -= 1
            }
            var after = 0
            cursor = runEnd + 1
            while cursor < samples.count, inWater[cursor] {
                after += 1
                cursor += 1
            }
            guard before >= minimumSamplesPerSide, after >= minimumSamplesPerSide else {
                continue
            }
            let spanMilliseconds =
                samples[runEnd].timeMilliseconds - samples[runStart].timeMilliseconds
            guard spanMilliseconds >= Int64(minimumSurfaceDuration.seconds) * 1_000 else {
                continue
            }
            let splitIndex = runEnd + 1
            result.append(
                DiveSplitCandidate(
                    splitPoint: DiveSplitPoint(sampleIndex: splitIndex),
                    surfaceRunStartIndex: runStart,
                    surfaceRunEndIndex: runEnd,
                    surfaceDuration: DeviceDuration(
                        seconds: Int(spanMilliseconds / 1_000)
                    ),
                    firstHalfSampleCount: runStart,
                    secondHalfSampleCount: samples.count - splitIndex
                )
            )
        }
        return result
    }

    /// Splits `dive` at `candidate`, which must be an eligible candidate
    /// detected in `samples` (no arbitrary timestamp split).
    public static func split(
        dive: Dive,
        samples: [DiveSample],
        events: [DiveTimelineEvent] = [],
        at candidate: DiveSplitCandidate,
        now: Date,
        threshold: Depth = InWaterWindow.defaultSurfaceThreshold
    ) throws -> DiveSplitPlan {
        let eligible = candidates(in: samples, threshold: threshold)
        guard eligible.contains(candidate) else {
            if eligible.isEmpty {
                throw DiveSplitError.noEligibleSurfaceInterval
            }
            throw DiveSplitError.ineligibleSplitPoint(candidate.splitPoint)
        }

        let firstSamples = Array(samples[0..<candidate.surfaceRunStartIndex])
        let rawSecondSamples = Array(samples[(candidate.surfaceRunEndIndex + 1)...])
        guard let firstSecondSample = rawSecondSamples.first, !firstSamples.isEmpty else {
            throw DiveSplitError.noEligibleSurfaceInterval
        }

        let secondStartShift = firstSecondSample.timeMilliseconds
        let secondSamples = rawSecondSamples.map { sample in
            DiveSample(
                timeMilliseconds: sample.timeMilliseconds - secondStartShift,
                depth: sample.depth,
                temperature: sample.temperature,
                gasSupplyPressures: sample.gasSupplyPressures
            )
        }

        let metadataPlan = DiveMetadataInheritance.planSplit(of: dive)
        let firstHalf = metadataPlan.inheritedMetadata.applied(to: dive)
        let secondHalfID = DeterministicUUID.splitDive(
            originalDiveID: dive.id,
            splitPoint: candidate.splitPoint
        )
        let secondStartTime = dive.startDateTime?.addingTimeInterval(
            TimeInterval(secondStartShift) / 1_000
        )
        let secondHalfBase = Dive(
            id: secondHalfID,
            identityKind: .splitDerived,
            sourceRecordIDs: dive.sourceRecordIDs,
            createdAt: now,
            startDateTime: secondStartTime,
            unitSystem: dive.unitSystem,
            waterType: dive.waterType,
            logbookRevision: dive.logbookRevision
        )
        let secondHalf = metadataPlan.inheritedMetadata.applied(to: secondHalfBase)

        let firstCutoff = firstSamples.last?.timeMilliseconds ?? Int64.min
        var firstEvents: [DiveTimelineEvent] = []
        var secondEvents: [DiveTimelineEvent] = []
        for event in events {
            if event.timeMilliseconds <= firstCutoff {
                firstEvents.append(event)
            } else if event.timeMilliseconds >= secondStartShift {
                secondEvents.append(
                    DiveTimelineEvent(
                        id: event.id,
                        timeMilliseconds: event.timeMilliseconds - secondStartShift,
                        payload: event.payload
                    )
                )
            }
            // Events inside the discarded middle surface run are dropped.
        }

        return DiveSplitPlan(
            firstHalfDive: firstHalf,
            secondHalfDive: secondHalf,
            firstHalfSamples: firstSamples,
            secondHalfSamples: secondSamples,
            firstHalfEvents: firstEvents,
            secondHalfEvents: secondEvents,
            candidate: candidate,
            metadataPlan: metadataPlan
        )
    }
}
