import Foundation
import Testing
import GoodDiveDomain

@Suite("Planning SCR and recent-dive aggregation")
struct RecentDiveAggregationTests {
    private func entry(
        _ index: Int,
        scr: Decimal,
        unitSystem: UnitSystem = .metric,
        durationSeconds: Int? = 1_800,
        cylinderSetID: UUID? = nil,
        excluded: Bool = false
    ) -> RecentDiveSCR {
        RecentDiveSCR(
            diveID: UUID(uuidString: String(format: "%08x-0000-4000-8000-000000000000", index))!,
            occurredAt: LocalDateTime(wallClockSeconds: TimeInterval(index * 86_400)),
            scr: SCR(value: scr, unitSystem: unitSystem),
            duration: durationSeconds.map { DeviceDuration(seconds: $0) },
            unitSystem: unitSystem,
            cylinderSetID: cylinderSetID ?? UUID(
                uuidString: String(format: "%08x-1111-4111-8111-111111111111", index))!,
            isExcluded: excluded
        )
    }

    @Test("default Planning SCR uses the pinned system's GUE constant")
    func defaultPlanningSCR() {
        let metric = PlanningSCRBuilder.gueDefault(unitSystem: .metric)
        let imperial = PlanningSCRBuilder.gueDefault(unitSystem: .imperial)
        #expect(metric.origin == .gueDefault)
        #expect(metric.scr.value == Decimal(20))
        #expect(metric.scr.unitSystem == .metric)
        #expect(imperial.origin == .gueDefault)
        #expect(imperial.scr.value == Decimal(string: "0.75")!)
        #expect(imperial.scr.unitSystem == .imperial)
    }

    @Test("75th percentile of the last 10 qualifying dives, with no cylinder-set filter")
    func seventyFifthPercentileLastTen() {
        var entries: [RecentDiveSCR] = []
        // 12 valid dives: values 11...22 on days 1...12, each with a distinct
        // cylinder-set id and a different unit configuration.
        for index in 1...12 {
            entries.append(entry(index, scr: Decimal(10 + index)))
        }
        let result = PlanningSCRBuilder.recentDiveAggregate(
            entries: entries,
            unitSystem: .metric
        )
        // Last 10 are values 13...22 (days 3...12). Linear 75th percentile
        // position = 0.75 * 9 = 6.75 between 19 and 20 -> 19.75.
        #expect(result.planningSCR.origin == .recentDiveAggregate)
        #expect(result.method == .percentile75)
        #expect(result.planningSCR.scr.value == Decimal(string: "19.75")!)
        #expect(result.contributingDiveIDs.count == 10)
        #expect(result.contributingDiveIDs.first == entries[11].diveID)
        #expect(result.contributingDiveIDs.last == entries[2].diveID)
        #expect(result.candidatePoolDiveIDs.count == 12)
    }

    @Test("mean and median aggregations are selectable")
    func meanAndMedianSelectable() {
        let values: [Decimal] = [30, 12, 13, 14, 15, 16, 17, 18, 19, 20]
        let entries = values.enumerated().map { offset, value in
            entry(offset + 1, scr: value)
        }
        let mean = PlanningSCRBuilder.recentDiveAggregate(
            entries: entries,
            unitSystem: .metric,
            method: .mean
        )
        let median = PlanningSCRBuilder.recentDiveAggregate(
            entries: entries,
            unitSystem: .metric,
            method: .median
        )
        let percentile = PlanningSCRBuilder.recentDiveAggregate(
            entries: entries,
            unitSystem: .metric
        )
        #expect(mean.planningSCR.scr.value == Decimal(string: "17.4")!)
        #expect(mean.method == .mean)
        #expect(median.planningSCR.scr.value == Decimal(string: "16.5")!)
        #expect(median.method == .median)
        #expect(percentile.planningSCR.scr.value == Decimal(string: "18.75")!)
    }

    @Test("per-dive exclusion is the only pool filter, regardless of duration")
    func includeExcludeAndShortDurations() {
        var entries: [RecentDiveSCR] = []
        // Newest dive is explicitly excluded; the next has a short duration;
        // then 10 normal dives; then the newest with no duration at all.
        entries.append(entry(20, scr: Decimal(99), excluded: true))
        entries.append(entry(19, scr: Decimal(98), durationSeconds: 120))
        for index in 1...10 {
            entries.append(entry(index, scr: Decimal(10 + index)))
        }
        entries.append(entry(21, scr: Decimal(17), durationSeconds: nil))

        let result = PlanningSCRBuilder.recentDiveAggregate(
            entries: entries,
            unitSystem: .metric
        )
        #expect(result.contributingDiveIDs.count == 10)
        #expect(result.contributingDiveIDs.first == entries[12].diveID)
        #expect(!result.contributingDiveIDs.contains(entries[0].diveID))
        #expect(result.contributingDiveIDs.contains(entries[1].diveID))
        #expect(result.excludedDiveIDs == [entries[0].diveID])
        // Last 10 values are 17, 98, 20, 19, 18, 17, 16, 15, 14, 13 -> sorted
        // 13, 14, 15, 16, 17, 17, 18, 19, 20, 98. 75th percentile position
        // 6.75 between 18 and 19 -> 18.75.
        #expect(result.planningSCR.scr.value == Decimal(string: "18.75")!)
    }

    @Test("dives pinned to the other unit system never contribute or convert")
    func unitPinningFiltersOtherSystem() {
        let entries = [
            entry(1, scr: Decimal(100), unitSystem: .imperial),
            entry(2, scr: Decimal(16), unitSystem: .metric),
            entry(3, scr: Decimal(18), unitSystem: .metric),
        ]
        let metric = PlanningSCRBuilder.recentDiveAggregate(
            entries: entries,
            unitSystem: .metric,
            method: .mean
        )
        #expect(metric.planningSCR.scr.value == Decimal(17))
        #expect(metric.planningSCR.scr.unitSystem == .metric)
        #expect(metric.contributingDiveIDs.count == 2)

        let imperial = PlanningSCRBuilder.recentDiveAggregate(
            entries: entries,
            unitSystem: .imperial,
            method: .mean
        )
        #expect(imperial.planningSCR.scr.value == Decimal(100))
        #expect(imperial.planningSCR.scr.unitSystem == .imperial)

        let empty = PlanningSCRBuilder.recentDiveAggregate(
            entries: [],
            unitSystem: .metric
        )
        #expect(empty.planningSCR.origin == .gueDefault)
        #expect(empty.planningSCR.scr.value == Decimal(20))
        #expect(empty.contributingDiveIDs.isEmpty)
    }

    @Test("single-dive and exact-rank percentiles, odd medians and equal-date ordering")
    func percentileAndMedianEdgeCases() {
        let single = PlanningSCRBuilder.recentDiveAggregate(
            entries: [entry(1, scr: Decimal(17))],
            unitSystem: .metric
        )
        #expect(single.planningSCR.scr.value == Decimal(17))

        let five = (1...5).map { entry($0, scr: Decimal($0 * 10)) }
        let exactRank = PlanningSCRBuilder.recentDiveAggregate(entries: five, unitSystem: .metric)
        #expect(exactRank.planningSCR.scr.value == Decimal(40))

        let oddMedian = PlanningSCRBuilder.recentDiveAggregate(
            entries: [
                entry(1, scr: Decimal(30)),
                entry(2, scr: Decimal(10)),
                entry(3, scr: Decimal(20)),
            ],
            unitSystem: .metric,
            method: .median
        )
        #expect(oddMedian.planningSCR.scr.value == Decimal(20))

        let sameDate = LocalDateTime(wallClockSeconds: 10_000)
        let first = RecentDiveSCR(
            diveID: UUID(uuidString: "00000002-0000-4000-8000-000000000000")!,
            occurredAt: sameDate,
            scr: SCR(value: Decimal(20), unitSystem: .metric),
            duration: DeviceDuration(seconds: 600),
            unitSystem: .metric
        )
        let second = RecentDiveSCR(
            diveID: UUID(uuidString: "00000001-0000-4000-8000-000000000000")!,
            occurredAt: sameDate,
            scr: SCR(value: Decimal(10), unitSystem: .metric),
            duration: DeviceDuration(seconds: 600),
            unitSystem: .metric
        )
        let tied = PlanningSCRBuilder.recentDiveAggregate(entries: [first, second], unitSystem: .metric)
        #expect(tied.contributingDiveIDs == [second.diveID, first.diveID])
    }

    @Test("Planning SCR override helper and override passed to the aggregator")
    func overrideHelpers() {
        let scr = SCR(value: Decimal(string: "22.5")!, unitSystem: .metric)
        let planning = PlanningSCRBuilder.override(scr)
        #expect(planning.origin == .override)
        #expect(planning.scr == scr)

        let result = PlanningSCRBuilder.recentDiveAggregate(
            entries: [entry(1, scr: Decimal(16))],
            unitSystem: .metric,
            override: scr
        )
        #expect(result.planningSCR.origin == .override)
        #expect(result.planningSCR.scr == scr)
        #expect(result.aggregateValue == scr)
        #expect(result.contributingDiveIDs.isEmpty)
        #expect(result.method == nil)
    }

    @Test("plan evaluation accepts an explicit max depth and an empty-segment fallback")
    func explicitAndFallbackDepth() {
        let d12 = CylinderPresetCatalog.cylinderSet(preset: .twelveLitre, count: .doubles)
        let plan = GasPlan(
            createdAt: Date(timeIntervalSince1970: 0),
            unitSystem: .metric,
            cylinderSet: d12,
            planningSCR: PlanningSCRBuilder.gueDefault(unitSystem: .metric),
            gasRule: .allUsable
        )
        let explicit = GasPlanCalculator.apply(
            to: plan,
            maxDepth: UnitConversion.depth(Decimal(30), in: .metres)
        )
        #expect(explicit.maxDepth == Depth(millimetres: 30_000))
        #expect(explicit.minimumGas.pressureNative == 50)

        let fallback = GasPlanCalculator.apply(to: plan)
        #expect(fallback.maxDepth == Depth(millimetres: 0))
        #expect(fallback.minimumGas.pressureNative == 40)
        #expect(fallback.minimumGas.floorApplied)
    }

    @Test("a plan stays pinned to its unit system and uses that system's constants")
    func planUnitSystemPinning() {
        let cylinder = CylinderPresetCatalog.cylinderSet(preset: .twelveLitre, count: .doubles)
        let depth = UnitConversion.depth(Decimal(6), in: .metres)
        let segment = [GasPlanSegment(maxDepth: depth)]

        let metricPlan = GasPlan(
            createdAt: Date(timeIntervalSince1970: 0),
            unitSystem: .metric,
            cylinderSet: cylinder,
            planningSCR: PlanningSCRBuilder.gueDefault(unitSystem: .metric),
            gasRule: .allUsable,
            segments: segment
        )
        let imperialPlan = GasPlan(
            createdAt: Date(timeIntervalSince1970: 0),
            unitSystem: .imperial,
            cylinderSet: cylinder,
            planningSCR: PlanningSCRBuilder.gueDefault(unitSystem: .imperial),
            gasRule: .allUsable,
            segments: segment
        )

        let metricResult = GasPlanCalculator.apply(to: metricPlan)
        let imperialResult = GasPlanCalculator.apply(to: imperialPlan)
        #expect(metricResult.plan.unitSystem == .metric)
        #expect(metricResult.minimumGas.unitSystem == .metric)
        #expect(metricResult.minimumGas.pressureNative == 40)
        #expect(imperialResult.plan.unitSystem == .imperial)
        #expect(imperialResult.minimumGas.unitSystem == .imperial)
        #expect(imperialResult.minimumGas.pressureNative == 500)
        #expect(metricPlan.unitSystem == .metric)
        #expect(imperialPlan.unitSystem == .imperial)
    }

    @Test("an Override replaces the Planning SCR and travels with the plan")
    func overrideTravelsWithPlan() {
        let override = PlanningSCRBuilder.override(value: Decimal(25), unitSystem: .metric)
        #expect(override.origin == .override)
        #expect(override.scr.value == Decimal(25))

        let plan = GasPlan(
            createdAt: Date(timeIntervalSince1970: 0),
            unitSystem: .metric,
            cylinderSet: CylinderPresetCatalog.cylinderSet(preset: .twelveLitre, count: .doubles),
            planningSCR: override,
            gasRule: .thirds,
            segments: [
                GasPlanSegment(maxDepth: UnitConversion.depth(Decimal(30), in: .metres))
            ]
        )
        let evaluation = GasPlanCalculator.apply(to: plan)
        #expect(evaluation.plan.planningSCR.origin == .override)
        #expect(evaluation.plan.planningSCR.scr.value == Decimal(25))
        // C = 2 x 25 = 50 L/min; A = 2.5; T = 11 -> 1375 L / 24 L = 57.3 bar -> 60 bar.
        #expect(evaluation.minimumGas.pressureNative == 60)
        #expect(evaluation.plan.minimumGas?.pressure == Pressure(millibars: 60_000))
        #expect(evaluation.plan.usableGas?.pressure == Pressure(millibars: 140_000))
        #expect(evaluation.plan.turnPressures.count == 3)
        #expect(
            evaluation.plan.turnPressures.first { $0.gasRule == .thirds }?.pressure
                == Pressure(millibars: 160_000)
        )
    }

    @Test("a recent-dive aggregate feeds the plan when no Override is set")
    func aggregateFeedsPlan() {
        let entries = [
            entry(1, scr: Decimal(16)),
            entry(2, scr: Decimal(18)),
            entry(3, scr: Decimal(20)),
            entry(4, scr: Decimal(22)),
        ]
        let aggregate = PlanningSCRBuilder.recentDiveAggregate(
            entries: entries,
            unitSystem: .metric,
            method: .mean
        )
        let plan = GasPlan(
            createdAt: Date(timeIntervalSince1970: 0),
            unitSystem: .metric,
            cylinderSet: CylinderPresetCatalog.cylinderSet(preset: .twelveLitre, count: .doubles),
            planningSCR: aggregate.planningSCR,
            gasRule: .allUsable,
            segments: [
                GasPlanSegment(maxDepth: UnitConversion.depth(Decimal(30), in: .metres))
            ]
        )
        let evaluation = GasPlanCalculator.apply(to: plan)
        #expect(evaluation.plan.planningSCR.origin == .recentDiveAggregate)
        #expect(evaluation.plan.planningSCR.scr.value == Decimal(19))
        // C = 38 L/min; A = 2.5; T = 11 -> 1045 L / 24 = 43.54 bar -> 50 bar.
        #expect(evaluation.minimumGas.pressureNative == 50)
    }

    @Test(
        "full-precision SCRs (non-terminating quotients) aggregate without overflowing",
        arguments: PlanningSCRAggregationMethod.allCases)
    func fullPrecisionSCRsAggregate(method: PlanningSCRAggregationMethod) throws {
        // Dive SCRs are Decimal quotients carrying ~38 significant digits.
        let third = Decimal(20) / Decimal(3)
        let seventh = Decimal(50) / Decimal(7)
        let ninth = Decimal(1) / Decimal(9)
        let entries = [third, seventh, ninth, Decimal(string: "0.5")!].enumerated().map {
            entry($0.offset, scr: $0.element)
        }

        let result = PlanningSCRBuilder.recentDiveAggregate(entries: entries, unitSystem: .metric, method: method)
        let value = try #require(result.aggregateValue?.value)
        #expect(value >= ninth && value <= seventh)
    }
}
