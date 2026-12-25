import Foundation

/// Store-backed operations for Good Dive-owned logbook metadata: validated
/// creation/rename and delete propagation across dives (SPEC §2.4, §7.3).
///
/// Renames only update the reusable entity; dives reference entities by stable
/// UUID, so every referencing dive resolves the new name immediately. Lookups
/// and queries live on `GoodDiveStore` directly.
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
        try await create {
            DiveSite(
                id: id,
                createdAt: createdAt,
                name: try MetadataRules.requireName(name, for: .diveSite),
                location: MetadataRules.optionalText(location),
                coordinates: coordinates
            )
        } save: { value in
            try await store.saveDiveSite(value)
        }
    }

    public func updateDiveSite(_ site: DiveSite) async throws -> DiveSite {
        try await requireExisting(.diveSite, id: site.id) { try await store.diveSite(id: $0) }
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
        try await propagate { MetadataPropagation.clearingSite(id: id, in: $0) }
        try await store.deleteDiveSite(id: id)
    }

    // MARK: Teammates

    public func createTeammate(
        name: String,
        notes: String? = nil,
        id: UUID = UUID(),
        createdAt: Date = Date()
    ) async throws -> Teammate {
        try await create {
            Teammate(
                id: id,
                createdAt: createdAt,
                name: try MetadataRules.requireName(name, for: .teammate),
                notes: MetadataRules.optionalText(notes)
            )
        } save: { value in
            try await store.saveTeammate(value)
        }
    }

    public func updateTeammate(_ teammate: Teammate) async throws -> Teammate {
        try await requireExisting(.teammate, id: teammate.id) { try await store.teammate(id: $0) }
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
        try await propagate { MetadataPropagation.removingTeammate(id: id, in: $0) }
        try await store.deleteTeammate(id: id)
    }

    // MARK: Labels

    public func createLabel(
        name: String,
        id: UUID = UUID(),
        createdAt: Date = Date()
    ) async throws -> Label {
        let existing = try await store.allLabels()
        return try await create {
            Label(
                id: id,
                createdAt: createdAt,
                name: try MetadataRules.validatedLabel(name: name, among: existing)
            )
        } save: { value in
            try await store.saveLabel(value)
        }
    }

    public func updateLabel(_ label: Label) async throws -> Label {
        try await requireExisting(.label, id: label.id) { try await store.label(id: $0) }
        let existing = try await store.allLabels()
        var validated = label
        validated.name = try MetadataRules.validatedLabel(
            name: label.name,
            excludingID: label.id,
            among: existing
        )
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
        try await propagate { MetadataPropagation.removingLabel(id: id, in: $0) }
        try await store.deleteLabel(id: id)
    }

    // MARK: Display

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

    // MARK: Shared validation / persistence helpers

    private func create<T>(
        build: () throws -> T,
        save: (T) async throws -> Void
    ) async throws -> T {
        let value = try build()
        try await save(value)
        return value
    }

    private func requireExisting<T>(
        _ entity: MetadataEntityKind,
        id: UUID,
        fetch: (UUID) async throws -> T?
    ) async throws {
        guard try await fetch(id) != nil else {
            throw MetadataValidationError.notFound(entity: entity, id: id)
        }
    }

    private func propagate(_ transform: (Dive) -> Dive?) async throws {
        for dive in try await store.allDives() {
            if let updated = transform(dive) {
                try await store.saveDive(updated)
            }
        }
    }
}
