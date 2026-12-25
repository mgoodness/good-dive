import Foundation

/// A dive together with its local sample stream (sample times relative to
/// `dive.startTime`). Used by surface-interval and merge calculations.
public struct DiveSampleStream: Hashable, Sendable, Codable {
    public let dive: Dive
    public let samples: [DiveSample]

    public init(dive: Dive, samples: [DiveSample]) {
        self.dive = dive
        self.samples = samples
    }
}

/// Computed surface interval between two dives (never stored; SPEC §2.1).
public struct DiveSurfaceInterval: Hashable, Sendable, Codable {
    public let previousDiveID: UUID
    public let currentDiveID: UUID
    /// End of the previous dive's in-water window (last in-water sample time).
    public let previousInWaterEnd: Date
    /// Start time of the current dive.
    public let currentStart: Date
    public let duration: DeviceDuration

    public init(
        previousDiveID: UUID,
        currentDiveID: UUID,
        previousInWaterEnd: Date,
        currentStart: Date,
        duration: DeviceDuration
    ) {
        self.previousDiveID = previousDiveID
        self.currentDiveID = currentDiveID
        self.previousInWaterEnd = previousInWaterEnd
        self.currentStart = currentStart
        self.duration = duration
    }
}

/// Computes surface intervals from the previous dive's in-water window end to
/// this dive's start, shown only for dives with a preceding same-day dive
/// (SPEC §2.1; issue #17 §6).
public enum SurfaceIntervalCalculator {
    /// Absolute end of a dive's in-water window: the timestamp of its last
    /// in-water sample. Trailing surface samples never extend it.
    public static func inWaterWindowEnd(
        for dive: Dive,
        samples: [DiveSample],
        threshold: Depth = InWaterWindow.defaultSurfaceThreshold
    ) -> Date? {
        guard let startTime = dive.startTime else { return nil }
        let window = InWaterWindowCalculator.window(for: samples, threshold: threshold)
        guard let lastSegment = window.segments.last,
              lastSegment.endSampleIndex >= lastSegment.startSampleIndex
        else {
            return nil
        }
        let index = min(samples.count - 1, lastSegment.endSampleIndex)
        guard index >= 0 else { return nil }
        let offset = TimeInterval(samples[index].timeMilliseconds) / 1_000
        return startTime.addingTimeInterval(offset)
    }

    /// Surface interval for `current` after `previous`, or nil when either
    /// lacks a start/window end, they are not on the same calendar day, or
    /// `current` does not start after `previous`.
    public static func surfaceInterval(
        previous: Dive,
        previousSamples: [DiveSample],
        current: Dive,
        calendar: Calendar = .current,
        threshold: Depth = InWaterWindow.defaultSurfaceThreshold
    ) -> DiveSurfaceInterval? {
        guard let previousEnd = inWaterWindowEnd(
            for: previous,
            samples: previousSamples,
            threshold: threshold
        ),
        let currentStart = current.startTime,
        currentStart >= previousEnd,
        calendar.isDate(previousEnd, inSameDayAs: currentStart)
        else {
            return nil
        }
        let seconds = Int(currentStart.timeIntervalSince(previousEnd))
        return DiveSurfaceInterval(
            previousDiveID: previous.id,
            currentDiveID: current.id,
            previousInWaterEnd: previousEnd,
            currentStart: currentStart,
            duration: DeviceDuration(seconds: max(0, seconds))
        )
    }

    /// Surface intervals for a chronologically ordered list of dives; the
    /// earliest dive in each day has none.
    public static func surfaceIntervals(
        for streams: [DiveSampleStream],
        calendar: Calendar = .current,
        threshold: Depth = InWaterWindow.defaultSurfaceThreshold
    ) -> [DiveSurfaceInterval] {
        let ordered = streams.sorted { lhs, rhs in
            switch (lhs.dive.startTime, rhs.dive.startTime) {
            case let (left?, right?):
                if left != right { return left < right }
            case (nil, _?):
                return false
            case (_?, nil):
                return true
            case (nil, nil):
                break
            }
            return lhs.dive.id.uuidString < rhs.dive.id.uuidString
        }
        var intervals: [DiveSurfaceInterval] = []
        for (index, stream) in ordered.enumerated() where index > 0 {
            let previous = ordered[index - 1]
            if let interval = surfaceInterval(
                previous: previous.dive,
                previousSamples: previous.samples,
                current: stream.dive,
                calendar: calendar,
                threshold: threshold
            ) {
                intervals.append(interval)
            }
        }
        return intervals
    }
}
