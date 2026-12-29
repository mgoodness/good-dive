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

    // MARK: People

    public func createPerson(
        name: String,
        notes: String? = nil,
        id: UUID = UUID(),
        createdAt: Date = Date()
    ) async throws -> Person {
        try await create {
            Person(
                id: id,
                createdAt: createdAt,
                name: try MetadataRules.requireName(name, for: .person),
                notes: MetadataRules.optionalText(notes)
            )
        } save: { value in
            try await store.savePerson(value)
        }
    }

    public func updatePerson(_ person: Person) async throws -> Person {
        try await requireExisting(.person, id: person.id) { try await store.person(id: $0) }
        var validated = person
        validated.name = try MetadataRules.requireName(person.name, for: .person)
        validated.notes = MetadataRules.optionalText(person.notes)
        try await store.savePerson(validated)
        return validated
    }

    public func renamePerson(id: UUID, to newName: String) async throws -> Person {
        guard var person = try await store.person(id: id) else {
            throw MetadataValidationError.notFound(entity: .person, id: id)
        }
        person.name = try MetadataRules.requireName(newName, for: .person)
        try await store.savePerson(person)
        return person
    }

    public func deletePerson(id: UUID) async throws {
        try await propagate { MetadataPropagation.removingPerson(id: id, in: $0) }
        try await store.deletePerson(id: id)
    }

    // MARK: Operators

    public func createOperator(
        name: String,
        type: OperatorType? = nil,
        location: String? = nil,
        notes: String? = nil,
        id: UUID = UUID(),
        createdAt: Date = Date()
    ) async throws -> Operator {
        try await create {
            Operator(
                id: id,
                createdAt: createdAt,
                name: try MetadataRules.requireName(name, for: .operator),
                type: type,
                location: MetadataRules.optionalText(location),
                notes: MetadataRules.optionalText(notes)
            )
        } save: { value in
            try await store.saveOperator(value)
        }
    }

    public func updateOperator(_ operatorRecord: Operator) async throws -> Operator {
        try await requireExisting(.operator, id: operatorRecord.id) { try await store.operator(id: $0) }
        var validated = operatorRecord
        validated.name = try MetadataRules.requireName(operatorRecord.name, for: .operator)
        validated.location = MetadataRules.optionalText(operatorRecord.location)
        validated.notes = MetadataRules.optionalText(operatorRecord.notes)
        try await store.saveOperator(validated)
        return validated
    }

    public func renameOperator(id: UUID, to newName: String) async throws -> Operator {
        guard var operatorRecord = try await store.operator(id: id) else {
            throw MetadataValidationError.notFound(entity: .operator, id: id)
        }
        operatorRecord.name = try MetadataRules.requireName(newName, for: .operator)
        try await store.saveOperator(operatorRecord)
        return operatorRecord
    }

    /// Deletes the Operator record, clears every Trip that referenced it and
    /// clears any Dive Operator override that pointed at it, bumping those
    /// dives' `logbookRevision`. A Dive that only inherited the Operator keeps
    /// its own metadata: it simply resolves to no effective Operator.
    public func deleteOperator(id: UUID) async throws {
        for trip in try await store.allTrips() {
            if let updated = MetadataPropagation.clearingOperator(id: id, in: trip) {
                try await store.saveTrip(updated)
            }
        }
        try await propagate { MetadataPropagation.clearingOperatorOverride(id: id, in: $0) }
        try await store.deleteOperator(id: id)
    }

    // MARK: Trips

    public func createTrip(
        name: String,
        startDay: LocalDate? = nil,
        endDay: LocalDate? = nil,
        operatorID: UUID? = nil,
        location: String? = nil,
        notes: String? = nil,
        id: UUID = UUID(),
        createdAt: Date = Date()
    ) async throws -> Trip {
        try MetadataRules.validatedTripDays(startDay: startDay, endDay: endDay)
        return try await create {
            Trip(
                id: id,
                createdAt: createdAt,
                name: try MetadataRules.requireName(name, for: .trip),
                startDay: startDay,
                endDay: endDay,
                operatorID: operatorID,
                location: MetadataRules.optionalText(location),
                notes: MetadataRules.optionalText(notes)
            )
        } save: { value in
            try await store.saveTrip(value)
        }
    }

    public func updateTrip(_ trip: Trip) async throws -> Trip {
        try await requireExisting(.trip, id: trip.id) { try await store.trip(id: $0) }
        var validated = trip
        validated.name = try MetadataRules.requireName(trip.name, for: .trip)
        validated.location = MetadataRules.optionalText(trip.location)
        validated.notes = MetadataRules.optionalText(trip.notes)
        try MetadataRules.validatedTripDays(
            startDay: validated.startDay,
            endDay: validated.endDay
        )
        try await store.saveTrip(validated)
        return validated
    }

    public func renameTrip(id: UUID, to newName: String) async throws -> Trip {
        guard var trip = try await store.trip(id: id) else {
            throw MetadataValidationError.notFound(entity: .trip, id: id)
        }
        trip.name = try MetadataRules.requireName(newName, for: .trip)
        try await store.saveTrip(trip)
        return trip
    }

    /// Deletes the Trip record and clears its link on every Dive, bumping those
    /// dives' `logbookRevision`. Dives are never deleted or otherwise changed.
    public func deleteTrip(id: UUID) async throws {
        try await propagate { MetadataPropagation.clearingTrip(id: id, in: $0) }
        try await store.deleteTrip(id: id)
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
