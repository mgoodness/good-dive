import Foundation
import GoodDiveDomain
import Observation

/// Inline validation issues for the Person editor dialog.
public enum PersonFormIssue: String, Hashable, Sendable {
    case missingName

    public var message: String {
        switch self {
        case .missingName:
            return "Person name is required."
        }
    }
}

/// Normalised Person field values produced by `PersonFormModel.makeDraft()`.
///
/// `name` is trimmed and required; `notes` is trimmed and folded to `nil` when
/// blank — the same metadata rules `MetadataService` applies, so the dialog's
/// inline validation and the domain validation agree.
public struct PersonDraft: Equatable, Sendable {
    public var name: String
    public var notes: String?

    public init(name: String, notes: String? = nil) {
        self.name = name
        self.notes = notes
    }
}

/// `@MainActor` editor state for one Person record (SPEC §2.4, §6.2).
///
/// Mirrors `EquipmentConfigurationFormModel`: editable fields, a `revision`
/// that advances on every edit (so a stale save failure clears), inline
/// validation messages, and a `makeDraft()` that returns nil while invalid.
@MainActor
@Observable
public final class PersonFormModel {
    /// The Person being edited, or nil when creating a new one.
    @ObservationIgnored public let editingID: UUID?
    /// Creation date preserved across an edit so rename/notes never re-stamp it.
    @ObservationIgnored public let editingCreatedAt: Date

    /// Bumped on every editable field change so the sheet can clear a previous
    /// save failure without mirroring the form in a separate snapshot type.
    public private(set) var revision: Int = 0

    public var name: String = "" { didSet { revision &+= 1 } }
    public var notes: String = "" { didSet { revision &+= 1 } }

    public init(person: Person? = nil, now: Date = Date()) {
        if let person {
            editingID = person.id
            editingCreatedAt = person.createdAt
            name = person.name
            notes = person.notes ?? ""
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
        trimmedName.isEmpty ? PersonFormIssue.missingName.message : nil
    }

    public var validationIssues: [PersonFormIssue] {
        trimmedName.isEmpty ? [.missingName] : []
    }

    public var isValid: Bool {
        validationIssues.isEmpty
    }

    /// Normalised field values, or nil while the form is invalid.
    public func makeDraft() -> PersonDraft? {
        guard isValid else { return nil }
        return PersonDraft(name: trimmedName, notes: MetadataRules.optionalText(notes))
    }
}
