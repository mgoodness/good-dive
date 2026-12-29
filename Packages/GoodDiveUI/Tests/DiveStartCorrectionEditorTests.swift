import Foundation
import Testing
import GoodDiveDomain
@testable import GoodDiveUI

/// Editing the Dive start in the logbook editor (ADR-0015, ADR-0007).
@Suite("Dive start correction in the logbook editor")
@MainActor
struct DiveStartCorrectionEditorTests {
    private let corrected = LocalDateTime(year: 2026, month: 3, day: 2, hour: 14, minute: 30)

    private func model(store: InMemoryGoodDiveStore, diveID: UUID) -> DiveDetailViewModel {
        DiveDetailViewModel(
            store: store,
            editingService: DiveEditingService(store: store),
            diveID: diveID,
            calendar: diveUITestCalendar(),
            locale: diveUITestLocale(),
            now: { diveUITestReference }
        )
    }

    private func importedModel(fingerprint: UInt32 = 0x7001) async throws -> (
        DiveDetailViewModel, InMemoryGoodDiveStore, UUID
    ) {
        let store = InMemoryGoodDiveStore()
        let imported = try diveUITestBundle(
            fingerprint: fingerprint,
            start: diveUITestReference,
            samples: [diveUITestSample(0, depthMetres: 10, pressure: 200)]
        )
        _ = try await store.upsertImportedBundle(imported.bundle)
        let model = model(store: store, diveID: imported.diveID)
        await model.reload()
        return (model, store, imported.diveID)
    }

    @Test("the draft is prefilled with the dive's start and the baseline is the imported start")
    func prefilled() async throws {
        let (model, store, id) = try await importedModel()
        let stored = try #require(try await store.dive(id: id)?.startDateTime)
        #expect(model.logbookDraft.startDateTime == stored)
        #expect(model.importedStart == stored)
    }

    @Test("saving an untouched draft changes nothing")
    func untouched() async throws {
        let (model, store, id) = try await importedModel()
        let before = try #require(try await store.dive(id: id))
        #expect(await model.saveLogbook(model.logbookDraft))
        #expect(try await store.dive(id: id) == before)
    }

    @Test("editing the start updates the dive and keeps the imported baseline")
    func edit() async throws {
        let (model, store, id) = try await importedModel()
        let baseline = model.importedStart
        var draft = model.logbookDraft
        draft.startDateTime = corrected
        #expect(await model.saveLogbook(draft))
        #expect(try await store.dive(id: id)?.startDateTime == corrected)
        #expect(model.importedStart == baseline)
        #expect(model.state.content?.dateTimeText == "2026-03-02 14:30")
        #expect(try await store.overrides(targetID: id).isEmpty)
    }

    @Test("revert and clear return to the imported start")
    func revert() async throws {
        let (model, store, id) = try await importedModel()
        let baseline = try #require(model.importedStart)
        var draft = model.logbookDraft
        draft.startDateTime = corrected
        #expect(await model.saveLogbook(draft))

        draft = model.logbookDraft
        draft.startDateTime = baseline
        #expect(await model.saveLogbook(draft))
        #expect(try await store.dive(id: id)?.startDateTime == baseline)

        draft = model.logbookDraft
        draft.startDateTime = corrected
        #expect(await model.saveLogbook(draft))
        draft.startDateTime = nil
        #expect(await model.saveLogbook(draft))
        #expect(try await store.dive(id: id)?.startDateTime == baseline)
    }

    @Test("a dive with no start can be given one and cleared again")
    func manualDive() async throws {
        let store = InMemoryGoodDiveStore()
        let dive = diveUITestDive(name: "Manual")
        try await store.saveDive(dive)
        let model = model(store: store, diveID: dive.id)
        await model.reload()
        #expect(model.importedStart == nil)
        #expect(model.logbookDraft.startDateTime == nil)
        #expect(
            model.defaultDiveStart() == LocalDateTime(instant: diveUITestReference, in: diveUITestCalendar().timeZone))

        var draft = model.logbookDraft
        draft.startDateTime = corrected
        #expect(await model.saveLogbook(draft))
        #expect(try await store.dive(id: dive.id)?.startDateTime == corrected)

        draft = model.logbookDraft
        draft.startDateTime = nil
        #expect(await model.saveLogbook(draft))
        #expect(try await store.dive(id: dive.id)?.startDateTime == nil)
    }

    @Test("a corrected start survives re-import of the same Source record")
    func reimport() async throws {
        let (model, store, id) = try await importedModel(fingerprint: 0x7002)
        var draft = model.logbookDraft
        draft.startDateTime = corrected
        #expect(await model.saveLogbook(draft))
        let again = try diveUITestBundle(
            fingerprint: 0x7002,
            start: diveUITestReference,
            samples: [diveUITestSample(0, depthMetres: 10, pressure: 200)]
        )
        _ = try await store.upsertImportedBundle(again.bundle)
        #expect(try await store.dive(id: id)?.startDateTime == corrected)
    }
}
