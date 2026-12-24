import Foundation

/// Store-backed operations for Good Dive-owned logbook metadata: validated
/// creation/rename and delete propagation across dives (SPEC §2.4, §7.3).
///
/// Renames only update the reusable entity; dives reference entities by stable
/// UUID, so every referencing dive resolves the new name immediately.
public struct MetadataService: Sendable {
    private let store: any GoodDiveStore

    public init(store: any GoodDiveStore) {
        self.store = store
    }

    // MARK: Dive sites

    public func createDiveSite(
        name: String,
        location: String? = nil,
        coordinates: GeoCoordinates? = nil,
        id: UUID = UUID(),
        createdAt: Date = Date()
    ) async throws -> DiveSite {
        let validatedName = try MetadataRules.requireName(name, for: .diveSite)
        let site = DiveSite(
            id: id,
            createdAt: createdAt,
            name: validatedName,
            location: MetadataRules.optionalText(location),
            coordinates: coordinates
        )
        try await store.saveDiveSite(site)
        return site
    }

    public func diveSite(id: UUID) async throws -> DiveSite? {
        try await store.diveSite(id: id)
    }

    public func updateDiveSite(_ site: DiveSite) async throws -> DiveSite {
        guard try await store.diveSite(id: site.id) != nil else {
            throw MetadataValidationError.notFound(entity: .diveSite, id: site.id)
        }
        var validated = site
        validated.name = try MetadataRules.requireName(site.name, for: .diveSite)
        validated.location = MetadataRules.optionalText(site.location)
        try await store.saveDiveSite(validated)
        return validated
    }

    public func renameDiveSite(id: UUID, to newName: String) async throws -> DiveSite {
        guard var site = try await store.diveSite(id: id) else {
            throw MetadataValidationError.notFound(entity: .diveSite, id: id)
        }
        site.name = try MetadataRules.requireName(newName, for: .diveSite)
        try await store.saveDiveSite(site)
        return site
    }

    public func deleteDiveSite(id: UUID) async throws {
        for dive in try await store.allDives() {
            if let updated = MetadataPropagation.clearingSite(id: id, in: dive) {
                try await store.saveDive(updated)
            }
        }
        try await store.deleteDiveSite(id: id)
    }

    // MARK: Teammates

    public func createTeammate(
        name: String,
        notes: String? = nil,
        id: UUID = UUID(),
        createdAt: Date = Date()
    ) async throws -> Teammate {
        let validatedName = try MetadataRules.requireName(name, for: .teammate)
        let teammate = Teammate(
            id: id,
            createdAt: createdAt,
            name: validatedName,
            notes: MetadataRules.optionalText(notes)
        )
        try await store.saveTeammate(teammate)
        return teammate
    }

    public func teammate(id: UUID) async throws -> Teammate? {
        try await store.teammate(id: id)
    }

    public func updateTeammate(_ teammate: Teammate) async throws -> Teammate {
        guard try await store.teammate(id: teammate.id) != nil else {
            throw MetadataValidationError.notFound(entity: .teammate, id: teammate.id)
        }
        var validated = teammate
        validated.name = try MetadataRules.requireName(teammate.name, for: .teammate)
        validated.notes = MetadataRules.optionalText(teammate.notes)
        try await store.saveTeammate(validated)
        return validated
    }

    public func renameTeammate(id: UUID, to newName: String) async throws -> Teammate {
        guard var teammate = try await store.teammate(id: id) else {
            throw MetadataValidationError.notFound(entity: .teammate, id: id)
        }
        teammate.name = try MetadataRules.requireName(newName, for: .teammate)
        try await store.saveTeammate(teammate)
        return teammate
    }

    public func deleteTeammate(id: UUID) async throws {
        for dive in try await store.allDives() {
            if let updated = MetadataPropagation.removingTeammate(id: id, in: dive) {
                try await store.saveDive(updated)
            }
        }
        try await store.deleteTeammate(id: id)
    }

    // MARK: Labels

    public func createLabel(
        name: String,
        id: UUID = UUID(),
        createdAt: Date = Date()
    ) async throws -> Label {
        let existing = try await store.allLabels()
        let validatedName = try MetadataRules.validatedLabel(name: name, among: existing)
        let label = Label(id: id, createdAt: createdAt, name: validatedName)
        try await store.saveLabel(label)
        return label
    }

    public func label(id: UUID) async throws -> Label? {
        try await store.label(id: id)
    }

    public func updateLabel(_ label: Label) async throws -> Label {
        guard try await store.label(id: label.id) != nil else {
            throw MetadataValidationError.notFound(entity: .label, id: label.id)
        }
        let existing = try await store.allLabels()
        let validatedName = try MetadataRules.validatedLabel(
            name: label.name,
            excludingID: label.id,
            among: existing
        )
        var validated = label
        validated.name = validatedName
        try await store.saveLabel(validated)
        return validated
    }

    public func renameLabel(id: UUID, to newName: String) async throws -> Label {
        guard var label = try await store.label(id: id) else {
            throw MetadataValidationError.notFound(entity: .label, id: id)
        }
        let existing = try await store.allLabels()
        label.name = try MetadataRules.validatedLabel(
            name: newName,
            excludingID: id,
            among: existing
        )
        try await store.saveLabel(label)
        return label
    }

    public func deleteLabel(id: UUID) async throws {
        for dive in try await store.allDives() {
            if let updated = MetadataPropagation.removingLabel(id: id, in: dive) {
                try await store.saveDive(updated)
            }
        }
        try await store.deleteLabel(id: id)
    }

    // MARK: Queries and display

    public func dives(matching query: DiveQuery = DiveQuery()) async throws -> [Dive] {
        try await store.dives(matching: query)
    }

    public func displayName(
        for dive: Dive,
        dateFormatter: MetadataDateFormatter = MetadataDateFormatter()
    ) async throws -> DiveDisplayName {
        let siteName = try await siteName(for: dive)
        return DiveDisplayNameResolver.resolve(for: dive, siteName: siteName, dateFormatter: dateFormatter)
    }

    public func listRow(
        for dive: Dive,
        dateFormatter: MetadataDateFormatter = MetadataDateFormatter()
    ) async throws -> DiveListRow {
        let siteName = try await siteName(for: dive)
        return DiveListRowResolver.resolve(for: dive, siteName: siteName, dateFormatter: dateFormatter)
    }

    private func siteName(for dive: Dive) async throws -> String? {
        guard let siteID = dive.diveSiteID else { return nil }
        return try await store.diveSite(id: siteID)?.name
    }
}
