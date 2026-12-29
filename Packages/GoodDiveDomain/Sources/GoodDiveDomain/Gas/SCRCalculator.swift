import Foundation

/// Why a dive's SCR could not be calculated (SPEC §5.2).
public enum SCRUnavailabilityReason: String, Codable, Sendable, CaseIterable, Hashable {
    case noPrimaryGasSupply
    case multipleGasSupplies
    case missingPressureReadings
    case nonPositivePressureDrop
    case missingDuration
    case nonPositiveDuration
    case missingDepth
    case missingCylinderCapacity
}

/// The inputs to a dive's SCR calculation over its in-water window.
public struct DiveSCRInputs: Hashable, Sendable {
    public var diveID: UUID
    public var unitSystem: UnitSystem
    public var supplies: [GasSupply]
    public var samples: [DiveSample]
    public var inWaterWindow: InWaterWindow
    public var primaryTankSlot: TankSlot
    public var fallbackAverageDepth: Depth?
    public var enteredStartPressure: Pressure?
    public var enteredEndPressure: Pressure?
    public var enteredDuration: DeviceDuration?
    public var enteredAverageDepth: Depth?
    public var overrides: [Override]

    public init(
        diveID: UUID,
        unitSystem: UnitSystem,
        supplies: [GasSupply],
        samples: [DiveSample] = [],
        inWaterWindow: InWaterWindow = InWaterWindow(),
        primaryTankSlot: TankSlot = .t1,
        fallbackAverageDepth: Depth? = nil,
        enteredStartPressure: Pressure? = nil,
        enteredEndPressure: Pressure? = nil,
        enteredDuration: DeviceDuration? = nil,
        enteredAverageDepth: Depth? = nil,
        overrides: [Override] = []
    ) {
        self.diveID = diveID
        self.unitSystem = unitSystem
        self.supplies = supplies
        self.samples = samples
        self.inWaterWindow = inWaterWindow
        self.primaryTankSlot = primaryTankSlot
        self.fallbackAverageDepth = fallbackAverageDepth
        self.enteredStartPressure = enteredStartPressure
        self.enteredEndPressure = enteredEndPressure
        self.enteredDuration = enteredDuration
        self.enteredAverageDepth = enteredAverageDepth
        self.overrides = overrides
    }
}

/// The result of a dive SCR calculation, including eligibility and provenance.
public struct SCRResult: Hashable, Sendable {
    public let scr: SCR?
    public let unavailableReasons: [SCRUnavailabilityReason]
    public let startPressure: Pressure?
    public let endPressure: Pressure?
    public let duration: DeviceDuration?
    public let averageDepth: Depth?
    public let averageATA: Decimal?
    public let appliedOverrides: [Override]

    public var isValid: Bool { scr != nil }

    public init(
        scr: SCR?,
        unavailableReasons: [SCRUnavailabilityReason],
        startPressure: Pressure?,
        endPressure: Pressure?,
        duration: DeviceDuration?,
        averageDepth: Depth?,
        averageATA: Decimal?,
        appliedOverrides: [Override]
    ) {
        self.scr = scr
        self.unavailableReasons = unavailableReasons
        self.startPressure = startPressure
        self.endPressure = endPressure
        self.duration = duration
        self.averageDepth = averageDepth
        self.averageATA = averageATA
        self.appliedOverrides = appliedOverrides
    }
}

/// Deprecated string spellings kept for source compatibility; all keys and
/// aliases live in `OverrideFieldKey`.
public enum SCRFieldKey {
    public static let scr = OverrideFieldKey.scr.rawValue
    public static let startPressure = OverrideFieldKey.startPressure.rawValue
    public static let endPressure = OverrideFieldKey.endPressure.rawValue
    public static let duration = OverrideFieldKey.duration.rawValue
    public static let averageDepth = OverrideFieldKey.averageDepth.rawValue
}

/// Computes GUE SCR from a dive's in-water window and applies Overrides.
public enum SCRCalculator {
    public static func calculate(_ inputs: DiveSCRInputs) -> SCRResult {
        let relevantOverrides = inputs.overrides
            .filter { override in
                override.targetID == inputs.diveID
                    || inputs.supplies.contains { $0.id == override.targetID }
            }
            .sorted { lhs, rhs in
                if lhs.recordedAt == rhs.recordedAt {
                    return lhs.id.uuidString < rhs.id.uuidString
                }
                return lhs.recordedAt < rhs.recordedAt
            }

        func latestOverride(keys: [String]) -> Override? {
            relevantOverrides.last { keys.contains($0.fieldKey) }
        }

        var applied: [Override] = []
        var reasons: [SCRUnavailabilityReason] = []

        if let direct = latestOverride(keys: OverrideFieldKey.scr.aliases),
            case let .number(value) = direct.value
        {
            applied.append(direct)
            let scr = SCR(value: value, unitSystem: inputs.unitSystem)
            let extracted = extractSampleData(inputs: inputs, supply: nil)
            return SCRResult(
                scr: scr,
                unavailableReasons: [],
                startPressure: extracted.startPressure,
                endPressure: extracted.endPressure,
                duration: extracted.duration,
                averageDepth: extracted.averageDepth,
                averageATA: nil,
                appliedOverrides: applied
            )
        }

        // Supplies eligibility.
        let primarySupplies = inputs.supplies.filter { $0.role == .primary }
        var supply: GasSupply?
        if inputs.supplies.count == 0 || primarySupplies.isEmpty {
            reasons.append(.noPrimaryGasSupply)
        } else if inputs.supplies.count > 1 || primarySupplies.count > 1 {
            reasons.append(.multipleGasSupplies)
        } else {
            supply = primarySupplies[0]
        }

        let extracted = extractSampleData(inputs: inputs, supply: supply)

        // Start/end pressure.
        var start = extracted.startPressure ?? inputs.enteredStartPressure
        var end = extracted.endPressure ?? inputs.enteredEndPressure
        if let override = latestOverride(keys: OverrideFieldKey.startPressure.aliases) {
            if case let .pressure(value) = override.value {
                start = value
                applied.append(override)
            }
        }
        if let override = latestOverride(keys: OverrideFieldKey.endPressure.aliases) {
            if case let .pressure(value) = override.value {
                end = value
                applied.append(override)
            }
        }
        if start == nil || end == nil {
            reasons.append(.missingPressureReadings)
        } else if let start, let end, start.millibars <= end.millibars {
            reasons.append(.nonPositivePressureDrop)
        }

        // Duration.
        var duration = inputs.enteredDuration ?? extracted.duration
        if let override = latestOverride(keys: OverrideFieldKey.duration.aliases) {
            if case let .duration(value) = override.value {
                duration = value
                applied.append(override)
            }
        }
        if duration == nil {
            reasons.append(.missingDuration)
        } else if let duration, duration.seconds <= 0 {
            reasons.append(.nonPositiveDuration)
        }

        // Average depth.
        var averageDepth = inputs.enteredAverageDepth ?? extracted.averageDepth ?? inputs.fallbackAverageDepth
        if let override = latestOverride(keys: OverrideFieldKey.averageDepth.aliases) {
            if case let .depth(value) = override.value {
                averageDepth = value
                applied.append(override)
            }
        }
        if averageDepth == nil {
            reasons.append(.missingDepth)
        }

        // Capacity.
        var waterCapacity: Rational?
        var tankFactor: Rational?
        if let supply {
            let cylinder = supply.cylinderSet.cylinder
            let count = Rational(supply.cylinderSet.count.cylinderCount)
            switch inputs.unitSystem {
            case .metric:
                waterCapacity = GUENativeUnits.volumeLitres(cylinder.waterCapacity) * count
            case .imperial:
                tankFactor = Rational(Int128(CylinderPresetCatalog.tankFactor(for: supply.cylinderSet).hundredths), 100)
            }
            if inputs.unitSystem == .metric, let waterCapacity, !waterCapacity.isPositive {
                reasons.append(.missingCylinderCapacity)
            } else if inputs.unitSystem == .imperial, let tankFactor, !tankFactor.isPositive {
                reasons.append(.missingCylinderCapacity)
            }
        }

        let averageATADecimal: Decimal? = averageDepth.map { depth in
            let native = GUENativeUnits.depth(depth, unitSystem: inputs.unitSystem)
            let ata: Rational =
                inputs.unitSystem == .metric
                ? native / Rational(10) + Rational(1)
                : native / Rational(33) + Rational(1)
            return ata.decimal
        }

        // De-duplicate reasons while preserving stable order.
        var uniqueReasons: [SCRUnavailabilityReason] = []
        for reason in reasons where !uniqueReasons.contains(reason) {
            uniqueReasons.append(reason)
        }

        guard uniqueReasons.isEmpty,
            let start,
            let end,
            let duration,
            let averageDepth
        else {
            return SCRResult(
                scr: nil,
                unavailableReasons: uniqueReasons,
                startPressure: start,
                endPressure: end,
                duration: duration,
                averageDepth: averageDepth,
                averageATA: averageATADecimal,
                appliedOverrides: applied
            )
        }

        let depthNative = GUENativeUnits.depth(averageDepth, unitSystem: inputs.unitSystem)
        let ata: Rational =
            inputs.unitSystem == .metric
            ? depthNative / Rational(10) + Rational(1)
            : depthNative / Rational(33) + Rational(1)
        let deltaP =
            GUENativeUnits.exactPressure(start, unitSystem: inputs.unitSystem)
            - GUENativeUnits.exactPressure(end, unitSystem: inputs.unitSystem)
        let volume: Rational
        switch inputs.unitSystem {
        case .metric:
            volume = deltaP * (waterCapacity ?? .zero)
        case .imperial:
            volume = deltaP / Rational(100) * (tankFactor ?? .zero)
        }
        let durationMinutes = Rational(Int128(duration.seconds), 60)
        let scrValue = volume / (durationMinutes * ata)
        let scr = SCR(value: scrValue.decimal, unitSystem: inputs.unitSystem)

        return SCRResult(
            scr: scr,
            unavailableReasons: [],
            startPressure: start,
            endPressure: end,
            duration: duration,
            averageDepth: averageDepth,
            averageATA: ata.decimal,
            appliedOverrides: applied
        )
    }

    private struct ExtractedSampleData {
        var startPressure: Pressure?
        var endPressure: Pressure?
        var duration: DeviceDuration?
        var averageDepth: Depth?
    }

    private static func indicesInWindow(inputs: DiveSCRInputs) -> [Int] {
        var indices: [Int] = []
        for segment in inputs.inWaterWindow.segments {
            guard segment.endSampleIndex >= segment.startSampleIndex else { continue }
            let start = max(0, segment.startSampleIndex)
            let end = min(inputs.samples.count - 1, segment.endSampleIndex)
            if start <= end {
                indices.append(contentsOf: start...end)
            }
        }
        return indices
    }

    private static func extractSampleData(
        inputs: DiveSCRInputs,
        supply: GasSupply?
    ) -> ExtractedSampleData {
        let indices = indicesInWindow(inputs: inputs)
        var data = ExtractedSampleData()
        guard !indices.isEmpty else { return data }

        var firstPressure: Pressure?
        var lastPressure: Pressure?
        var depthSum: Int128 = 0
        var depthCount: Int128 = 0
        var elapsedMilliseconds: Int64 = 0

        for segment in inputs.inWaterWindow.segments {
            guard segment.endSampleIndex >= segment.startSampleIndex else { continue }
            let start = max(0, segment.startSampleIndex)
            let end = min(inputs.samples.count - 1, segment.endSampleIndex)
            guard start <= end else { continue }
            let firstTime = inputs.samples[start].timeMilliseconds
            let lastTime = inputs.samples[end].timeMilliseconds
            elapsedMilliseconds += max(0, lastTime - firstTime)
        }

        for index in indices {
            let sample = inputs.samples[index]
            depthSum += Int128(sample.depth.millimetres)
            depthCount += 1
            if supply != nil {
                for tank in sample.gasSupplyPressures where tank.tankSlot == inputs.primaryTankSlot {
                    if case let .pressure(pressure, _) = tank.reading {
                        if firstPressure == nil {
                            firstPressure = pressure
                        }
                        lastPressure = pressure
                    }
                }
            }
        }

        data.startPressure = firstPressure
        data.endPressure = lastPressure
        if elapsedMilliseconds > 0 {
            data.duration = DeviceDuration(seconds: Int(elapsedMilliseconds / 1_000))
        }
        if depthCount > 0 {
            let meanMillimetres = Rational(depthSum, depthCount)
            data.averageDepth = Depth(millimetres: Int64(meanMillimetres.rounded()))
        }
        return data
    }
}

/// Informational GUE SCR thresholds (SPEC §5.2) — never used in calculations.
public enum SCRThresholdBand: String, Codable, Sendable, CaseIterable {
    case good
    case average
    case poor
    case unclassified
}

public extension SCR {
    /// Informational band only; GUE publishes metric ranges and imperial
    /// good/poor thresholds, which are never used to alter calculations.
    var thresholdBand: SCRThresholdBand {
        switch unitSystem {
        case .metric:
            if value < Decimal(12) { return .unclassified }
            if value <= Decimal(15) { return .good }
            if value <= Decimal(20) { return .average }
            if value <= Decimal(25) { return .poor }
            return .unclassified
        case .imperial:
            if value < Decimal(string: "0.75")! { return .good }
            if value <= Decimal(1) { return .average }
            return .poor
        }
    }

    /// Rounded for display only: metric 1 decimal place, imperial 2.
    var displayValue: Decimal {
        let places = unitSystem == .metric ? 1 : 2
        var value = self.value
        var rounded = Decimal()
        NSDecimalRound(&rounded, &value, places, .plain)
        return rounded
    }

    var displayString: String {
        let places = unitSystem == .metric ? 1 : 2
        let value = displayValue
        let number = NSDecimalNumber(decimal: value)
        return String(format: "%.\(places)f", locale: Locale(identifier: "en_US_POSIX"), number.doubleValue)
    }
}
