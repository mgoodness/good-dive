import Foundation

/// Validation issues for Weight checks (SPEC §2.3).
public enum WeightCheckValidationIssue: Hashable, Sendable, Codable {
    case distributionMismatch(total: Mass, distributed: Mass)
    case multipleChecksLinkedToDive(diveID: UUID)
}

/// Pure validation of Weight check invariants: distribution buckets sum to
/// total weight, and a dive links at most one Weight check.
public enum WeightCheckValidator {
    public static func issues(for check: WeightCheck) -> [WeightCheckValidationIssue] {
        let distributed = check.distribution.total
        guard distributed != check.totalWeight else { return [] }
        return [.distributionMismatch(total: check.totalWeight, distributed: distributed)]
    }

    public static func isValid(_ check: WeightCheck) -> Bool {
        issues(for: check).isEmpty
    }

    /// Dive IDs referenced by more than one Weight check, sorted for
    /// deterministic output.
    public static func duplicateLinkedDiveIDs(in checks: [WeightCheck]) -> [UUID] {
        var counts: [UUID: Int] = [:]
        for check in checks {
            guard let diveID = check.linkedDiveID else { continue }
            counts[diveID, default: 0] += 1
        }
        return
            counts
            .filter { $0.value > 1 }
            .map(\.key)
            .sorted { $0.uuidString < $1.uuidString }
    }

    public static func issues(in checks: [WeightCheck]) -> [WeightCheckValidationIssue] {
        var result: [WeightCheckValidationIssue] = []
        for check in checks {
            result.append(contentsOf: issues(for: check))
        }
        for diveID in duplicateLinkedDiveIDs(in: checks) {
            result.append(.multipleChecksLinkedToDive(diveID: diveID))
        }
        return result
    }
}
