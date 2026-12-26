import Foundation
import Testing
import GoodDiveDomain

private let carriedDate = Date(timeIntervalSince1970: 1_800_000_000)

private func carriedID(_ suffix: String) -> UUID {
    UUID(uuidString: "00000000-0000-0000-0000-0000000000\(suffix)")!
}

private func kg(_ grams: Int64) -> Mass { Mass(grams: grams) }

@Suite("Weight carried")
struct WeightCarriedTests {
    @Test("a total alone is valid; buckets are optional")
    func totalOnlyIsValid() {
        let carried = WeightCarried(total: kg(8_000))
        #expect(WeightCarriedValidator.issues(for: carried).isEmpty)
        #expect(carried.distribution == nil)
        #expect(carried.note == nil)
    }

    @Test("buckets must sum to the total")
    func bucketsMustSumToTotal() {
        let good = WeightCarried(
            total: kg(8_000),
            distribution: WeightDistribution(
                ditchable: kg(4_000), backplate: kg(2_000), trimPockets: kg(1_500), ankleOther: kg(500)
            )
        )
        #expect(WeightCarriedValidator.issues(for: good).isEmpty)

        let bad = WeightCarried(
            total: kg(8_000),
            distribution: WeightDistribution(
                ditchable: kg(4_000), backplate: kg(2_000), trimPockets: kg(1_000), ankleOther: kg(500)
            )
        )
        #expect(WeightCarriedValidator.issues(for: bad)
            == [.distributionMismatch(total: kg(8_000), distributed: kg(7_500))])
    }

    @Test("computer density maps to Fresh / EN13319 / Salt; anything else is nil")
    func densityMapping() {
        #expect(WaterType(densityKilogramsPerCubicMetre: 1_000) == .fresh)
        #expect(WaterType(densityKilogramsPerCubicMetre: 1_020) == .en13319)
        #expect(WaterType(densityKilogramsPerCubicMetre: 1_030) == .salt)
        #expect(WaterType(densityKilogramsPerCubicMetre: 1_010) == nil)
        #expect(WaterType(densityKilogramsPerCubicMetre: 0) == nil)
    }

    @Test("Weight carried survives Codable and old dive JSON without the field decodes to nil")
    func codableAdditive() throws {
        let dive = Dive(
            id: carriedID("01"),
            createdAt: carriedDate,
            weightCarried: WeightCarried(total: kg(6_500), note: "Steel plate")
        )
        let decoded = try JSONDecoder().decode(Dive.self, from: JSONEncoder().encode(dive))
        #expect(decoded == dive)

        var object = try #require(
            JSONSerialization.jsonObject(with: JSONEncoder().encode(Dive(id: carriedID("02"), createdAt: carriedDate)))
                as? [String: Any]
        )
        object.removeValue(forKey: "weightCarried")
        let legacy = try JSONDecoder().decode(Dive.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(legacy.weightCarried == nil)
    }

    @Test("merge inherits the earliest dive's Weight carried; unmerge restores each dive's own")
    func mergeAndUnmerge() {
        let early = Dive(
            id: carriedID("01"), createdAt: carriedDate, startTime: carriedDate,
            weightCarried: WeightCarried(total: kg(8_000))
        )
        let late = Dive(
            id: carriedID("02"), createdAt: carriedDate, startTime: carriedDate.addingTimeInterval(100),
            weightCarried: WeightCarried(total: kg(10_000))
        )
        let plan = DiveMetadataInheritance.planMerge(of: [late, early])
        #expect(plan?.mergedMetadata.weightCarried == WeightCarried(total: kg(8_000)))

        let restored = DiveMetadataInheritance.restoreUnmerged([early, late], plan: plan!)
        #expect(restored.map(\.weightCarried) == [early.weightCarried, late.weightCarried])

        let blankEarly = Dive(id: carriedID("03"), createdAt: carriedDate, startTime: carriedDate)
        #expect(
            DiveMetadataInheritance.mergedMetadata(from: [blankEarly, late]).weightCarried
                == late.weightCarried
        )
    }

    @Test("split halves inherit Weight carried and unsplit restores the original's own")
    func splitAndUnsplit() {
        let original = Dive(
            id: carriedID("01"), createdAt: carriedDate,
            weightCarried: WeightCarried(total: kg(8_000), note: "n")
        )
        let plan = DiveMetadataInheritance.planSplit(of: original)
        #expect(plan.inheritedMetadata.weightCarried == original.weightCarried)

        var edited = original
        edited.weightCarried = WeightCarried(total: kg(1_000))
        #expect(DiveMetadataInheritance.restoreUnsplit(edited, plan: plan).weightCarried == original.weightCarried)
    }
}
