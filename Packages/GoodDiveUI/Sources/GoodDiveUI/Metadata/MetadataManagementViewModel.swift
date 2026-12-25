import Foundation
import GoodDiveDomain
import Observation

/// Fully loaded metadata management presentation consumed non-optionally by
/// the Settings section; no lists or add/edit actions render before `.loaded`.
struct MetadataManagementPresentation {
    let sites: [DiveSite]
    let teammates: [Teammate]
    let labels: [Label]
}

/// `@MainActor` state for managing reusable metadata entities in Settings:
/// rename/delete sites, teammates and labels; edit site location/coordinates
/// and teammate notes (SPEC §2.4).
@MainActor
@Observable
final class MetadataManagementViewModel {
    @ObservationIgnored let store: any GoodDiveStore

    private(set) var state: LoadState<MetadataManagementPresentation> = .initialLoading
    private(set) var errorMessage: String?
    private(set) var statusMessage: String?

    var sites: [DiveSite] { state.content?.sites ?? [] }
    var teammates: [Teammate] { state.content?.teammates ?? [] }
    var labels: [Label] { state.content?.labels ?? [] }

    private var service: MetadataService {
        MetadataService(store: store)
    }

    init(store: any GoodDiveStore) {
        self.store = store
    }

    func load() async {
        if state.content == nil {
            state = .initialLoading
        }
        do {
            try await reload()
            errorMessage = nil
        } catch {
            let message = "Could not load metadata: \(error.localizedDescription)"
            errorMessage = message
            if state.content == nil {
                state = .failed(message)
            }
        }
    }

    private func reload() async throws {
        let loadedSites = try await store.allDiveSites().sorted {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
        let loadedTeammates = try await store.allTeammates().sorted {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
        let loadedLabels = try await store.allLabels().sorted {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
        state = .loaded(
            MetadataManagementPresentation(
                sites: loadedSites,
                teammates: loadedTeammates,
                labels: loadedLabels
            )
        )
    }

    // MARK: Dive sites

    @discardableResult
    func createSite(name: String, location: String? = nil, coordinates: GeoCoordinates? = nil) async -> Bool {
        await perform("Could not create dive site") {
            _ = try await service.createDiveSite(
                name: name,
                location: location,
                coordinates: coordinates
            )
        }
    }

    @discardableResult
    func updateSite(_ site: DiveSite) async -> Bool {
        await perform("Could not update dive site") {
            _ = try await service.updateDiveSite(site)
        }
    }

    @discardableResult
    func renameSite(id: UUID, to name: String) async -> Bool {
        await perform("Could not rename dive site") {
            _ = try await service.renameDiveSite(id: id, to: name)
        }
    }

    func deleteSite(id: UUID) async {
        _ = await perform("Could not delete dive site") {
            try await service.deleteDiveSite(id: id)
        }
    }

    // MARK: Teammates

    @discardableResult
    func createTeammate(name: String, notes: String? = nil) async -> Bool {
        await perform("Could not create teammate") {
            _ = try await service.createTeammate(name: name, notes: notes)
        }
    }

    @discardableResult
    func updateTeammate(_ teammate: Teammate) async -> Bool {
        await perform("Could not update teammate") {
            _ = try await service.updateTeammate(teammate)
        }
    }

    @discardableResult
    func renameTeammate(id: UUID, to name: String) async -> Bool {
        await perform("Could not rename teammate") {
            _ = try await service.renameTeammate(id: id, to: name)
        }
    }

    func deleteTeammate(id: UUID) async {
        _ = await perform("Could not delete teammate") {
            try await service.deleteTeammate(id: id)
        }
    }

    // MARK: Labels

    @discardableResult
    func createLabel(name: String) async -> Bool {
        await perform("Could not create label") {
            _ = try await service.createLabel(name: name)
        }
    }

    @discardableResult
    func renameLabel(id: UUID, to name: String) async -> Bool {
        await perform("Could not rename label") {
            _ = try await service.renameLabel(id: id, to: name)
        }
    }

    func deleteLabel(id: UUID) async {
        _ = await perform("Could not delete label") {
            try await service.deleteLabel(id: id)
        }
    }

    private func perform(
        _ failurePrefix: String,
        _ operation: () async throws -> Void
    ) async -> Bool {
        do {
            try await operation()
            try await reload()
            errorMessage = nil
            statusMessage = "Metadata updated"
            return true
        } catch {
            errorMessage = "\(failurePrefix): \(Self.userFacingMessage(for: error))"
            return false
        }
    }

    /// Turns metadata validation failures into copy suitable for showing inside
    /// the editor dialog, instead of Foundation's opaque enum description.
    static func userFacingMessage(for error: Error) -> String {
        guard let validationError = error as? MetadataValidationError else {
            return error.localizedDescription
        }
        switch validationError {
        case .emptyName:
            return "Name is required."
        case .duplicateLabelName(let name):
            return "A label named “\(name)” already exists."
        case .notFound(let entity, _):
            switch entity {
            case .diveSite:
                return "This dive site no longer exists."
            case .teammate:
                return "This teammate no longer exists."
            case .label:
                return "This label no longer exists."
            }
        }
    }
}
