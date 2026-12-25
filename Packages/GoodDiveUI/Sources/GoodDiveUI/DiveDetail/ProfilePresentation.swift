import Foundation
import GoodDiveDomain

/// One depth sample plotted on the dive profile.
struct ProfileDepthPoint: Hashable, Sendable {
    let timeMilliseconds: Int64
    let depth: Depth
}

/// One valid gas-supply pressure reading plotted on the pressure profile.
struct ProfilePressurePoint: Hashable, Sendable {
    let timeMilliseconds: Int64
    let pressure: Pressure
    let battery: TransmitterBatteryLevel
}

/// A break in a gas supply's pressure series with its preserved reason. The chart
/// never connects or interpolates across a gap (ADR-0003).
struct PressureGapSpan: Identifiable, Hashable, Sendable {
    let startSampleIndex: Int
    let endSampleIndex: Int
    let startMilliseconds: Int64?
    let endMilliseconds: Int64?
    let reason: PressureGapReason

    var id: String {
        "\(startSampleIndex)-\(endSampleIndex)-\(reason.rawValue)"
    }

    var reasonText: String {
        DiveDisplayFormat.pressureGapReason(reason)
    }
}

/// Pressure series split into contiguous segments around Pressure gaps.
struct PressureSeriesPresentation: Hashable, Sendable {
    let tankSlot: TankSlot?
    let segments: [[ProfilePressurePoint]]
    let gaps: [PressureGapSpan]

    var pressurePointCount: Int {
        segments.reduce(0) { $0 + $1.count }
    }

    var hasPressureData: Bool {
        pressurePointCount > 0
    }

    var breaksSeries: Bool {
        !gaps.isEmpty
    }

    var isEmpty: Bool {
        !hasPressureData && gaps.isEmpty
    }
}

/// Presentation model for the dive detail profile chart (SPEC §2.4).
struct DiveProfilePresentation: Hashable, Sendable {
    let depthPoints: [ProfileDepthPoint]
    let pressure: PressureSeriesPresentation
    let durationMilliseconds: Int64
    let maxDepth: Depth?

    var hasDepthData: Bool {
        !depthPoints.isEmpty
    }

    /// Builds the profile from the resolved sample stream and stored Pressure
    /// gaps. Stored gaps are authoritative: readings inside them are ignored
    /// and contiguous gap samples become one reasoned span.
    static func build(
        samples: [DiveSample],
        storedGaps: [PressureGap],
        tankSlot: TankSlot? = nil
    ) -> DiveProfilePresentation {
        let resolvedSlot = tankSlot
            ?? samples.first(where: { !$0.gasSupplyPressures.isEmpty })?.gasSupplyPressures.first?.tankSlot
            ?? .t1

        let window = InWaterWindowCalculator.window(for: samples)
        guard let lastInWaterIndex = window.segments.last?.endSampleIndex,
              samples.indices.contains(lastInWaterIndex)
        else {
            return DiveProfilePresentation(
                depthPoints: [],
                pressure: PressureSeriesPresentation(
                    tankSlot: resolvedSlot,
                    segments: [],
                    gaps: []
                ),
                durationMilliseconds: 0,
                maxDepth: nil
            )
        }

        let retainedSamples = Array(samples[0...lastInWaterIndex])
        let retainedGaps = storedGaps.compactMap { gap -> PressureGap? in
            guard gap.startSampleIndex <= lastInWaterIndex else { return nil }
            var clamped = gap
            clamped.endSampleIndex = min(gap.endSampleIndex, lastInWaterIndex)
            return clamped
        }

        var depthPoints = retainedSamples.map {
            ProfileDepthPoint(timeMilliseconds: $0.timeMilliseconds, depth: $0.depth)
        }
        if let first = retainedSamples.first, first.depth.millimetres > 0 {
            depthPoints.insert(
                ProfileDepthPoint(timeMilliseconds: first.timeMilliseconds, depth: Depth(millimetres: 0)),
                at: 0
            )
        }
        let durationMilliseconds: Int64
        if let first = retainedSamples.first?.timeMilliseconds,
           let last = retainedSamples.last?.timeMilliseconds,
           last > first
        {
            durationMilliseconds = last - first
        } else {
            durationMilliseconds = 0
        }
        let maxDepth = retainedSamples.map(\.depth).max {
            $0.millimetres < $1.millimetres
        }

        let pressure = buildPressureSeries(
            samples: retainedSamples,
            storedGaps: retainedGaps,
            tankSlot: resolvedSlot
        )
        return DiveProfilePresentation(
            depthPoints: depthPoints,
            pressure: pressure,
            durationMilliseconds: durationMilliseconds,
            maxDepth: maxDepth
        )
    }

    private static func buildPressureSeries(
        samples: [DiveSample],
        storedGaps: [PressureGap],
        tankSlot: TankSlot
    ) -> PressureSeriesPresentation {
        guard !samples.isEmpty else {
            let gaps = storedGaps
                .sorted { lhs, rhs in
                    if lhs.startSampleIndex != rhs.startSampleIndex {
                        return lhs.startSampleIndex < rhs.startSampleIndex
                    }
                    return lhs.id.uuidString < rhs.id.uuidString
                }
                .map { gap in
                    PressureGapSpan(
                        startSampleIndex: gap.startSampleIndex,
                        endSampleIndex: gap.endSampleIndex,
                        startMilliseconds: nil,
                        endMilliseconds: nil,
                        reason: gap.reason
                    )
                }
            return PressureSeriesPresentation(
                tankSlot: tankSlot,
                segments: [],
                gaps: gaps
            )
        }

        let hasPressureConcept = samples.contains { !$0.gasSupplyPressures.isEmpty }
            || !storedGaps.isEmpty
        var segments: [[ProfilePressurePoint]] = []
        var currentSegment: [ProfilePressurePoint] = []
        var gaps: [PressureGapSpan] = []
        var activeGapStart: Int?
        var activeGapEnd: Int?
        var activeGapReason: PressureGapReason?

        func closeSegment() {
            guard !currentSegment.isEmpty else { return }
            segments.append(currentSegment)
            currentSegment = []
        }

        func closeGap() {
            guard let start = activeGapStart,
                  let end = activeGapEnd,
                  let reason = activeGapReason
            else {
                return
            }
            let startTime = samples.indices.contains(start)
                ? samples[start].timeMilliseconds
                : nil
            let endTime = samples.indices.contains(end)
                ? samples[end].timeMilliseconds
                : nil
            gaps.append(
                PressureGapSpan(
                    startSampleIndex: start,
                    endSampleIndex: end,
                    startMilliseconds: startTime,
                    endMilliseconds: endTime,
                    reason: reason
                )
            )
            activeGapStart = nil
            activeGapEnd = nil
            activeGapReason = nil
        }

        for (index, sample) in samples.enumerated() {
            let storedGap = storedGaps.first {
                $0.startSampleIndex <= index && index <= $0.endSampleIndex
            }
            let reading = sample.gasSupplyPressures.first { $0.tankSlot == tankSlot }?.reading

            var gapReason: PressureGapReason?
            var pressurePoint: ProfilePressurePoint?

            if let storedGap {
                gapReason = storedGap.reason
            } else if let reading {
                switch reading {
                case let .pressure(pressure, battery):
                    pressurePoint = ProfilePressurePoint(
                        timeMilliseconds: sample.timeMilliseconds,
                        pressure: pressure,
                        battery: battery
                    )
                case let .gap(reason):
                    gapReason = reason
                }
            } else if hasPressureConcept {
                gapReason = .unknownSentinel
            }

            if let gapReason {
                closeSegment()
                if activeGapReason == gapReason, activeGapEnd == index - 1 {
                    activeGapEnd = index
                } else {
                    closeGap()
                    activeGapStart = index
                    activeGapEnd = index
                    activeGapReason = gapReason
                }
            } else if let pressurePoint {
                closeGap()
                currentSegment.append(pressurePoint)
            }
        }
        closeGap()
        closeSegment()

        return PressureSeriesPresentation(
            tankSlot: tankSlot,
            segments: segments,
            gaps: gaps
        )
    }
}
