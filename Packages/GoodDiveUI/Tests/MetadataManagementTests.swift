import Foundation
import Testing
import GoodDiveDomain
@testable import GoodDiveUI

@MainActor
private func loadedMetadataContent(
    _ model: MetadataManagementViewModel
) throws -> MetadataManagementPresentation {
    try #require(model.state.content)
}

@Suite("Metadata management view model")
@MainActor
struct MetadataManagementTests {
    @Test("Sites, teammates and labels can be created, edited, renamed and deleted")
    func metadataManagementLifecycle() async throws {
        let store = InMemoryGoodDiveStore()
        let diveID = UUID()
        try await store.saveDive(Dive(
            id: diveID,
            createdAt: diveUITestReference,
            startTime: diveUITestReference
        ))
        let model = MetadataManagementViewModel(store: store)
        await model.load()

        let coordinates = GeoCoordinates(
            latitude: Decimal(string: "36.6094")!,
            longitude: Decimal(string: "-121.8830")!
        )
        #expect(await model.createSite(
            name: "Breakwater",
            location: "Monterey",
            coordinates: coordinates
        ))
        #expect(await model.createTeammate(name: "Sam", notes: "GUE-F"))
        #expect(await model.createLabel(name: "Deep"))
        #expect(try loadedMetadataContent(model).sites.first?.location == "Monterey")
        #expect(try loadedMetadataContent(model).sites.first?.coordinates == coordinates)
        #expect(try loadedMetadataContent(model).teammates.first?.notes == "GUE-F")
        #expect(try loadedMetadataContent(model).labels.first?.name == "Deep")

        var site = try #require(try loadedMetadataContent(model).sites.first)
        site.name = "Renamed site"
        site.location = "Cove"
        let movedCoordinates = GeoCoordinates(latitude: Decimal(1), longitude: Decimal(2))
        site.coordinates = movedCoordinates
        #expect(await model.updateSite(site))
        var teammate = try #require(try loadedMetadataContent(model).teammates.first)
        teammate.name = "Samantha"
        teammate.notes = "Updated notes"
        #expect(await model.updateTeammate(teammate))
        let label = try #require(try loadedMetadataContent(model).labels.first)
        #expect(await model.renameLabel(id: label.id, to: "Deeper"))

        let storedSite = try #require(try await store.diveSite(id: site.id))
        #expect(storedSite.name == "Renamed site")
        #expect(storedSite.location == "Cove")
        #expect(storedSite.coordinates == movedCoordinates)
        #expect(try await store.teammate(id: teammate.id)?.notes == "Updated notes")
        #expect(try await store.label(id: label.id)?.name == "Deeper")

        // Link the dive to prove delete propagation, then delete all three.
        var linked = try #require(try await store.dive(id: diveID))
        linked.diveSiteID = site.id
        linked.teammateIDs = [teammate.id]
        linked.labelIDs = [label.id]
        try await store.saveDive(linked)
        await model.deleteSite(id: site.id)
        await model.deleteTeammate(id: teammate.id)
        await model.deleteLabel(id: label.id)
        let cleaned = try loadedMetadataContent(model)
        #expect(cleaned.sites.isEmpty && cleaned.teammates.isEmpty && cleaned.labels.isEmpty)
        let unlinked = try #require(try await store.dive(id: diveID))
        #expect(unlinked.diveSiteID == nil)
        #expect(unlinked.teammateIDs.isEmpty)
        #expect(unlinked.labelIDs.isEmpty)
    }

    @Test("Duplicate label names fail case-insensitively with a user-facing message")
    func duplicateLabelError() async throws {
        let store = InMemoryGoodDiveStore()
        let model = MetadataManagementViewModel(store: store)
        await model.load()

        #expect(await model.createLabel(name: "Deep"))
        #expect(await model.createLabel(name: "deep") == false)
        #expect(model.errorMessage == "Could not create label: A label named “deep” already exists.")
        #expect(try loadedMetadataContent(model).labels.map(\.name) == ["Deep"])

        #expect(await model.createLabel(name: "Reef"))
        let reef = try #require(try loadedMetadataContent(model).labels.first { $0.name == "Reef" })
        #expect(await model.renameLabel(id: reef.id, to: "DEEP") == false)
        #expect(model.errorMessage == "Could not rename label: A label named “DEEP” already exists.")
        #expect(try loadedMetadataContent(model).labels.first { $0.id == reef.id }?.name == "Reef")
    }

    @Test("Metadata validation failures surface friendly messages")
    func validationErrorMessages() async throws {
        let store = InMemoryGoodDiveStore()
        let model = MetadataManagementViewModel(store: store)
        await model.load()

        #expect(await model.createSite(name: "   ") == false)
        #expect(model.errorMessage == "Could not create dive site: Name is required.")
        #expect(await model.createTeammate(name: "\n") == false)
        #expect(model.errorMessage == "Could not create teammate: Name is required.")
        #expect(await model.createLabel(name: "  ") == false)
        #expect(model.errorMessage == "Could not create label: Name is required.")

        let missingID = UUID()
        #expect(await model.renameSite(id: missingID, to: "Nowhere") == false)
        #expect(model.errorMessage == "Could not rename dive site: This dive site no longer exists.")
    }
}
