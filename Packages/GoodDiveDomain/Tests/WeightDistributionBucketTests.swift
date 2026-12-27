import Foundation
import Testing
import GoodDiveDomain

@Suite("Weight distribution buckets")
struct WeightDistributionBucketTests {
    @Test("buckets keep display order")
    func order() {
        #expect(WeightDistribution.Bucket.allCases == [.ditchable, .backplate, .trimPockets, .ankleOther])
    }

    @Test("init(masses:) and subscript agree with the stored properties")
    func initAndSubscript() {
        let grams: [WeightDistribution.Bucket: Int64] = [
            .ditchable: 4_000, .backplate: 2_500, .trimPockets: 1_500, .ankleOther: 500,
        ]
        let distribution = WeightDistribution { Mass(grams: grams[$0]!) }
        #expect(distribution.ditchable == Mass(grams: 4_000))
        #expect(distribution.backplate == Mass(grams: 2_500))
        #expect(distribution.trimPockets == Mass(grams: 1_500))
        #expect(distribution.ankleOther == Mass(grams: 500))
        for bucket in WeightDistribution.Bucket.allCases {
            #expect(distribution[bucket] == Mass(grams: grams[bucket]!))
        }
        #expect(distribution.total == Mass(grams: 8_500))
    }
}
