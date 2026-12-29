import Foundation
import Testing
import GoodDiveDomain

private let anchorConfigID = UUID(uuidString: "11111111-2222-3333-4444-555555555555")!
private let otherConfigID = UUID(uuidString: "99999999-2222-3333-4444-555555555555")!
private let baseAnchorDate = Date(timeIntervalSince1970: 1_800_000_000)

private func makeCheck(
    id: UInt32,
    offsetSeconds: TimeInterval,
    weightGrams: Int64,
    configID: UUID = anchorConfigID,
    waterType: WaterType = .salt,
    outcome: WeightCheckOutcome = .neutral(stopDepth: nil, reserveGas: nil),
    gasState: TankGasState = .reserve,
    provenance: WeightCheckProvenance = .userEntered,
    isConfirmed: Bool = true,
    isPinned: Bool = false,
    isExcluded: Bool = false
) -> WeightCheck {
    let uuid = UUID(uuidString: String(format: "00000000-0000-0000-0000-%012X", id))!
    return WeightCheck(
        id: uuid,
        createdAt: baseAnchorDate.addingTimeInterval(offsetSeconds),
        dateTime: baseAnchorDate.addingTimeInterval(offsetSeconds),
        equipmentConfigurationID: configID,
        waterType: waterType,
        totalWeight: Mass(grams: weightGrams),
        distribution: WeightDistribution(
            ditchable: Mass(grams: weightGrams),
            backplate: Mass(grams: 0),
            trimPockets: Mass(grams: 0)
        ),
        tankGasState: gasState,
        outcome: outcome,
        provenance: provenance,
        isConfirmed: isConfirmed,
        isPinned: isPinned,
        isExcluded: isExcluded
    )
}

@Suite("Weighting anchor selection")
struct AnchorSelectionTests {
    @Test("selects the most recent 3 neutral anchors for exact configuration and water type")
    func latestThreeNeutralRecencyOrdered() {
        let checks = [
            makeCheck(id: 1, offsetSeconds: 10, weightGrams: 12_000),
            makeCheck(id: 2, offsetSeconds: 20, weightGrams: 13_000),
            makeCheck(id: 3, offsetSeconds: 30, weightGrams: 14_000),
            makeCheck(id: 4, offsetSeconds: 40, weightGrams: 15_000),
            makeCheck(id: 5, offsetSeconds: 50, weightGrams: 16_000),
            makeCheck(id: 6, offsetSeconds: 60, weightGrams: 17_000, configID: otherConfigID),
            makeCheck(id: 7, offsetSeconds: 55, weightGrams: 18_000, waterType: .fresh),
        ]
        let selection = WeightAnchorSelector.select(
            from: checks,
            configurationID: anchorConfigID,
            waterType: .salt
        )
        #expect(
            selection.anchorCheckIDs == [
                UUID(uuidString: "00000000-0000-0000-0000-000000000005")!,
                UUID(uuidString: "00000000-0000-0000-0000-000000000004")!,
                UUID(uuidString: "00000000-0000-0000-0000-000000000003")!,
            ])
        #expect(selection.eligibleCount == 5)
        #expect(selection.anchors.map(\.effectiveWeight.grams) == [16_000, 15_000, 14_000])
        #expect(selection.anchors.first?.anchorCheck.totalWeight == Mass(grams: 16_000))
    }

    @Test("pins include an older check; excludes remove even a pinned check")
    func pinAndExclude() {
        let checks = [
            makeCheck(id: 1, offsetSeconds: 10, weightGrams: 12_000, isPinned: true),
            makeCheck(id: 2, offsetSeconds: 20, weightGrams: 13_000),
            makeCheck(id: 3, offsetSeconds: 30, weightGrams: 14_000),
            makeCheck(id: 4, offsetSeconds: 40, weightGrams: 15_000, isExcluded: true),
            makeCheck(id: 5, offsetSeconds: 50, weightGrams: 16_000),
            makeCheck(id: 6, offsetSeconds: 60, weightGrams: 17_000),
            makeCheck(id: 7, offsetSeconds: 70, weightGrams: 18_000, isPinned: true, isExcluded: true),
        ]
        let selection = WeightAnchorSelector.select(
            from: checks,
            configurationID: anchorConfigID,
            waterType: .salt
        )
        // Pinned id 1 + latest two unpinned eligible ids 6 and 5.
        #expect(
            selection.anchorCheckIDs == [
                UUID(uuidString: "00000000-0000-0000-0000-000000000006")!,
                UUID(uuidString: "00000000-0000-0000-0000-000000000005")!,
                UUID(uuidString: "00000000-0000-0000-0000-000000000001")!,
            ])
        #expect(selection.excludedCount == 2)
        #expect(selection.anchors.contains { $0.checkID.uuidString.hasSuffix("000000000001") && $0.isPinned })

        // If all eligible checks are pinned, still keep only the latest 3.
        let pinnedChecks = (1...4).map { index in
            makeCheck(
                id: UInt32(20 + index), offsetSeconds: TimeInterval(index * 10), weightGrams: 14_000, isPinned: true)
        }
        let pinnedSelection = WeightAnchorSelector.select(
            from: pinnedChecks,
            configurationID: anchorConfigID,
            waterType: .salt
        )
        #expect(pinnedSelection.anchors.count == 3)
        #expect(
            pinnedSelection.anchors.map { $0.checkedAt.timeIntervalSince1970 } == [
                baseAnchorDate.timeIntervalSince1970 + 40,
                baseAnchorDate.timeIntervalSince1970 + 30,
                baseAnchorDate.timeIntervalSince1970 + 20,
            ])
    }

    @Test("overweighted, underweighted and unconfirmed legacy checks are never anchors")
    func nonNeutralAndUnconfirmedNeverAnchors() {
        let checks = [
            makeCheck(id: 1, offsetSeconds: 10, weightGrams: 14_000),
            makeCheck(
                id: 2, offsetSeconds: 20, weightGrams: 16_000, outcome: .overweighted(amount: Mass(grams: 2_000))),
            makeCheck(
                id: 3, offsetSeconds: 30, weightGrams: 12_000, outcome: .underweighted(amount: Mass(grams: 1_500))),
            makeCheck(
                id: 4,
                offsetSeconds: 40,
                weightGrams: 13_500,
                provenance: .legacyImported,
                isConfirmed: false
            ),
            makeCheck(
                id: 5,
                offsetSeconds: 50,
                weightGrams: 14_500,
                provenance: .legacyImported,
                isConfirmed: true
            ),
        ]
        let selection = WeightAnchorSelector.select(
            from: checks,
            configurationID: anchorConfigID,
            waterType: .salt
        )
        #expect(selection.eligibleCount == 2)
        #expect(selection.ineligibleOutcomeCount == 2)
        #expect(selection.unconfirmedCount == 1)
        #expect(
            selection.anchorCheckIDs == [
                UUID(uuidString: "00000000-0000-0000-0000-000000000005")!,
                UUID(uuidString: "00000000-0000-0000-0000-000000000001")!,
            ])

        let onlyIneligible = [
            makeCheck(
                id: 10, offsetSeconds: 10, weightGrams: 16_000, outcome: .overweighted(amount: Mass(grams: 2_000))),
            makeCheck(id: 11, offsetSeconds: 20, weightGrams: 13_000, provenance: .legacyImported, isConfirmed: false),
        ]
        let empty = WeightAnchorSelector.select(
            from: onlyIneligible,
            configurationID: anchorConfigID,
            waterType: .salt
        )
        #expect(empty.anchors.isEmpty)
        #expect(empty.eligibleCount == 0)
    }

    @Test("date ties break by UUID ascending; non-matching checks are ignored")
    func dateTieBreak() {
        let sameTime = [
            makeCheck(id: 2, offsetSeconds: 10, weightGrams: 14_000),
            makeCheck(id: 1, offsetSeconds: 10, weightGrams: 15_000),
        ]
        let selection = WeightAnchorSelector.select(
            from: sameTime,
            configurationID: anchorConfigID,
            waterType: .salt
        )
        #expect(
            selection.anchorCheckIDs == [
                UUID(uuidString: "00000000-0000-0000-0000-000000000001")!,
                UUID(uuidString: "00000000-0000-0000-0000-000000000002")!,
            ])
    }

    @Test("per-check totalWeight override takes precedence while original is preserved")
    func checkWeightOverride() {
        let check = makeCheck(id: 1, offsetSeconds: 10, weightGrams: 14_000)
        let unrelated = Override(
            targetID: check.id,
            fieldKey: "notes",
            value: .text("ignored"),
            recordedAt: baseAnchorDate
        )
        let wrongType = Override(
            targetID: check.id,
            fieldKey: WeightAnchorSelector.totalWeightOverrideFieldKey,
            value: .number(Decimal(15)),
            recordedAt: baseAnchorDate
        )
        let early = Override(
            targetID: check.id,
            fieldKey: WeightAnchorSelector.totalWeightOverrideFieldKey,
            value: .mass(Mass(grams: 15_000)),
            recordedAt: baseAnchorDate.addingTimeInterval(1)
        )
        let late = Override(
            targetID: check.id,
            fieldKey: WeightAnchorSelector.totalWeightOverrideFieldKey,
            value: .mass(Mass(grams: 15_500)),
            recordedAt: baseAnchorDate.addingTimeInterval(2)
        )
        let selection = WeightAnchorSelector.select(
            from: [check],
            configurationID: anchorConfigID,
            waterType: .salt,
            overrides: [unrelated, wrongType, late, early]
        )
        let anchor = selection.anchors.first
        #expect(anchor?.originalWeight == Mass(grams: 14_000))
        #expect(anchor?.effectiveWeight == Mass(grams: 15_500))
        #expect(anchor?.appliedOverride == true)
        #expect(check.totalWeight == Mass(grams: 14_000))
    }

    @Test("median handles odd, even and empty anchor sets")
    func median() {
        #expect(WeightMath.median(of: []) == nil)
        #expect(WeightMath.median(of: [Mass(grams: 14_000)]) == Mass(grams: 14_000))
        #expect(
            WeightMath.median(of: [
                Mass(grams: 15_000),
                Mass(grams: 13_000),
                Mass(grams: 14_000),
            ]) == Mass(grams: 14_000))
        #expect(
            WeightMath.median(of: [
                Mass(grams: 13_500),
                Mass(grams: 14_000),
            ]) == Mass(grams: 13_750))
        #expect(
            WeightMath.median(of: [
                Mass(grams: 14_000),
                Mass(grams: 15_000),
            ]) == Mass(grams: 14_500))
    }

    @Test("anchor exposes its id and equal-time Overrides break by UUID")
    func anchorIDAndOverrideTie() {
        let check = makeCheck(id: 30, offsetSeconds: 10, weightGrams: 14_000)
        let first = Override(
            id: UUID(uuidString: "70000000-0000-0000-0000-000000000001")!,
            targetID: check.id,
            fieldKey: WeightAnchorSelector.totalWeightOverrideFieldKey,
            value: .mass(Mass(grams: 15_000)),
            recordedAt: baseAnchorDate
        )
        let second = Override(
            id: UUID(uuidString: "70000000-0000-0000-0000-000000000002")!,
            targetID: check.id,
            fieldKey: WeightAnchorSelector.totalWeightOverrideFieldKey,
            value: .mass(Mass(grams: 16_000)),
            recordedAt: baseAnchorDate
        )
        let selection = WeightAnchorSelector.select(
            from: [check],
            configurationID: anchorConfigID,
            waterType: .salt,
            overrides: [second, first]
        )
        let anchor = selection.anchors[0]
        #expect(anchor.id == check.id)
        #expect(anchor.effectiveWeight == Mass(grams: 16_000))
    }
}
