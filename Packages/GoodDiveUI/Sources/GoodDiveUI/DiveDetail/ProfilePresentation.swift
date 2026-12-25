import Foundation
import GoodDiveDomain

/// One depth sample plotted on the dive profile.
struct ProfileDepthPoint: Hashable, Sendable {
    let timeMilliseconds: Int64
    let depth: Depth
}

/// One labelled tick on the profile's elapsed-time axis.
struct ProfileTimeTick: Identifiable, Hashable, Sendable {
    let elapsedMilliseconds: Int64
    let label: String

    var id: Int64 { elapsedMilliseconds }
}

/// One labelled tick on the depth axis, positioned by canonical depth and
/// labelled in the display unit system.
struct ProfileDepthTick: Identifiable, Hashable, Sendable {
    let depth: Depth
    let label: String

    var id: Int64 { depth.millimetres }
}

/// One labelled tick on the gas-supply pressure axis, positioned by canonical
/// pressure and labelled in the display unit system.
struct ProfilePressureTick: Identifiable, Hashable, Sendable {
    let pressure: Pressure
    let label: String

    var id: Int64 { pressure.millibars }
}

/// The trimmed profile domain shared by the plotted curves and their axes.
struct ProfileChartDomain: Hashable, Sendable {
    let startMilliseconds: Int64
    let endMilliseconds: Int64
    let maxDepth: Depth

    var durationMilliseconds: Int64 {
        Swift.max(endMilliseconds - startMilliseconds, 0)
    }

    /// Maps a horizontal fraction (`0...1`) of the plot to elapsed time.
    func elapsedMilliseconds(atFraction fraction: Double) -> Int64 {
        let clamped = min(max(fraction, 0), 1)
        return Int64((clamped * Double(durationMilliseconds)).rounded())
    }
}

/// The depth, event time, and optional pressure at a pointer position on the
/// depth profile. Depth uses linear interpolation between adjacent plotted
/// samples (the drawn curve). Pressure interpolates only within one contiguous
/// segment and is `nil` inside a Pressure gap or outside pressure coverage, so
/// a gap is never bridged.
struct ProfileReadout: Hashable, Sendable {
    let elapsedMilliseconds: Int64
    let depth: Depth
    let pressure: Pressure?

    var timeText: String {
        DiveDisplayFormat.duration(seconds: Int(Swift.max(0, elapsedMilliseconds) / 1_000))
    }

    func depthText(in unitSystem: UnitSystem) -> String {
        DiveDisplayFormat.depth(depth, in: unitSystem)
    }

    func pressureText(in unitSystem: UnitSystem) -> String? {
        pressure.map { DiveDisplayFormat.pressure($0, in: unitSystem) }
    }

    func readoutText(in unitSystem: UnitSystem) -> String {
        var parts = [timeText, depthText(in: unitSystem)]
        if let pressureText = pressureText(in: unitSystem) {
            parts.append(pressureText)
        }
        return parts.joined(separator: " · ")
    }

    /// VoiceOver announcement alongside the visual cursor and readout.
    func accessibleText(in unitSystem: UnitSystem) -> String {
        var parts = [
            "Time \(timeText)",
            "Depth \(depthText(in: unitSystem))",
        ]
        if let pressureText = pressureText(in: unitSystem) {
            parts.append("Pressure \(pressureText)")
        }
        return parts.joined(separator: ", ")
    }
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

    /// Canonical pressure range across all contiguous segments, or `nil` when
    /// there are no pressure readings.
    var pressureRange: ClosedRange<Int64>? {
        let values = segments.flatMap { $0 }.map(\.pressure.millibars)
        guard let low = values.min(), let high = values.max() else { return nil }
        return low...high
    }
}

/// Presentation model for the dive detail profile chart (SPEC §2.1).
struct DiveProfilePresentation: Hashable, Sendable {
    let depthPoints: [ProfileDepthPoint]
    let pressure: PressureSeriesPresentation
    let durationMilliseconds: Int64
    let maxDepth: Depth?

    var hasDepthData: Bool {
        !depthPoints.isEmpty
    }

    /// The trimmed profile domain shared by the plotted curves and their axes.
    var chartDomain: ProfileChartDomain? {
        guard let first = depthPoints.first?.timeMilliseconds,
              let last = depthPoints.last?.timeMilliseconds,
              let deepest = depthPoints.map(\.depth).max(by: {
                  $0.millimetres < $1.millimetres
              })
        else {
            return nil
        }
        return ProfileChartDomain(
            startMilliseconds: first,
            endMilliseconds: last,
            maxDepth: deepest
        )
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
        if let first = retainedSamples.first,
           let start = leadingAnchorTime(samples: samples, first: first)
        {
            depthPoints.insert(
                ProfileDepthPoint(timeMilliseconds: start, depth: Depth(millimetres: 0)),
                at: 0
            )
        }
        if samples.indices.contains(lastInWaterIndex + 1),
           let lastPoint = depthPoints.last
        {
            let surfacing = samples[lastInWaterIndex + 1]
            if surfacing.timeMilliseconds > lastPoint.timeMilliseconds {
                depthPoints.append(
                    ProfileDepthPoint(
                        timeMilliseconds: surfacing.timeMilliseconds,
                        depth: Depth(millimetres: 0)
                    )
                )
            }
        }
        let durationMilliseconds: Int64
        if let first = depthPoints.first?.timeMilliseconds,
           let last = depthPoints.last?.timeMilliseconds,
           last > first
        {
            durationMilliseconds = last - first
        } else {
            durationMilliseconds = 0
        }
        let maxDepth = depthPoints.map(\.depth).max {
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

    /// The leading depth-0 anchor sits one sample interval before the first
    /// logged sample so the descent spans real time (the dive starts at `t = 0`
    /// for a stream whose first sample is at the interval). When the first
    /// sample is already at depth 0, or no earlier point can be derived, no
    /// duplicate anchor is added.
    private static func leadingAnchorTime(
        samples: [DiveSample],
        first: DiveSample
    ) -> Int64? {
        guard first.depth.millimetres > 0 else { return nil }
        let interval: Int64
        if samples.count >= 2 {
            let delta = samples[1].timeMilliseconds - samples[0].timeMilliseconds
            interval = delta > 0 ? delta : max(first.timeMilliseconds, 0)
        } else {
            interval = max(first.timeMilliseconds, 0)
        }
        let start = max(first.timeMilliseconds - interval, 0)
        guard start < first.timeMilliseconds else { return nil }
        return start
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


// MARK: - Pointer readout

extension DiveProfilePresentation {
    /// Resolves an elapsed time position to the depth, time, and optional
    /// pressure under the pointer. The elapsed time is clamped to the trimmed
    /// profile domain; returns `nil` when the profile has no depth samples.
    func readout(atElapsedMilliseconds elapsedMilliseconds: Int64) -> ProfileReadout? {
        guard let domain = chartDomain else { return nil }
        let elapsed = min(Swift.max(elapsedMilliseconds, 0), domain.durationMilliseconds)
        let target = domain.startMilliseconds + elapsed
        return ProfileReadout(
            elapsedMilliseconds: elapsed,
            depth: depthReadout(atAbsoluteMilliseconds: target),
            pressure: pressureReadout(atAbsoluteMilliseconds: target)
        )
    }

    private func depthReadout(atAbsoluteMilliseconds target: Int64) -> Depth {
        guard let first = depthPoints.first else { return Depth(millimetres: 0) }
        if target <= first.timeMilliseconds { return first.depth }
        guard let last = depthPoints.last else { return first.depth }
        if target >= last.timeMilliseconds { return last.depth }
        for index in 1..<depthPoints.count {
            let previous = depthPoints[index - 1]
            let current = depthPoints[index]
            guard target <= current.timeMilliseconds else { continue }
            let millimetres = Self.interpolate(
                startTime: previous.timeMilliseconds,
                endTime: current.timeMilliseconds,
                startValue: previous.depth.millimetres,
                endValue: current.depth.millimetres,
                at: target
            )
            return Depth(millimetres: millimetres)
        }
        return last.depth
    }

    private func pressureReadout(atAbsoluteMilliseconds target: Int64) -> Pressure? {
        for segment in pressure.segments {
            guard let first = segment.first, let last = segment.last else { continue }
            guard target >= first.timeMilliseconds, target <= last.timeMilliseconds else {
                continue
            }
            if let exact = segment.first(where: { $0.timeMilliseconds == target }) {
                return exact.pressure
            }
            for index in 1..<segment.count {
                let previous = segment[index - 1]
                let current = segment[index]
                guard target >= previous.timeMilliseconds,
                      target <= current.timeMilliseconds
                else {
                    continue
                }
                let millibars = Self.interpolate(
                    startTime: previous.timeMilliseconds,
                    endTime: current.timeMilliseconds,
                    startValue: previous.pressure.millibars,
                    endValue: current.pressure.millibars,
                    at: target
                )
                return Pressure(millibars: millibars)
            }
        }
        return nil
    }

    private static func interpolate(
        startTime: Int64,
        endTime: Int64,
        startValue: Int64,
        endValue: Int64,
        at target: Int64
    ) -> Int64 {
        guard endTime > startTime else { return startValue }
        let clamped = min(Swift.max(target, startTime), endTime)
        if clamped == startTime { return startValue }
        if clamped == endTime { return endValue }
        let fraction = Decimal(clamped - startTime) / Decimal(endTime - startTime)
        let value = Decimal(startValue)
            + (Decimal(endValue) - Decimal(startValue)) * fraction
        var source = value
        var rounded = Decimal()
        NSDecimalRound(&rounded, &source, 0, .plain)
        return NSDecimalNumber(decimal: rounded).int64Value
    }
}

// MARK: - Axis ticks

extension DiveProfilePresentation {
    /// Labelled elapsed-time ticks for the trimmed profile duration. Tick
    /// density stays readable at iPad mini widths (at most five labels).
    func timeAxisTicks(maxIntervals: Int = 4) -> [ProfileTimeTick] {
        guard let domain = chartDomain, domain.durationMilliseconds > 0 else {
            return []
        }
        let durationSeconds = Swift.max(domain.durationMilliseconds / 1_000, 1)
        let stepSeconds = Self.niceStep(
            for: Decimal(durationSeconds),
            candidates: Self.timeStepCandidates,
            maxIntervals: Swift.max(maxIntervals, 1)
        )
        let stepMilliseconds = NSDecimalNumber(decimal: stepSeconds).int64Value * 1_000
        var ticks: [ProfileTimeTick] = []
        var elapsed: Int64 = 0
        while elapsed <= domain.durationMilliseconds {
            ticks.append(
                ProfileTimeTick(
                    elapsedMilliseconds: elapsed,
                    label: DiveDisplayFormat.duration(seconds: Int(elapsed / 1_000))
                )
            )
            if elapsed == domain.durationMilliseconds {
                break
            }
            elapsed += stepMilliseconds
        }
        return ticks
    }

    /// Labelled depth ticks from 0 at the surface line to the profile's deepest
    /// plotted point, converted for display only (ADR-0009).
    func depthAxisTicks(
        unitSystem: UnitSystem,
        maxIntervals: Int = 4
    ) -> [ProfileDepthTick] {
        guard let domain = chartDomain else { return [] }
        let surface = Depth(millimetres: 0)
        let maxValue = UnitConversion.value(of: domain.maxDepth, in: unitSystem.depthUnit)
        guard maxValue > 0 else {
            return [
                ProfileDepthTick(
                    depth: surface,
                    label: DiveDisplayFormat.depth(surface, in: unitSystem)
                ),
            ]
        }
        let step = Self.niceStep(
            for: maxValue,
            candidates: Self.depthStepCandidates(unitSystem),
            maxIntervals: Swift.max(maxIntervals, 1)
        )
        var ticks: [ProfileDepthTick] = []
        var multiple: Int64 = 0
        while true {
            let value = step * Decimal(multiple)
            if value > maxValue { break }
            let depth = UnitConversion.depth(value, in: unitSystem.depthUnit)
            ticks.append(
                ProfileDepthTick(
                    depth: depth,
                    label: DiveDisplayFormat.depth(depth, in: unitSystem)
                )
            )
            multiple += 1
        }
        return ticks
    }

    /// Labelled gas-supply pressure ticks inside the plotted pressure range,
    /// converted for display only.
    func pressureAxisTicks(
        unitSystem: UnitSystem,
        maxIntervals: Int = 5
    ) -> [ProfilePressureTick] {
        guard let range = pressure.pressureRange else { return [] }
        let low = Pressure(millibars: range.lowerBound)
        let high = Pressure(millibars: range.upperBound)
        if range.lowerBound == range.upperBound {
            return [
                ProfilePressureTick(
                    pressure: low,
                    label: DiveDisplayFormat.pressure(low, in: unitSystem)
                ),
            ]
        }
        let lowValue = UnitConversion.value(of: low, in: unitSystem.pressureUnit)
        let highValue = UnitConversion.value(of: high, in: unitSystem.pressureUnit)
        let span = highValue - lowValue
        let step = Self.niceStep(
            for: span,
            candidates: Self.pressureStepCandidates(unitSystem),
            maxIntervals: Swift.max(maxIntervals, 1)
        )
        var quotient = lowValue / step
        var firstMultiple = Decimal()
        NSDecimalRound(&firstMultiple, &quotient, 0, .up)
        var ticks: [ProfilePressureTick] = []
        var multiple = firstMultiple
        while true {
            let value = step * multiple
            if value > highValue { break }
            let pressure = UnitConversion.pressure(value, in: unitSystem.pressureUnit)
            ticks.append(
                ProfilePressureTick(
                    pressure: pressure,
                    label: DiveDisplayFormat.pressure(pressure, in: unitSystem)
                )
            )
            multiple += 1
        }
        if ticks.isEmpty {
            return [
                ProfilePressureTick(
                    pressure: low,
                    label: DiveDisplayFormat.pressure(low, in: unitSystem)
                ),
                ProfilePressureTick(
                    pressure: high,
                    label: DiveDisplayFormat.pressure(high, in: unitSystem)
                ),
            ]
        }
        return ticks
    }

    private static func niceStep(
        for extent: Decimal,
        candidates: [Decimal],
        maxIntervals: Int
    ) -> Decimal {
        let limit = Decimal(maxIntervals)
        for candidate in candidates where candidate > 0 {
            if extent <= candidate * limit {
                return candidate
            }
        }
        return candidates.last ?? Decimal(1)
    }

    private static let timeStepCandidates: [Decimal] = [
        1, 2, 5, 10, 15, 20, 30, 60, 120, 180, 300, 600, 900, 1_200, 1_800,
        3_600, 7_200, 10_800, 21_600, 43_200, 86_400, 172_800, 604_800,
    ]

    private static func depthStepCandidates(_ unitSystem: UnitSystem) -> [Decimal] {
        switch unitSystem {
        case .metric:
            [
                Decimal(string: "0.1")!,
                Decimal(string: "0.2")!,
                Decimal(string: "0.5")!,
                1, 2, Decimal(string: "2.5")!, 5, 10, 20, 25, 50, 100, 200, 250,
                500, 1_000, 2_000, 2_500, 5_000, 10_000, 20_000, 25_000, 50_000,
            ]
        case .imperial:
            [
                1, 2, 5, 10, 20, 50, 100, 200, 500, 1_000, 2_000, 5_000, 10_000,
                20_000, 50_000,
            ]
        }
    }

    private static func pressureStepCandidates(_ unitSystem: UnitSystem) -> [Decimal] {
        switch unitSystem {
        case .metric:
            [
                Decimal(string: "0.1")!,
                Decimal(string: "0.2")!,
                Decimal(string: "0.5")!,
                1, 2, 5, 10, 20, 25, 50, 100, 200, 250, 500, 1_000, 2_000, 2_500,
                5_000,
            ]
        case .imperial:
            [1, 2, 5, 10, 20, 50, 100, 200, 500, 1_000, 2_000, 5_000]
        }
    }
}
