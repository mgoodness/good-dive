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

    private func renderEditor(
        dive: Dive,
        units: UnitSystem = .metric
    ) async throws -> (NSHostingView<DiveLogbookEditorView>, DiveDetailViewModel) {
        let store = InMemoryGoodDiveStore()
        try await store.saveDive(dive)
        let model = DiveDetailViewModel(
            store: store,
            editingService: DiveEditingService(store: store),
            diveID: dive.id,
            displayUnitSystem: units,
            calendar: diveUITestCalendar(),
            timeZone: diveUITestUTC(),
            locale: diveUITestLocale()
        )
        await model.reload()
        let hosting = NSHostingView(rootView: DiveLogbookEditorView(model: model))
        hosting.layoutSubtreeIfNeeded()
        return (hosting, model)
    }

    @Test("Weight carried section renders for empty, valid and imperial dives within the dialog bounds")
    func rendersWeightCarriedSection() async throws {
        let empty = diveUITestDive(name: "Empty", startTime: diveUITestReference)
        var valid = empty
        valid.weightCarried = WeightCarried(
            total: Mass(grams: 8_500),
            distribution: WeightDistribution(
                ditchable: Mass(grams: 4_000), backplate: Mass(grams: 2_500),
                trimPockets: Mass(grams: 1_500), ankleOther: Mass(grams: 500)
            ),
            note: "Steel plate"
        )
        valid.waterType = .brackish
        for (dive, units) in [(empty, UnitSystem.metric), (valid, .metric), (valid, .imperial)] {
            let (hosting, _) = try await renderEditor(dive: dive, units: units)
            #expect(hosting.fittingSize.width >= 520)
            #expect(hosting.fittingSize.height > 0)
            #expect(hosting.fittingSize.height <= 720)
        }
    }

    @Test("An invalid Weight carried draft disables Save through the form model")
    func invalidWeightCarriedBlocksSave() async throws {
        var draft = DiveLogbookDraft()
        draft.weightCarriedTotal = "8"
        draft.weightCarriedDitchable = "1"
        let form = DiveLogbookEditorFormModel(draft: draft)
        #expect(!form.isValid)
        #expect(form.weightCarriedDistributionValidationMessage != nil)
    }

    @Test("Dive detail logbook card renders Weight carried and an overridden Water type")
    func rendersDetailWeightCarriedRows() async throws {
        let store = InMemoryGoodDiveStore()
        let imported = try diveUITestBundle(
            fingerprint: 0x6804,
            start: diveUITestReference,
            samples: [diveUITestSample(0, depthMetres: 10, pressure: 200)]
        )
        var bundle = imported.bundle
        bundle.dive.weightCarried = WeightCarried(total: Mass(grams: 8_000), note: "Steel plate")
        bundle.dive.waterType = .brackish
        _ = try await store.upsertImportedBundle(bundle)
        let host = NSHostingView(
            rootView: DiveDetailContentView(
                store: store,
                editingService: nil,
                diveID: imported.diveID,
                displayUnitSystem: .metric,
                onBack: {},
                onOpenDive: { _ in }
            )
        )
        host.frame = NSRect(x: 0, y: 0, width: 900, height: 1400)
        host.layoutSubtreeIfNeeded()
        #expect(host.fittingSize.width >= 0)

        let model = DiveDetailViewModel(
            store: store,
            editingService: DiveEditingService(store: store),
            diveID: imported.diveID,
            calendar: diveUITestCalendar(),
            timeZone: diveUITestUTC(),
            locale: diveUITestLocale()
        )
        await model.reload()
        let logbook = try diveDetailContent(model).logbook
        #expect(logbook.weightCarriedText == "8 kg")
        #expect(logbook.waterTypeIsOverridden)
        #expect(logbook.importedWaterTypeText == "EN13319")
    }
}
#endif
