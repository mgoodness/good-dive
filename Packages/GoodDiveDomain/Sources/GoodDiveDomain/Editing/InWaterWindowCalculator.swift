import Foundation

/// Canonical derived values for a dive, computed over its **In-water window**
/// only (samples deeper than 0.75 m; GLOSSARY: In-water window; ADR-0005).
///
/// Raw samples and the device's closing-record **Device duration** stay
/// untouched on the source record; `deviceDurationDiffers` flags when the
/// device value disagrees with the computed in-water duration.
public struct DerivedDiveSummary: Hashable, Sendable {
    public let inWaterWindow: InWaterWindow
    /// Sum of in-water segment spans (mid-dive surface gaps excluded).
    public let duration: DeviceDuration
    /// Trapezoidal mean depth over the in-water segments.
    public let averageDepth: Depth?
    public let maxDepth: Depth?
    public let minimumTemperature: Temperature?
    public let maximumTemperature: Temperature?
    public let meanTemperature: Temperature?
    /// First valid pressure reading in the in-water window for the primary slot.
    public let gasSupplyStartPressure: Pressure?
    /// Last valid pressure reading in the in-water window for the primary slot.
    public let gasSupplyEndPressure: Pressure?
    /// SCR evaluated over the same in-water window using #35's calculator.
    public let scrResult: SCRResult
    /// Device closing-record duration retained for secondary display.
    public let deviceDuration: DeviceDuration?
    /// Elapsed time between the first and last valid pressure readings in the
    /// in-water window, used by log-derived Planning SCR pool filtering.
    public let pressureWindow: DeviceDuration

    /// `true` when the device duration differs from the canonical in-water duration.
    public var deviceDurationDiffers: Bool {
        guard let deviceDuration else { return false }
        return deviceDuration != duration
    }

    public init(
        inWaterWindow: InWaterWindow,
        duration: DeviceDuration,
        averageDepth: Depth?,
        maxDepth: Depth?,
        minimumTemperature: Temperature?,
        maximumTemperature: Temperature?,
        meanTemperature: Temperature?,
        gasSupplyStartPressure: Pressure?,
        gasSupplyEndPressure: Pressure?,
        scrResult: SCRResult,
        deviceDuration: DeviceDuration?,
        pressureWindow: DeviceDuration = DeviceDuration(seconds: 0)
    ) {
        self.inWaterWindow = inWaterWindow
        self.duration = duration
        self.averageDepth = averageDepth
        self.maxDepth = maxDepth
        self.minimumTemperature = minimumTemperature
        self.maximumTemperature = maximumTemperature
        self.meanTemperature = meanTemperature
        self.gasSupplyStartPressure = gasSupplyStartPressure
        self.gasSupplyEndPressure = gasSupplyEndPressure
        self.scrResult = scrResult
        self.deviceDuration = deviceDuration
        self.pressureWindow = pressureWindow
    }
}

/// Detects the in-water window and computes canonical derived dive values.
///
/// Boundary rule: only samples strictly deeper than the threshold (default
/// 750 mm) are in-water. An in-water segment spans its first to its last
/// in-water sample timestamp; the transition interval to a surface sample is
/// not counted. Duration and mean depth exclude mid-dive surface gaps.
public enum InWaterWindowCalculator {
    /// Returns whether a sample is deeper than the surface threshold.
    public static func isInWater(
        _ sample: DiveSample,
        threshold: Depth = InWaterWindow.defaultSurfaceThreshold
    ) -> Bool {
        sample.depth.millimetres > threshold.millimetres
    }

    /// Detects contiguous in-water segments as 0-based sample index ranges.
    public static func window(
        for samples: [DiveSample],
        threshold: Depth = InWaterWindow.defaultSurfaceThreshold
    ) -> InWaterWindow {
        var segments: [InWaterWindow.Segment] = []
        var start: Int?
        for (index, sample) in samples.enumerated() {
            if isInWater(sample, threshold: threshold) {
                if start == nil {
                    start = index
                }
            } else if let segmentStart = start {
                segments.append(.init(startSampleIndex: segmentStart, endSampleIndex: index - 1))
                start = nil
            }
        }
        if let segmentStart = start {
            segments.append(.init(startSampleIndex: segmentStart, endSampleIndex: samples.count - 1))
        }
        return InWaterWindow(segments: segments)
    }

    /// Indices of every in-water sample, in sample order.
    public static func inWaterSampleIndices(
        samples: [DiveSample],
        window: InWaterWindow
    ) -> [Int] {
        var indices: [Int] = []
        for segment in window.segments where segment.endSampleIndex >= segment.startSampleIndex {
            let start = max(0, segment.startSampleIndex)
            let end = min(samples.count - 1, segment.endSampleIndex)
            if start <= end {
                indices.append(contentsOf: start...end)
            }
        }
        return indices
    }

    /// Computes canonical derived values for `samples` and delegates SCR to
    /// `SCRCalculator` with the same in-water duration and average depth.
    public static func summary(
        samples: [DiveSample],
        deviceDuration: DeviceDuration? = nil,
        diveID: UUID,
        unitSystem: UnitSystem,
        supplies: [GasSupply] = [],
        primaryTankSlot: TankSlot = .t1,
        overrides: [Override] = [],
        fallbackAverageDepth: Depth? = nil,
        threshold: Depth = InWaterWindow.defaultSurfaceThreshold
    ) -> DerivedDiveSummary {
        let window = window(for: samples, threshold: threshold)
        let indices = inWaterSampleIndices(samples: samples, window: window)

        let duration = inWaterDuration(samples: samples, window: window)
        let averageDepth = inWaterAverageDepth(samples: samples, window: window)
        let temperatures = indices.compactMap { samples[$0].temperature }
        let minTemperature = temperatures.min { $0.centidegreesCelsius < $1.centidegreesCelsius }
        let maxTemperature = temperatures.max { $0.centidegreesCelsius < $1.centidegreesCelsius }
        let meanTemperature = meanTemperature(temperatures)
        let maxDepth = indices.map { samples[$0].depth }.max { $0.millimetres < $1.millimetres }
        let pressures = indices.flatMap { index in
            samples[index].gasSupplyPressures.compactMap { tank -> Pressure? in
                guard tank.tankSlot == primaryTankSlot,
                      case let .pressure(pressure, _) = tank.reading
                else {
                    return nil
                }
                return pressure
            }
        }

        let pressureTimes: [Int64] = indices.compactMap { index in
            let sample = samples[index]
            guard sample.gasSupplyPressures.contains(where: { tank in
                tank.tankSlot == primaryTankSlot && {
                    if case .pressure = tank.reading { return true }
                    return false
                }()
            }) else { return nil }
            return sample.timeMilliseconds
        }
        let pressureWindow: DeviceDuration
        if let first = pressureTimes.first, let last = pressureTimes.last, last >= first {
            pressureWindow = DeviceDuration(seconds: Int((last - first) / 1_000))
        } else {
            pressureWindow = DeviceDuration(seconds: 0)
        }

        let scrResult = SCRCalculator.calculate(
            DiveSCRInputs(
                diveID: diveID,
                unitSystem: unitSystem,
                supplies: supplies,
                samples: samples,
                inWaterWindow: window,
                primaryTankSlot: primaryTankSlot,
                fallbackAverageDepth: fallbackAverageDepth,
                enteredDuration: indices.isEmpty ? nil : duration,
                enteredAverageDepth: averageDepth,
                overrides: overrides
            )
        )

        return DerivedDiveSummary(
            inWaterWindow: window,
            duration: duration,
            averageDepth: averageDepth,
            maxDepth: maxDepth,
            minimumTemperature: minTemperature,
            maximumTemperature: maxTemperature,
            meanTemperature: meanTemperature,
            gasSupplyStartPressure: pressures.first,
            gasSupplyEndPressure: pressures.last,
            scrResult: scrResult,
            deviceDuration: deviceDuration,
            pressureWindow: pressureWindow
        )
    }

    /// Sum of in-water segment spans in whole seconds (fractional seconds
    /// truncate, matching `SCRCalculator`'s duration extraction).
    public static func inWaterDuration(
        samples: [DiveSample],
        window: InWaterWindow
    ) -> DeviceDuration {
        var elapsedMilliseconds: Int128 = 0
        for segment in window.segments where segment.endSampleIndex >= segment.startSampleIndex {
            let start = max(0, segment.startSampleIndex)
            let end = min(samples.count - 1, segment.endSampleIndex)
            guard start <= end else { continue }
            let firstTime = Int128(samples[start].timeMilliseconds)
            let lastTime = Int128(samples[end].timeMilliseconds)
            if lastTime > firstTime {
                elapsedMilliseconds += lastTime - firstTime
            }
        }
        return DeviceDuration(seconds: Int(elapsedMilliseconds / 1_000))
    }

    /// Trapezoidal depth-time mean over the in-water segments; falls back to
    /// the arithmetic mean of in-water samples when no segment spans time.
    public static func inWaterAverageDepth(
        samples: [DiveSample],
        window: InWaterWindow
    ) -> Depth? {
        var integralNumerator: Int128 = 0
        var totalTime: Int128 = 0
        var depthSum: Int128 = 0
        var sampleCount: Int128 = 0

        for segment in window.segments where segment.endSampleIndex >= segment.startSampleIndex {
            let start = max(0, segment.startSampleIndex)
            let end = min(samples.count - 1, segment.endSampleIndex)
            guard start <= end else { continue }
            for index in start...end {
                depthSum += Int128(samples[index].depth.millimetres)
                sampleCount += 1
            }
            guard end > start else { continue }
            for index in start..<end {
                let current = samples[index]
                let next = samples[index + 1]
                let delta = Int128(next.timeMilliseconds) - Int128(current.timeMilliseconds)
                guard delta > 0 else { continue }
                let depthSumPair = Int128(current.depth.millimetres) + Int128(next.depth.millimetres)
                integralNumerator += depthSumPair * delta
                totalTime += delta
            }
        }

        guard sampleCount > 0 else { return nil }
        if totalTime > 0 {
            let mean = Rational(integralNumerator, 2 * totalTime)
            return Depth(millimetres: Int64(mean.rounded()))
        }
        let arithmetic = Rational(depthSum, sampleCount)
        return Depth(millimetres: Int64(arithmetic.rounded()))
    }

    private static func meanTemperature(_ temperatures: [Temperature]) -> Temperature? {
        guard !temperatures.isEmpty else { return nil }
        let sum = temperatures.reduce(Int128(0)) { $0 + Int128($1.centidegreesCelsius) }
        let mean = Rational(sum, Int128(temperatures.count))
        return Temperature(centidegreesCelsius: Int64(mean.rounded()))
    }
}
