import Foundation

/// The total weight a diver carried on a Dive, with optional distribution and
/// note (GLOSSARY: Weight carried). Good Dive-owned logbook metadata (ADR-0007)
/// and deliberately not a Weight check: no outcome, gas state or Equipment
/// configuration. Mass is canonical grams (ADR-0009).
public struct WeightCarried: Hashable, Sendable, Codable {
    public var total: Mass
    /// When present the four buckets sum to `total`.
    public var distribution: WeightDistribution?
    public var note: String?

    public init(total: Mass, distribution: WeightDistribution? = nil, note: String? = nil) {
        self.total = total
        self.distribution = distribution
        self.note = note
    }
}

/// Validation issues for Weight carried (SPEC §2.4).
public enum WeightCarriedValidationIssue: Hashable, Sendable {
    case distributionMismatch(total: Mass, distributed: Mass)
}

public enum WeightCarriedValidator {
    public static func issues(for carried: WeightCarried) -> [WeightCarriedValidationIssue] {
        guard let distribution = carried.distribution, distribution.total != carried.total else {
            return []
        }
        return [.distributionMismatch(total: carried.total, distributed: distribution.total)]
    }
}
