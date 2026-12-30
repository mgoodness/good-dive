import Foundation

/// Reusable metadata entities whose names are validated by the metadata model.
public enum MetadataEntityKind: String, Sendable, Codable, CaseIterable {
    case diveSite
    case person
    case `operator`
    case trip
    case label
}

/// Validation failures for Good Dive-owned logbook metadata.
public enum MetadataValidationError: Error, Equatable, Sendable {
    /// A reusable entity name is missing or whitespace-only.
    case emptyName(entity: MetadataEntityKind)
    /// A label's case-insensitive name collides with an existing label.
    case duplicateLabelName(String)
    /// An entity targeted by rename/update does not exist.
    case notFound(entity: MetadataEntityKind, id: UUID)
    /// A Trip's start day is after its end day; only checked when both are set.
    case endBeforeStart
}

/// Pure validation and normalisation rules for metadata entities (SPEC §2.4).
public enum MetadataRules {
    /// Trims a required entity name, rejecting missing or whitespace-only input.
    public static func requireName(_ name: String, for entity: MetadataEntityKind) throws -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw MetadataValidationError.emptyName(entity: entity)
        }
        return trimmed
    }

    /// Trims an optional text field and folds whitespace-only values to `nil`.
    public static func optionalText(_ text: String?) -> String? {
        guard let text else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    /// Rejects a Trip whose start day is after its end day. Either day may be
    /// unset; only a known pair is ordered.
    public static func validatedTripDays(startDay: LocalDate?, endDay: LocalDate?) throws {
        guard let startDay, let endDay else { return }
        guard startDay <= endDay else {
            throw MetadataValidationError.endBeforeStart
        }
    }

    /// Case-insensitive comparison key for label uniqueness.
    public static func labelKey(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// Returns the trimmed label name when it does not collide case-insensitively
    /// with any label other than `excludingID`.
    public static func validatedLabel(
        name: String,
        excludingID: UUID? = nil,
        among labels: [Label]
    ) throws -> String {
        let trimmed = try requireName(name, for: .label)
        let key = labelKey(trimmed)
        let collision = labels.contains { label in
            label.id != excludingID && labelKey(label.name) == key
        }
        if collision {
            throw MetadataValidationError.duplicateLabelName(trimmed)
        }
        return trimmed
    }
}

/// Pure propagation rules for renaming/deleting reusable entities.
///
/// Renaming needs no dive rewrite because dives reference entities by stable
/// UUID; deleting removes the reference and bumps `logbookRevision` so
/// Unmerge/Unsplit can detect the derived-logbook edit (SPEC §2.1).
public enum MetadataPropagation {
    public static func clearingSite(id: UUID, in dive: Dive) -> Dive? {
        guard dive.diveSiteID == id else { return nil }
        var updated = dive
        updated.diveSiteID = nil
        updated.logbookRevision += 1
        return updated
    }

    public static func removingPerson(id: UUID, in dive: Dive) -> Dive? {
        let isTeammate = dive.teammateIDs.contains(id)
        // True for a Dive leader or an Instructor: `leadership` holds whichever
        // of the two roles the Dive records.
        let isLeadershipPerson = dive.leadership?.personID == id
        guard isTeammate || isLeadershipPerson else { return nil }
        var updated = dive
        if isTeammate {
            updated.teammateIDs.removeAll { $0 == id }
        }
        if isLeadershipPerson {
            updated.leadership = nil
        }
        updated.logbookRevision += 1
        return updated
    }

    public static func removingLabel(id: UUID, in dive: Dive) -> Dive? {
        guard dive.labelIDs.contains(id) else { return nil }
        var updated = dive
        updated.labelIDs.removeAll { $0 == id }
        updated.logbookRevision += 1
        return updated
    }

    public static func clearingTrip(id: UUID, in dive: Dive) -> Dive? {
        guard dive.tripID == id else { return nil }
        var updated = dive
        updated.tripID = nil
        updated.logbookRevision += 1
        return updated
    }

    /// Links a Dive to a Trip, bumping `logbookRevision` so Unmerge/Unsplit can
    /// see the edit. Nil when the Dive is already linked to that Trip.
    public static func linkingTrip(to tripID: UUID, in dive: Dive) -> Dive? {
        guard dive.tripID != tripID else { return nil }
        var updated = dive
        updated.tripID = tripID
        updated.logbookRevision += 1
        return updated
    }

    public static func clearingOperator(id: UUID, in trip: Trip) -> Trip? {
        guard trip.operatorID == id else { return nil }
        var updated = trip
        updated.operatorID = nil
        return updated
    }

    /// Clears a Dive's Operator override when it points at the deleted Operator.
    /// An inherited value needs no rewrite: with the Trip reference cleared the
    /// Dive simply resolves to no Operator, so its own metadata is unchanged.
    public static func clearingOperatorOverride(id: UUID, in dive: Dive) -> Dive? {
        guard dive.operatorOverrideID == id else { return nil }
        var updated = dive
        updated.operatorOverrideID = nil
        updated.logbookRevision += 1
        return updated
    }
}
