import Foundation
import Testing
import GoodDiveDomain

@Suite("Weighting rounding and storage")
struct RoundingTests {
    @Test("display rounding uses 0.5 kg metric and 1 lb imperial increments")
    func displayRoundingIncrements() {
        #expect(WeightRounding.increment(for: .metric) == Decimal(string: "0.5"))
        #expect(WeightRounding.increment(for: .imperial) == Decimal(1))

        let mass = Mass(grams: 14_300)
        #expect(WeightRounding.displayWeight(mass, in: .metric) == Decimal(string: "14.5"))
        #expect(WeightRounding.displayWeight(mass, in: .imperial) == Decimal(32))

        let exactMetric = Mass(grams: 14_000)
        #expect(WeightRounding.displayWeight(exactMetric, in: .metric) == Decimal(14))
        #expect(WeightRounding.displayWeight(exactMetric, in: .imperial) == Decimal(31))

        #expect(WeightRounding.roundedWeight(mass, in: .metric) == Mass(grams: 14_500))
        #expect(WeightRounding.roundedWeight(mass, in: .imperial) == Mass(grams: 14_515))
    }

    @Test("unit switching never mutates canonical stored mass")
    func noDriftOnUnitSwitch() {
        let stored = Mass(grams: 14_300)
        let metric = WeightRounding.displayWeight(stored, in: .metric)
        let imperial = WeightRounding.displayWeight(stored, in: .imperial)
        #expect(stored == Mass(grams: 14_300))
        #expect(stored.grams == 14_300)
        #expect(metric == Decimal(string: "14.5"))
        #expect(imperial == Decimal(32))

        // Switching display preference twice returns the same display values.
        #expect(WeightRounding.displayWeight(stored, in: .metric) == metric)
        #expect(WeightRounding.displayWeight(stored, in: .imperial) == imperial)
    }

    @Test("disagreement threshold is one rounding increment in the active unit system")
    func disagreementThreshold() {
        #expect(WeightRounding.exceedsOneIncrement(spread: Mass(grams: 500), unitSystem: .metric) == false)
        #expect(WeightRounding.exceedsOneIncrement(spread: Mass(grams: 501), unitSystem: .metric))
        #expect(WeightRounding.exceedsOneIncrement(spread: Mass(grams: 453), unitSystem: .imperial) == false)
        #expect(WeightRounding.exceedsOneIncrement(spread: Mass(grams: 454), unitSystem: .imperial))
    }
}
