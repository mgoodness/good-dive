import Foundation
import GoodDiveDomain
import Observation

/// Validation failures for the Gas supply cylinder editor dialog
/// (SPEC §2.2, §5.2).
enum GasSupplyEditorValidationIssue: String, Hashable, Sendable, CaseIterable {
    case missingWaterCapacity
    case invalidWaterCapacity
    case nonPositiveWaterCapacity
    case missingRatedPressure
    case invalidRatedPressure
    case nonPositiveRatedPressure

    var message: String {
        switch self {
        case .missingWaterCapacity:
            return "Water capacity is required."
        case .invalidWaterCapacity:
            return "Water capacity must be a number."
        case .nonPositiveWaterCapacity:
            return "Water capacity must be greater than zero."
        case .missingRatedPressure:
            return "Rated pressure is required."
        case .invalidRatedPressure:
            return "Rated pressure must be a number."
        case .nonPositiveRatedPressure:
            return "Rated pressure must be greater than zero."
        }
    }
}

/// `@MainActor` form state for the Gas supply cylinder editor dialog
/// (SPEC §2.2, §5.2). Capacity and pressure are validated as positive
/// numbers before saving so invalid input never fails silently.
@MainActor
@Observable
final class GasSupplyEditorFormModel {
    let id: UUID
    var name: String
    var preset: CylinderPreset
    var count: CylinderCount
    var waterCapacityText: String
    var ratedPressureText: String

    init(draft: DiveGasSupplyDraft) {
        id = draft.id
        name = draft.name
        preset = draft.preset
        count = draft.count
        waterCapacityText = draft.waterCapacityText
        ratedPressureText = draft.ratedPressureText
    }

    var validationIssues: [GasSupplyEditorValidationIssue] {
        var issues: [GasSupplyEditorValidationIssue] = []
        if let capacityIssue {
            issues.append(capacityIssue)
        }
        if let pressureIssue {
            issues.append(pressureIssue)
        }
        return issues
    }

    var isValid: Bool {
        validationIssues.isEmpty
    }

    var canSave: Bool {
        isValid
    }

    var waterCapacityValidationMessage: String? {
        capacityIssue?.message
    }

    var ratedPressureValidationMessage: String? {
        pressureIssue?.message
    }

    /// Trimmed, validated draft; nil while any validation issue remains.
    func makeDraft() -> DiveGasSupplyDraft? {
        guard isValid else { return nil }
        return DiveGasSupplyDraft(
            id: id,
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            preset: preset,
            waterCapacityText: waterCapacityText.trimmingCharacters(in: .whitespacesAndNewlines),
            ratedPressureText: ratedPressureText.trimmingCharacters(in: .whitespacesAndNewlines),
            count: count
        )
    }

    private var capacityIssue: GasSupplyEditorValidationIssue? {
        Self.issue(
            for: waterCapacityText,
            missing: .missingWaterCapacity,
            invalid: .invalidWaterCapacity,
            nonPositive: .nonPositiveWaterCapacity
        )
    }

    private var pressureIssue: GasSupplyEditorValidationIssue? {
        Self.issue(
            for: ratedPressureText,
            missing: .missingRatedPressure,
            invalid: .invalidRatedPressure,
            nonPositive: .nonPositiveRatedPressure
        )
    }

    private static func issue(
        for text: String,
        missing: GasSupplyEditorValidationIssue,
        invalid: GasSupplyEditorValidationIssue,
        nonPositive: GasSupplyEditorValidationIssue
    ) -> GasSupplyEditorValidationIssue? {
        let normalized = text
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: ".")
        guard !normalized.isEmpty else { return missing }
        let pattern = #"^[+-]?(?:[0-9]+(?:\.[0-9]*)?|\.[0-9]+)$"#
        guard normalized.range(of: pattern, options: .regularExpression) != nil,
            let value = Decimal(string: normalized, locale: Locale(identifier: "en_US_POSIX"))
        else {
            return invalid
        }
        return value > 0 ? nil : nonPositive
    }
}
