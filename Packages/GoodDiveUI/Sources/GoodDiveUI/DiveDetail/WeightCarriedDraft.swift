import Foundation
import GoodDiveDomain

/// Weight carried inputs of the logbook draft, in the draft's input unit
/// (GLOSSARY: Weight carried). Adding a distribution bucket touches this type
/// and its consumers in the model, not each call site separately.
struct WeightCarriedDraft: Hashable, Sendable {
    var total: String = ""
    var ditchable: String = ""
    var backplate: String = ""
    var trimPockets: String = ""
    var ankleOther: String = ""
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
            ditchable = DiveDisplayFormat.weightCarriedValue(distribution.ditchable, in: unit)
            backplate = DiveDisplayFormat.weightCarriedValue(distribution.backplate, in: unit)
            trimPockets = DiveDisplayFormat.weightCarriedValue(distribution.trimPockets, in: unit)
            ankleOther = DiveDisplayFormat.weightCarriedValue(distribution.ankleOther, in: unit)
        }
    }

    /// Bucket texts in `WeightDistribution` order, paired with their baselines.
    var buckets: [(text: String, baseline: Mass?)] {
        let stored = baseline?.distribution
        return [
            (ditchable, stored?.ditchable),
            (backplate, stored?.backplate),
            (trimPockets, stored?.trimPockets),
            (ankleOther, stored?.ankleOther),
        ]
    }
}

extension DiveDisplayFormat {
    /// Distribution and note line under the Weight carried total, or nil when
    /// there is neither.
    static func weightCarriedDetail(_ carried: WeightCarried, in unitSystem: UnitSystem) -> String? {
        var parts: [String] = []
        if let distribution = carried.distribution {
            let buckets: [(name: String, mass: Mass)] = [
                ("Ditchable", distribution.ditchable),
                ("Backplate", distribution.backplate),
                ("Trim", distribution.trimPockets),
                ("Ankle/other", distribution.ankleOther),
            ]
            parts.append(
                buckets
                    .map { "\($0.name) \(weightCarried($0.mass, in: unitSystem))" }
                    .joined(separator: " · ")
            )
        }
        if let note = carried.note?.trimmingCharacters(in: .whitespacesAndNewlines), !note.isEmpty {
            parts.append(note)
        }
        return parts.isEmpty ? nil : parts.joined(separator: " — ")
    }
}
