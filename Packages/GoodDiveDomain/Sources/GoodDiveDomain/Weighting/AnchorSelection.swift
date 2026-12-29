import Foundation

/// A neutral Weight check selected as an anchor, with any per-check total
/// weight Override applied while preserving the original logged value.
public struct WeightAnchor: Identifiable, Hashable, Sendable, Codable {
    public let checkID: UUID
    public let equipmentConfigurationID: UUID
    public let waterType: WaterType
    public let originalWeight: Mass
    public let effectiveWeight: Mass
    public let checkedAt: Date
    public let tankGasState: TankGasState
    public let isPinned: Bool
    public let appliedOverride: Bool

    public var id: UUID { checkID }

    public var anchorCheck: AnchorCheck {
        AnchorCheck(
            weightCheckID: checkID,
            equipmentConfigurationID: equipmentConfigurationID,
            waterType: waterType,
            totalWeight: effectiveWeight,
            checkedAt: checkedAt
        )
    }

    public init(
        checkID: UUID,
        equipmentConfigurationID: UUID,
        waterType: WaterType,
        originalWeight: Mass,
        effectiveWeight: Mass,
        checkedAt: Date,
        tankGasState: TankGasState,
        isPinned: Bool,
        appliedOverride: Bool
    ) {
        self.checkID = checkID
        self.equipmentConfigurationID = equipmentConfigurationID
        self.waterType = waterType
        self.originalWeight = originalWeight
        self.effectiveWeight = effectiveWeight
        self.checkedAt = checkedAt
        self.tankGasState = tankGasState
        self.isPinned = isPinned
        self.appliedOverride = appliedOverride
    }
}

/// Selected anchor checks plus filter counts for diagnostics/tests.
public struct WeightAnchorSelection: Hashable, Sendable, Codable {
    public let anchors: [WeightAnchor]
    public let eligibleCount: Int
    public let excludedCount: Int
    public let ineligibleOutcomeCount: Int
    public let unconfirmedCount: Int

    public var anchorCheckIDs: [UUID] {
        anchors.map(\.checkID)
    }

    public init(
        anchors: [WeightAnchor],
        eligibleCount: Int,
        excludedCount: Int,
        ineligibleOutcomeCount: Int,
        unconfirmedCount: Int
    ) {
        self.anchors = anchors
        self.eligibleCount = eligibleCount
        self.excludedCount = excludedCount
        self.ineligibleOutcomeCount = ineligibleOutcomeCount
        self.unconfirmedCount = unconfirmedCount
    }
}

/// Selects the most recent 3 neutral Anchor checks for an exact Equipment
/// configuration + Water type, respecting pin, exclude, confirmation and
/// per-check totalWeight Override state (SPEC §2.3; ADR-0006).
public enum WeightAnchorSelector {
    public static let totalWeightOverrideFieldKey = "totalWeight"

    public static func select(
        from checks: [WeightCheck],
        configurationID: UUID,
        waterType: WaterType,
        overrides: [Override] = []
    ) -> WeightAnchorSelection {
        var eligible: [WeightAnchor] = []
        var excludedCount = 0
        var ineligibleOutcomeCount = 0
        var unconfirmedCount = 0

        for check in checks {
            guard check.equipmentConfigurationID == configurationID,
                check.waterType == waterType
            else {
                continue
            }
            if check.isExcluded {
                excludedCount += 1
                continue
            }
            guard case .neutral = check.outcome else {
                ineligibleOutcomeCount += 1
                continue
            }
            guard check.isConfirmed else {
                unconfirmedCount += 1
                continue
            }

            let overrideMass = latestTotalWeightOverride(for: check, in: overrides)
            eligible.append(
                WeightAnchor(
                    checkID: check.id,
                    equipmentConfigurationID: check.equipmentConfigurationID,
                    waterType: check.waterType,
                    originalWeight: check.totalWeight,
                    effectiveWeight: overrideMass ?? check.totalWeight,
                    checkedAt: check.dateTime,
                    tankGasState: check.tankGasState,
                    isPinned: check.isPinned,
                    appliedOverride: overrideMass != nil
                )
            )
        }

        let sorted = eligible.sorted(by: recencyOrder)
        let pinned = sorted.filter(\.isPinned)
        let unpinned = sorted.filter { !$0.isPinned }
        let selected = Array((pinned + unpinned).prefix(3)).sorted(by: recencyOrder)

        return WeightAnchorSelection(
            anchors: selected,
            eligibleCount: eligible.count,
            excludedCount: excludedCount,
            ineligibleOutcomeCount: ineligibleOutcomeCount,
            unconfirmedCount: unconfirmedCount
        )
    }

    private static func latestTotalWeightOverride(for check: WeightCheck, in overrides: [Override]) -> Mass? {
        let matching =
            overrides
            .filter {
                $0.targetID == check.id
                    && $0.fieldKey == totalWeightOverrideFieldKey
            }
            .sorted { lhs, rhs in
                if lhs.recordedAt != rhs.recordedAt {
                    return lhs.recordedAt < rhs.recordedAt
                }
                return lhs.id.uuidString < rhs.id.uuidString
            }
        for override in matching.reversed() {
            if case .mass(let mass) = override.value {
                return mass
            }
        }
        return nil
    }

    static func recencyOrder(_ lhs: WeightAnchor, _ rhs: WeightAnchor) -> Bool {
        if lhs.checkedAt != rhs.checkedAt {
            return lhs.checkedAt > rhs.checkedAt
        }
        return lhs.checkID.uuidString < rhs.checkID.uuidString
    }
}

/// Small pure mass helpers.
public enum WeightMath {
    /// Median of canonical weights: middle value for odd counts, average of
    /// the two middle values rounded to the nearest gram for even counts.
    public static func median(of weights: [Mass]) -> Mass? {
        guard !weights.isEmpty else { return nil }
        let sorted = weights.map(\.grams).sorted()
        let count = sorted.count
        if count % 2 == 1 {
            return Mass(grams: sorted[count / 2])
        }
        let middleSum = Decimal(sorted[count / 2 - 1]) + Decimal(sorted[count / 2])
        return Mass(grams: WeightingDeltas.roundedInt64(middleSum / Decimal(2)))
    }
}
