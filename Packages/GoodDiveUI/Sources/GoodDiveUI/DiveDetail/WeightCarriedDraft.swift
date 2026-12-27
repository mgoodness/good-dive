import Foundation
import GoodDiveDomain

/// Weight carried inputs of the logbook draft, in the draft's input unit
/// (GLOSSARY: Weight carried). Adding a distribution bucket touches this type
/// and its consumers in the model, not each call site separately.
struct WeightCarriedDraft: Hashable, Sendable {
    var total: String = ""
    /// Input text per Distribution bucket; a missing key reads as empty.
    var bucketTexts: [WeightDistribution.Bucket: String] = [:]
    var note: String = ""
    /// The stored value the draft was prefilled from; unchanged text keeps its
    /// canonical grams so display rounding never rewrites stored values.
    var baseline: WeightCarried?

    init() {}

    /// Prefills from a stored value, expressed in `unit`.
    init(prefilling carried: WeightCarried?, in unit: UnitSystem) {
        baseline = carried
        guard let carried else { return }
        total = DiveDisplayFormat.weightCarriedValue(carried.total, in: unit)
        note = carried.note ?? ""
        if let distribution = carried.distribution {
            for bucket in WeightDistribution.Bucket.allCases {
                bucketTexts[bucket] = DiveDisplayFormat.weightCarriedValue(distribution[bucket], in: unit)
            }
        }
    }

    /// Bucket texts in `Bucket.allCases` order, paired with their baselines.
    var buckets: [(bucket: WeightDistribution.Bucket, text: String, baseline: Mass?)] {
        let stored = baseline?.distribution
        return WeightDistribution.Bucket.allCases.map { bucket in
            (bucket, bucketTexts[bucket] ?? "", stored?[bucket])
        }
    }
}
