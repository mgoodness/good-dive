import Foundation

public enum PlanningSCRAggregationMethod: String, Codable, Sendable, CaseIterable {
    case percentile75
    case mean
    case median
}

/// One valid dive candidate for a log-derived Planning SCR.
public struct RecentDiveSCR: Hashable, Sendable {
    public let diveID: UUID
    public let occurredAt: Date
    public let scr: SCR
    public let pressureWindow: DeviceDuration
    public let unitSystem: UnitSystem
    public let cylinderSetID: UUID?
    public let isManuallyIncluded: Bool
    public let isExcluded: Bool

    public init(
        diveID: UUID,
        occurredAt: Date,
        scr: SCR,
        pressureWindow: DeviceDuration,
        unitSystem: UnitSystem,
        cylinderSetID: UUID? = nil,
        isManuallyIncluded: Bool = false,
        isExcluded: Bool = false
    ) {
        self.diveID = diveID
        self.occurredAt = occurredAt
        self.scr = scr
        self.pressureWindow = pressureWindow
        self.unitSystem = unitSystem
        self.cylinderSetID = cylinderSetID
        self.isManuallyIncluded = isManuallyIncluded
        self.isExcluded = isExcluded
    }
}

public struct PlanningSCRAggregationResult: Hashable, Sendable {
    public let planningSCR: PlanningSCR
    public let method: PlanningSCRAggregationMethod?
    public let aggregateValue: SCR?
    public let contributingDiveIDs: [UUID]
    public let candidatePoolDiveIDs: [UUID]
    public let excludedDiveIDs: [UUID]
}

public enum PlanningSCRBuilder {
    public static func gueDefault(unitSystem: UnitSystem) -> PlanningSCR {
        let constants = GUEConstants.forUnitSystem(unitSystem)
        return PlanningSCR(
            scr: SCR(value: constants.defaultPlanningSCR, unitSystem: unitSystem),
            origin: .gueDefault
        )
    }

    public static func override(_ scr: SCR) -> PlanningSCR {
        PlanningSCR(scr: scr, origin: .override)
    }

    public static func override(value: Decimal, unitSystem: UnitSystem) -> PlanningSCR {
        PlanningSCR(
            scr: SCR(value: value, unitSystem: unitSystem),
            origin: .override
        )
    }

    /// Aggregates the most recent qualifying valid dives in the plan's pinned
    /// unit system. Missing a minimum-gas filter and cylinder-set matching,
    /// the last 10 qualifying dives are taken and aggregated (75th percentile
    /// by default). An Override replaces the aggregate (SPEC §5.2).
    public static func recentDiveAggregate(
        entries: [RecentDiveSCR],
        unitSystem: UnitSystem,
        method: PlanningSCRAggregationMethod = .percentile75,
        override: SCR? = nil
    ) -> PlanningSCRAggregationResult {
        if let override {
            return PlanningSCRAggregationResult(
                planningSCR: PlanningSCR(scr: override, origin: .override),
                method: nil,
                aggregateValue: override,
                contributingDiveIDs: [],
                candidatePoolDiveIDs: [],
                excludedDiveIDs: []
            )
        }

        let constants = GUEConstants.forUnitSystem(unitSystem)
        let minimumWindow = constants.recentDiveMinimumWindowSeconds

        let sameSystem = entries.filter { $0.unitSystem == unitSystem }
        let sorted = sameSystem.sorted { lhs, rhs in
            if lhs.occurredAt == rhs.occurredAt {
                return lhs.diveID.uuidString < rhs.diveID.uuidString
            }
            return lhs.occurredAt > rhs.occurredAt
        }

        var qualifying: [RecentDiveSCR] = []
        var excludedIDs: [UUID] = []
        for entry in sorted {
            let qualifiesByWindow = entry.pressureWindow.seconds >= minimumWindow
                || entry.isManuallyIncluded
            if entry.isExcluded || !qualifiesByWindow {
                excludedIDs.append(entry.diveID)
            } else {
                qualifying.append(entry)
            }
        }

        let pool = Array(qualifying.prefix(10))
        guard !pool.isEmpty else {
            return PlanningSCRAggregationResult(
                planningSCR: gueDefault(unitSystem: unitSystem),
                method: nil,
                aggregateValue: nil,
                contributingDiveIDs: [],
                candidatePoolDiveIDs: qualifying.map(\.diveID),
                excludedDiveIDs: excludedIDs
            )
        }

        let values = pool.map { Rational(decimal: $0.scr.value) }.sorted()
        let aggregate: Rational
        switch method {
        case .percentile75:
            aggregate = percentile(values, p: Rational(3, 4))
        case .mean:
            let sum = values.reduce(Rational.zero, +)
            aggregate = sum / Rational(values.count)
        case .median:
            aggregate = median(values)
        }

        let scr = SCR(value: aggregate.decimal, unitSystem: unitSystem)
        return PlanningSCRAggregationResult(
            planningSCR: PlanningSCR(scr: scr, origin: .recentDiveAggregate),
            method: method,
            aggregateValue: scr,
            contributingDiveIDs: pool.map(\.diveID),
            candidatePoolDiveIDs: qualifying.map(\.diveID),
            excludedDiveIDs: excludedIDs
        )
    }

    /// Linear-interpolated percentile (R-7) on a sorted non-empty array.
    private static func percentile(_ sorted: [Rational], p: Rational) -> Rational {
        if sorted.count == 1 {
            return sorted[0]
        }
        let position = p * Rational(sorted.count - 1)
        let lower = Int(position.floor())
        let fraction = position - Rational(lower)
        let upper = min(lower + 1, sorted.count - 1)
        if fraction.isZero {
            return sorted[lower]
        }
        return sorted[lower] + fraction * (sorted[upper] - sorted[lower])
    }

    private static func median(_ sorted: [Rational]) -> Rational {
        let count = sorted.count
        if count % 2 == 1 {
            return sorted[count / 2]
        }
        return (sorted[count / 2 - 1] + sorted[count / 2]) / Rational(2)
    }
}
