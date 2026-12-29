import Foundation
import GoodDiveDomain
import Observation

/// Loaded state for the Operator management surface.
struct OperatorsPresentation: Equatable {
    /// Every loaded Operator, name-sorted (case-insensitively, ties by id).
    var allOperators: [Operator]
    /// Operators matching `typeFilter`; every operator when the filter is nil.
    var operators: [Operator]
    /// The active Operator type filter, or nil for "all types".
    var typeFilter: OperatorType?

    init(operators: [Operator] = [], typeFilter: OperatorType? = nil) {
        let sorted = operators.sorted(by: Self.ordering)
        self.allOperators = sorted
        self.typeFilter = typeFilter
        if let typeFilter {
            self.operators = sorted.filter { $0.type == typeFilter }
        } else {
            self.operators = sorted
        }
    }

    /// True when the store holds no Operator at all.
    var isEmpty: Bool { allOperators.isEmpty }

    /// True when the type filter hides a list that is not itself empty.
    var hasNoMatches: Bool { !allOperators.isEmpty && operators.isEmpty }

    private static func ordering(_ lhs: Operator, _ rhs: Operator) -> Bool {
        let left = lhs.name.lowercased()
        let right = rhs.name.lowercased()
        if left != right { return left < right }
        return lhs.id.uuidString < rhs.id.uuidString
    }
}

/// `@MainActor` view model for the Operator management surface (#107).
///
/// Reads Operators through the `GoodDiveStore` seam and writes through
/// `MetadataService`, so create/edit follow the shared metadata validation
/// rules. Deleting removes only the Operator record: no Dive or Trip
/// references an Operator yet, so nothing cascades (#108, #109 add those).
@MainActor
@Observable
final class OperatorManagementViewModel {
    @ObservationIgnored let store: any GoodDiveStore
    @ObservationIgnored private let metadataService: MetadataService

    private var loadState = LoadStateStore<OperatorsPresentation>()
    /// The active type filter; survives saves, deletes and reloads.
    private(set) var typeFilter: OperatorType?

    /// Loaded presentation; `.initialLoading` until the first load completes.
    var state: LoadState<OperatorsPresentation> { loadState.state }
    /// Error from a reload after `.loaded`; the loaded list stays visible.
    var reloadErrorMessage: String? { loadState.reloadErrorMessage }
    /// Last create/update/delete failure, if any.
    private(set) var errorMessage: String?

    init(store: any GoodDiveStore = InMemoryGoodDiveStore()) {
        self.store = store
        metadataService = MetadataService(store: store)
    }

    /// Editor state for a new Operator, or a prefilled one when editing.
    func makeForm(editing diveOperator: Operator? = nil) -> OperatorFormModel {
        OperatorFormModel(diveOperator: diveOperator)
    }

    /// Creates or updates the Operator described by `form`.
    ///
    /// Returns false and records `errorMessage` when the form is invalid or the
    /// metadata service rejects the write, leaving the list unchanged.
    @discardableResult
    func saveOperator(_ form: OperatorFormModel) async -> Bool {
        guard let draft = form.makeDraft() else {
            errorMessage = form.validationIssues.first?.message
            return false
        }
        do {
            if let editingID = form.editingID {
                guard var diveOperator = try await store.operator(id: editingID) else {
                    throw MetadataValidationError.notFound(entity: .operator, id: editingID)
                }
                diveOperator.name = draft.name
                diveOperator.type = draft.type
                diveOperator.location = draft.location
                diveOperator.notes = draft.notes
                _ = try await metadataService.updateOperator(diveOperator)
            } else {
                _ = try await metadataService.createOperator(
                    name: draft.name,
                    type: draft.type,
                    location: draft.location,
                    notes: draft.notes,
                    createdAt: form.editingCreatedAt
                )
            }
            errorMessage = nil
            await reload()
            return true
        } catch {
            errorMessage = "Could not save operator: \(error.localizedDescription)"
            return false
        }
    }

    /// Deletes the Operator record. No Dive or Trip references it in this
    /// version, so nothing else changes; deleting a missing Operator is a
    /// successful no-op.
    func deleteOperator(id: UUID) async {
        do {
            try await metadataService.deleteOperator(id: id)
            errorMessage = nil
            await reload()
        } catch {
            errorMessage = "Could not delete operator: \(error.localizedDescription)"
        }
    }

    /// Applies the Operator type filter and republishes the list.
    func setTypeFilter(_ type: OperatorType?) async {
        typeFilter = type
        await reload()
    }

    /// Reloads the list, keeping any previously loaded Operators visible.
    func reload() async {
        loadState.beginLoad()
        do {
            loadState.succeed(
                OperatorsPresentation(
                    operators: try await store.allOperators(),
                    typeFilter: typeFilter
                )
            )
        } catch {
            loadState.fail("Could not load operators: \(error.localizedDescription)")
        }
    }
}
