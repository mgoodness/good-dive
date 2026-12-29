import Foundation
import GoodDiveDomain
import Observation

/// Loaded state for the Person management surface.
struct PeoplePresentation: Equatable {
    /// People sorted by name (case-insensitively, ties by id) for a stable list.
    var people: [Person]

    init(people: [Person] = []) {
        self.people = people.sorted(by: Self.ordering)
    }

    var isEmpty: Bool { people.isEmpty }

    private static func ordering(_ lhs: Person, _ rhs: Person) -> Bool {
        let left = lhs.name.lowercased()
        let right = rhs.name.lowercased()
        if left != right { return left < right }
        return lhs.id.uuidString < rhs.id.uuidString
    }
}

/// `@MainActor` view model for the Person management surface (SPEC §2.4, §6.2).
///
/// Reads People through the `GoodDiveStore` seam and writes through
/// `MetadataService`, so create/rename/notes follow the shared metadata
/// validation rules and delete unlinks the Person from every Dive's Teammates,
/// Dive leader and Instructor role, bumping `logbookRevision` only on dives
/// whose links changed.
@MainActor
@Observable
final class PersonManagementViewModel {
    @ObservationIgnored let store: any GoodDiveStore
    @ObservationIgnored private let metadataService: MetadataService

    private var loadState = LoadStateStore<PeoplePresentation>()

    /// Loaded presentation; `.initialLoading` until the first load completes.
    var state: LoadState<PeoplePresentation> { loadState.state }
    /// Error from a reload after `.loaded`; the loaded list stays visible.
    var reloadErrorMessage: String? { loadState.reloadErrorMessage }
    /// Last create/update/delete failure, if any.
    private(set) var errorMessage: String?

    init(store: any GoodDiveStore = InMemoryGoodDiveStore()) {
        self.store = store
        metadataService = MetadataService(store: store)
    }

    /// Editor state for a new Person, or a prefilled one when editing.
    func makeForm(editing person: Person? = nil) -> PersonFormModel {
        PersonFormModel(person: person)
    }

    /// Creates or updates the Person described by `form`.
    ///
    /// Returns false and records `errorMessage` when the form is invalid or the
    /// metadata service rejects the write, leaving the list unchanged.
    @discardableResult
    func savePerson(_ form: PersonFormModel) async -> Bool {
        guard let draft = form.makeDraft() else {
            errorMessage = form.validationIssues.first?.message
            return false
        }
        do {
            if let editingID = form.editingID {
                guard var person = try await store.person(id: editingID) else {
                    throw MetadataValidationError.notFound(entity: .person, id: editingID)
                }
                person.name = draft.name
                person.notes = draft.notes
                _ = try await metadataService.updatePerson(person)
            } else {
                _ = try await metadataService.createPerson(
                    name: draft.name,
                    notes: draft.notes,
                    createdAt: form.editingCreatedAt
                )
            }
            errorMessage = nil
            await reload()
            return true
        } catch {
            errorMessage = "Could not save person: \(error.localizedDescription)"
            return false
        }
    }

    /// Deletes the Person and unlinks it from every Dive that references it.
    ///
    /// `MetadataService.deletePerson` owns propagation: each dive that loses the
    /// link is saved with `logbookRevision` bumped, dives without the link are
    /// untouched, and no dive is ever deleted. Deleting a missing Person is a
    /// successful no-op.
    func deletePerson(id: UUID) async {
        do {
            try await metadataService.deletePerson(id: id)
            errorMessage = nil
            await reload()
        } catch {
            errorMessage = "Could not delete person: \(error.localizedDescription)"
        }
    }

    /// Reloads the list, keeping any previously loaded People visible.
    func reload() async {
        loadState.beginLoad()
        do {
            loadState.succeed(PeoplePresentation(people: try await store.allPeople()))
        } catch {
            loadState.fail("Could not load people: \(error.localizedDescription)")
        }
    }
}
