import Foundation
import GoodDiveDomain
import Observation

/// Inline validation issues for the Trip editor dialog.
public enum TripFormIssue: String, Hashable, Sendable {
    case missingName
    case endBeforeStart

    public var message: String {
        switch self {
        case .missingName:
            return "Trip name is required."
        case .endBeforeStart:
            return "End date must not be before the start date."
        }
    }
}

/// Normalised Trip field values produced by `TripFormModel.makeDraft()`.
///
/// `name` is trimmed and required; `location` and `notes` are trimmed and
/// folded to `nil` when blank. `startDay` and `endDay` are optional **Local
/// date** days and keep the same ordering rule the domain enforces: an end
/// before the start is rejected. `operatorID` stays optional.
public struct TripDraft: Equatable, Sendable {
    public var name: String
    public var startDay: LocalDate?
    public var endDay: LocalDate?
    public var operatorID: UUID?
    public var location: String?
    public var notes: String?
    /// Creation date preserved across an edit so edits never re-stamp it.
    public var createdAt: Date

    public init(
        name: String,
        startDay: LocalDate? = nil,
        endDay: LocalDate? = nil,
        operatorID: UUID? = nil,
        location: String? = nil,
        notes: String? = nil,
        createdAt: Date = Date()
    ) {
        self.name = name
        self.startDay = startDay
        self.endDay = endDay
        self.operatorID = operatorID
        self.location = location
        self.notes = notes
        self.createdAt = createdAt
    }
}

/// `@MainActor` editor state for one Trip record (GLOSSARY: Trip; ADR-0019).
///
/// Mirrors `OperatorFormModel`: editable fields, a `revision` that advances on
/// every edit (so a stale save failure clears), inline validation messages, and
/// a `makeDraft()` that returns nil while invalid.
@MainActor
@Observable
public final class TripFormModel {
    /// The Trip being edited, or nil when creating a new one.
    @ObservationIgnored public let editingID: UUID?
    /// Creation date preserved across an edit so edits never re-stamp it.
    @ObservationIgnored public let editingCreatedAt: Date

    /// Bumped on every editable field change so the sheet can clear a previous
    /// save failure without mirroring the form in a separate snapshot type.
    public private(set) var revision: Int = 0

    public var name: String = "" { didSet { revision &+= 1 } }
    public var startDay: LocalDate? { didSet { revision &+= 1 } }
    public var endDay: LocalDate? { didSet { revision &+= 1 } }
    public var operatorID: UUID? { didSet { revision &+= 1 } }
    public var location: String = "" { didSet { revision &+= 1 } }
    public var notes: String = "" { didSet { revision &+= 1 } }

    public init(trip: Trip? = nil, now: Date = Date()) {
        if let trip {
            editingID = trip.id
            editingCreatedAt = trip.createdAt
            name = trip.name
            startDay = trip.startDay
            endDay = trip.endDay
            operatorID = trip.operatorID
            location = trip.location ?? ""
            notes = trip.notes ?? ""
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
        trimmedName.isEmpty ? TripFormIssue.missingName.message : nil
    }

    /// Inline message for the end day, or nil when the date order is valid.
    public var endDayValidationMessage: String? {
        hasInvalidDateOrder ? TripFormIssue.endBeforeStart.message : nil
    }

    public var validationIssues: [TripFormIssue] {
        var issues: [TripFormIssue] = []
        if trimmedName.isEmpty {
            issues.append(.missingName)
        }
        if hasInvalidDateOrder {
            issues.append(.endBeforeStart)
        }
        return issues
    }

    public var isValid: Bool {
        validationIssues.isEmpty
    }

    /// Normalised field values, or nil while the form is invalid.
    public func makeDraft() -> TripDraft? {
        guard isValid else { return nil }
        return TripDraft(
            name: trimmedName,
            startDay: startDay,
            endDay: endDay,
            operatorID: operatorID,
            location: MetadataRules.optionalText(location),
            notes: MetadataRules.optionalText(notes),
            createdAt: editingCreatedAt
        )
    }

    private var hasInvalidDateOrder: Bool {
        guard let startDay, let endDay else { return false }
        return startDay > endDay
    }
}
