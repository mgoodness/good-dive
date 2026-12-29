import Foundation
import GoodDiveDomain
import Observation

/// Loaded state for the Trip management surface.
struct TripsPresentation: Equatable {
    /// Every loaded Trip, name-sorted (case-insensitively, ties by id).
    var trips: [Trip]
    /// Every loaded Operator, so a row can show a Trip's operator by name.
    var operators: [Operator]

    init(trips: [Trip] = [], operators: [Operator] = []) {
        self.trips = trips.sorted(by: Self.ordering)
        self.operators = operators
    }

    /// True when the store holds no Trip at all.
    var isEmpty: Bool { trips.isEmpty }

    /// The name of the Operator a Trip references, or nil when none is set.
    func operatorName(for id: UUID?) -> String? {
        guard let id else { return nil }
        return operators.first { $0.id == id }?.name
    }

    private static func ordering(_ lhs: Trip, _ rhs: Trip) -> Bool {
        let left = lhs.name.lowercased()
        let right = rhs.name.lowercased()
        if left != right { return left < right }
        return lhs.id.uuidString < rhs.id.uuidString
    }
}

/// `@MainActor` view model for the Trip management surface (#108).
///
/// Reads Trips and Operators through the `GoodDiveStore` seam and writes
/// through `MetadataService`, so create/edit follow the shared metadata
/// validation rules. Deleting a Trip unlinks its dives without deleting them
/// and bumps the affected dives' `logbookRevision`.
@MainActor
@Observable
final class TripManagementViewModel {
    @ObservationIgnored let store: any GoodDiveStore
    @ObservationIgnored private let metadataService: MetadataService

    private var loadState = LoadStateStore<TripsPresentation>()

    /// Loaded presentation; `.initialLoading` until the first load completes.
    var state: LoadState<TripsPresentation> { loadState.state }
    /// Error from a reload after `.loaded`; the loaded list stays visible.
    var reloadErrorMessage: String? { loadState.reloadErrorMessage }
    /// Last create/update/delete failure, if any.
    private(set) var errorMessage: String?

    init(store: any GoodDiveStore = InMemoryGoodDiveStore()) {
        self.store = store
        metadataService = MetadataService(store: store)
    }

    /// Editor state for a new Trip, or a prefilled one when editing.
    func makeForm(editing trip: Trip? = nil) -> TripFormModel {
        TripFormModel(trip: trip)
    }

    /// Creates or updates the Trip described by `form`.
    ///
    /// Returns false and records `errorMessage` when the form is invalid or the
    /// metadata service rejects the write, leaving the list unchanged.
    @discardableResult
    func saveTrip(_ form: TripFormModel) async -> Bool {
        guard let draft = form.makeDraft() else {
            errorMessage = form.validationIssues.first?.message
            return false
        }
        do {
            if let editingID = form.editingID {
                guard var trip = try await store.trip(id: editingID) else {
                    throw MetadataValidationError.notFound(entity: .trip, id: editingID)
                }
                trip.name = draft.name
                trip.startDay = draft.startDay
                trip.endDay = draft.endDay
                trip.operatorID = draft.operatorID
                trip.location = draft.location
                trip.notes = draft.notes
                _ = try await metadataService.updateTrip(trip)
            } else {
                _ = try await metadataService.createTrip(
                    name: draft.name,
                    startDay: draft.startDay,
                    endDay: draft.endDay,
                    operatorID: draft.operatorID,
                    location: draft.location,
                    notes: draft.notes,
                    createdAt: draft.createdAt
                )
            }
            errorMessage = nil
            await reload()
            return true
        } catch {
            errorMessage = "Could not save trip: \(error.localizedDescription)"
            return false
        }
    }

    /// Deletes the Trip record, unlinking its dives without deleting them.
    func deleteTrip(id: UUID) async {
        do {
            try await metadataService.deleteTrip(id: id)
            errorMessage = nil
            await reload()
        } catch {
            errorMessage = "Could not delete trip: \(error.localizedDescription)"
        }
    }

    /// Reloads the list, keeping any previously loaded Trips visible.
    func reload() async {
        loadState.beginLoad()
        do {
            loadState.succeed(
                TripsPresentation(
                    trips: try await store.allTrips(),
                    operators: try await store.allOperators()
                )
            )
        } catch {
            loadState.fail("Could not load trips: \(error.localizedDescription)")
        }
    }
}
