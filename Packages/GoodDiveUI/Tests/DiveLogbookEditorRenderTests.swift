#if os(macOS)
import AppKit
import SwiftUI
import Testing
import GoodDiveDomain
@testable import GoodDiveUI

@Suite("Dive logbook editor headless render")
@MainActor
struct DiveLogbookEditorRenderTests {
    @Test("Logbook editor uses wide macOS dialog proportions capped to the window")
    func rendersLogbookEditor() async throws {
        let store = InMemoryGoodDiveStore()
        let site = DiveSite(createdAt: diveUITestReference, name: "Blue Hole")
        let teammate = Teammate(createdAt: diveUITestReference, name: "Alex")
        let label = Label(createdAt: diveUITestReference, name: "Training")
        try await store.saveDiveSite(site)
        try await store.saveTeammate(teammate)
        try await store.saveLabel(label)
        var dive = diveUITestDive(
            name: "Deep wall",
            diveNumber: 4,
            startTime: diveUITestReference,
            notes: "Great visibility",
            entry: .boat
        )
        dive.diveSiteID = site.id
        dive.teammateIDs = [teammate.id]
        dive.labelIDs = [label.id]
        try await store.saveDive(dive)

        let model = DiveDetailViewModel(
            store: store,
            editingService: DiveEditingService(store: store),
            diveID: dive.id,
            calendar: diveUITestCalendar(),
            timeZone: diveUITestUTC(),
            locale: diveUITestLocale()
        )
        await model.reload()

        let hosting = NSHostingView(rootView: DiveLogbookEditorView(model: model))
        hosting.layoutSubtreeIfNeeded()
        let size = hosting.fittingSize

        #expect(size.width >= 520)
        #expect(size.height > 0)
        #expect(size.height <= 720)
    }
}
#endif
