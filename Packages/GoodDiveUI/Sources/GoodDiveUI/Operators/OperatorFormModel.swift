import Foundation
import GoodDiveDomain
import Observation

/// Inline validation issues for the Operator editor dialog.
public enum OperatorFormIssue: String, Hashable, Sendable {
    case missingName

    public var message: String {
        switch self {
        case .missingName:
            return "Operator name is required."
        }
    }
}

/// Normalised Operator field values produced by `OperatorFormModel.makeDraft()`.
///
/// `name` is trimmed and required; `location` and `notes` are trimmed and
/// folded to `nil` when blank - the same metadata rules `MetadataService`
/// applies, so the dialog's inline validation and the domain validation agree.
/// `type` stays optional: an operator whose type is unknown is still valid.
public struct OperatorDraft: Equatable, Sendable {
    public var name: String
    public var type: OperatorType?
    public var location: String?
    public var notes: String?

    public init(
        name: String,
        type: OperatorType? = nil,
        location: String? = nil,
        notes: String? = nil
    ) {
        self.name = name
        self.type = type
        self.location = location
        self.notes = notes
    }
}

/// `@MainActor` editor state for one Operator record (SPEC §2.4, §6.2).
///
/// Mirrors `PersonFormModel`: editable fields, a `revision` that advances on
/// every edit (so a stale save failure clears), inline validation messages,
/// and a `makeDraft()` that returns nil while invalid.
@MainActor
@Observable
public final class OperatorFormModel {
    /// The Operator being edited, or nil when creating a new one.
    @ObservationIgnored public let editingID: UUID?
    /// Creation date preserved across an edit so rename/edits never re-stamp it.
    @ObservationIgnored public let editingCreatedAt: Date

    /// Bumped on every editable field change so the sheet can clear a previous
    /// save failure without mirroring the form in a separate snapshot type.
    public private(set) var revision: Int = 0

    public var name: String = "" { didSet { revision &+= 1 } }
    public var type: OperatorType? { didSet { revision &+= 1 } }
    public var location: String = "" { didSet { revision &+= 1 } }
    public var notes: String = "" { didSet { revision &+= 1 } }

    public init(operatorRecord: Operator? = nil, now: Date = Date()) {
        if let operatorRecord {
            editingID = operatorRecord.id
            editingCreatedAt = operatorRecord.createdAt
            name = operatorRecord.name
            type = operatorRecord.type
            location = operatorRecord.location ?? ""
            notes = operatorRecord.notes ?? ""
        } else {
            editingID = nil
            editingCreatedAt = now
        }
    }

    /// Name as it will be saved: trimmed of surrounding whitespace.
    public var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Inline message for the name field, or nil when the name is present.
    public var nameValidationMessage: String? {
        trimmedName.isEmpty ? OperatorFormIssue.missingName.message : nil
    }

    public var validationIssues: [OperatorFormIssue] {
        trimmedName.isEmpty ? [.missingName] : []
    }

    public var isValid: Bool {
        validationIssues.isEmpty
    }

    /// Normalised field values, or nil while the form is invalid.
    public func makeDraft() -> OperatorDraft? {
        guard isValid else { return nil }
        return OperatorDraft(
            name: trimmedName,
            type: type,
            location: MetadataRules.optionalText(location),
            notes: MetadataRules.optionalText(notes)
        )
    }
}
