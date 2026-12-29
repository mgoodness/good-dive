import Foundation
import Testing
import GoodDiveDomain
@testable import GoodDiveUI

@Suite("Dive detail Weight carried")
@MainActor
struct DiveDetailWeightCarriedTests {
    private func makeModel(
        store: any GoodDiveStore,
        diveID: UUID,
        units: UnitSystem = .metric
    ) -> DiveDetailViewModel {
        DiveDetailViewModel(
            store: store,
            editingService: DiveEditingService(store: store),
            diveID: diveID,
            displayUnitSystem: units,
            calendar: diveUITestCalendar(),
            locale: diveUITestLocale(),
            now: { diveUITestReference }
        )
    }

    private func manualDive(
        _ store: InMemoryGoodDiveStore,
        waterType: WaterType? = nil
    ) async throws -> Dive {
        let dive = diveUITestDive(
            name: "Wreck",
            startDateTime: LocalDateTime(storedWallClock: diveUITestDate(2026, 3, 1, 9, 0)),
            waterType: waterType
        )
        try await store.saveDive(dive)
        return dive
    }

    private func importedDive(_ store: InMemoryGoodDiveStore) async throws -> UUID {
        let imported = try diveUITestBundle(
            fingerprint: 0x6801,
            start: diveUITestDate(2026, 3, 1, 9, 0),
            samples: [diveUITestSample(0, depthMetres: 10, pressure: 200)]
        )
        _ = try await store.upsertImportedBundle(imported.bundle)
        return imported.diveID
    }

    @Test("Empty: no Weight carried shows a placeholder and a blank draft")
    func emptyState() async throws {
        let store = InMemoryGoodDiveStore()
        let dive = try await manualDive(store)
        let model = makeModel(store: store, diveID: dive.id)
        await model.reload()

        let draft = model.logbookDraft
        #expect(draft.weightCarried.total.isEmpty)
        #expect(draft.weightCarried.note.isEmpty)
        #expect(draft.waterTypeOverride == nil)
        #expect(try diveDetailContent(model).logbook.weightCarriedText == nil)

        // Saving the blank draft records nothing and does not bump the revision.
        #expect(await model.saveLogbook(draft))
        #expect(try await store.dive(id: dive.id)?.weightCarried == nil)
        #expect(try await store.dive(id: dive.id)?.logbookRevision == 0)
    }

    @Test("Valid: total, buckets and note persist as canonical grams and are shown on detail")
    func validEntry() async throws {
        let store = InMemoryGoodDiveStore()
        let dive = try await manualDive(store)
        let model = makeModel(store: store, diveID: dive.id)
        await model.reload()

        var draft = model.logbookDraft
        draft.weightCarried.total = "8.5"
        draft.weightCarried.bucketTexts[.ditchable] = "4"
        draft.weightCarried.bucketTexts[.backplate] = "2.5"
        draft.weightCarried.bucketTexts[.trimPockets] = "2"
        draft.weightCarried.note = "  Steel plate  "
        #expect(await model.saveLogbook(draft))

        let persisted = try #require(try await store.dive(id: dive.id)?.weightCarried)
        #expect(persisted.total == Mass(grams: 8_500))
        #expect(
            persisted.distribution
                == WeightDistribution(
                    ditchable: Mass(grams: 4_000), backplate: Mass(grams: 2_500),
                    trimPockets: Mass(grams: 2_000)
                ))
        #expect(persisted.note == "Steel plate")
        #expect(try await store.dive(id: dive.id)?.logbookRevision == 1)

        let logbook = try diveDetailContent(model).logbook
        #expect(logbook.weightCarriedText == "8.5 kg")
        #expect(logbook.weightCarriedDetailText?.contains("Ditchable 4 kg") == true)
        #expect(logbook.weightCarriedDetailText?.contains("Steel plate") == true)

        // The reopened draft round-trips without drift.
        #expect(model.logbookDraft.weightCarried.total == "8.5")
        #expect(await model.saveLogbook(model.logbookDraft))
        #expect(try await store.dive(id: dive.id)?.logbookRevision == 1)
    }

    @Test("A total alone records no distribution; clearing the total removes Weight carried")
    func totalOnlyAndClear() async throws {
        let store = InMemoryGoodDiveStore()
        let dive = try await manualDive(store)
        let model = makeModel(store: store, diveID: dive.id)
        await model.reload()

        var draft = model.logbookDraft
        draft.weightCarried.total = "6"
        #expect(await model.saveLogbook(draft))
        #expect(try await store.dive(id: dive.id)?.weightCarried == WeightCarried(total: Mass(grams: 6_000)))

        draft = model.logbookDraft
        draft.weightCarried.total = ""
        #expect(await model.saveLogbook(draft))
        #expect(try await store.dive(id: dive.id)?.weightCarried == nil)
    }

    @Test("Imperial entry is stored as canonical kg and the Display unit round-trips without drift")
    func imperialRoundTrip() async throws {
        let store = InMemoryGoodDiveStore()
        let dive = try await manualDive(store)
        let model = makeModel(store: store, diveID: dive.id, units: .imperial)
        await model.reload()

        var draft = model.logbookDraft
        draft.weightCarried.total = "18.7"
        #expect(await model.saveLogbook(draft))
        let stored = try #require(try await store.dive(id: dive.id)?.weightCarried)
        #expect(stored.total == UnitConversion.mass(Decimal(string: "18.7")!, in: .pounds))
        #expect(try diveDetailContent(model).logbook.weightCarriedText == "18.7 lb")

        // Re-saving the unchanged draft leaves canonical grams untouched.
        #expect(await model.saveLogbook(model.logbookDraft))
        #expect(try await store.dive(id: dive.id)?.weightCarried == stored)
        #expect(try await store.dive(id: dive.id)?.logbookRevision == 1)
    }

    @Test("Imperial 16 lb split as 8 lb ditchable and 8 lb trim sums to the total")
    func imperialSplitSumsToTotal() async throws {
        let store = InMemoryGoodDiveStore()
        let dive = try await manualDive(store)
        let model = makeModel(store: store, diveID: dive.id, units: .imperial)
        await model.reload()

        var draft = model.logbookDraft
        draft.weightCarried.total = "16"
        draft.weightCarried.bucketTexts[.ditchable] = "8"
        draft.weightCarried.bucketTexts[.trimPockets] = "8"

        let form = DiveLogbookEditorFormModel(draft: draft)
        #expect(form.weightCarriedDistributionValidationMessage == nil)
        #expect(form.isValid)
        #expect(await model.saveLogbook(draft))
        let persisted = try #require(try await store.dive(id: dive.id)?.weightCarried)
        #expect(persisted.distribution?.ditchable == UnitConversion.mass(Decimal(8), in: .pounds))
        #expect(persisted.distribution?.trimPockets == UnitConversion.mass(Decimal(8), in: .pounds))
        #expect(persisted.total == persisted.distribution?.total)
        #expect(try diveDetailContent(model).logbook.weightCarriedText == "16 lb")
    }

    @Test("Invalid: buckets that do not sum to the total, bad numbers and a missing total are rejected without writing")
    func invalidEntries() async throws {
        let store = InMemoryGoodDiveStore()
        let dive = try await manualDive(store)
        let model = makeModel(store: store, diveID: dive.id)
        await model.reload()

        var draft = model.logbookDraft
        draft.weightCarried.total = "8"
        draft.weightCarried.bucketTexts[.ditchable] = "4"
        draft.weightCarried.bucketTexts[.backplate] = "2"
        #expect(await model.saveLogbook(draft) == false)
        #expect(model.errorMessage == "Weight buckets must add up to the total weight carried")

        draft = model.logbookDraft
        draft.weightCarried.total = "heavy"
        #expect(await model.saveLogbook(draft) == false)
        #expect(model.errorMessage == "Weight carried must be a positive number")

        draft = model.logbookDraft
        draft.weightCarried.total = "8"
        draft.weightCarried.bucketTexts[.ditchable] = "-1"
        #expect(await model.saveLogbook(draft) == false)
        #expect(model.errorMessage == "Weight buckets must be zero or positive numbers")

        draft = model.logbookDraft
        draft.weightCarried.note = "Only a note"
        #expect(await model.saveLogbook(draft) == false)
        #expect(model.errorMessage == "Enter the total weight carried")

        #expect(try await store.dive(id: dive.id)?.weightCarried == nil)
        #expect(try await store.dive(id: dive.id)?.logbookRevision == 0)
    }

    @Test("Form validation surfaces inline weight messages and blocks saving")
    func formValidation() {
        var draft = DiveLogbookDraft()
        draft.weightCarried.total = "8"
        draft.weightCarried.bucketTexts[.ditchable] = "4"
        let form = DiveLogbookEditorFormModel(draft: draft)
        #expect(form.validationIssues == [.weightCarriedDistributionMismatch])
        #expect(
            form.weightCarriedDistributionValidationMessage
                == "Weight buckets must add up to the total weight carried")
        #expect(form.weightCarriedTotalValidationMessage == nil)
        #expect(form.makeDraft() == nil)

        draft.weightCarried.bucketTexts[.ditchable] = "8"
        #expect(DiveLogbookEditorFormModel(draft: draft).isValid)

        draft.weightCarried.total = "0"
        #expect(DiveLogbookEditorFormModel(draft: draft).validationIssues == [.invalidWeightCarriedTotal])
    }

    @Test("Cancel: an abandoned draft leaves the stored Dive unchanged")
    func cancelLeavesDiveUnchanged() async throws {
        let store = InMemoryGoodDiveStore()
        var dive = try await manualDive(store)
        dive.weightCarried = WeightCarried(total: Mass(grams: 7_000))
        try await store.saveDive(dive)
        let model = makeModel(store: store, diveID: dive.id)
        await model.reload()

        var draft = model.logbookDraft
        draft.weightCarried.total = "99"
        draft.waterTypeOverride = .salt
        _ = draft  // dismissed without saving
        await model.reload()
        #expect(try await store.dive(id: dive.id) == dive)
        #expect(model.logbookDraft.weightCarried.total == "7")
    }

    @Test("Failure: a store failure is reported and the Dive is unchanged")
    func storeFailure() async throws {
        let inner = InMemoryGoodDiveStore()
        let dive = try await manualDive(inner)
        let model = makeModel(store: FailingGasSupplyStore(inner: inner, failing: .saveDive), diveID: dive.id)
        await model.reload()

        var draft = model.logbookDraft
        draft.weightCarried.total = "8"
        #expect(await model.saveLogbook(draft) == false)
        #expect(model.errorMessage == "Could not save logbook: Storage unavailable")
        #expect(try await inner.dive(id: dive.id)?.weightCarried == nil)
    }

    @Test("Imported Water type is shown read-only and is not an Override")
    func importedWaterType() async throws {
        let store = InMemoryGoodDiveStore()
        let diveID = try await importedDive(store)
        let model = makeModel(store: store, diveID: diveID)
        await model.reload()

        #expect(model.importedWaterType == .en13319)
        let logbook = try diveDetailContent(model).logbook
        #expect(logbook.waterTypeText == "EN13319")
        #expect(logbook.waterTypeIsOverridden == false)
        #expect(model.logbookDraft.waterTypeOverride == nil)

        // Saving without touching the picker creates no Override.
        var draft = model.logbookDraft
        draft.weightCarried.total = "9"
        #expect(await model.saveLogbook(draft))
        #expect(try await store.dive(id: diveID)?.waterType == .en13319)
    }

    @Test("Override: choosing Brackish persists, survives re-import, and clearing reverts to the imported value")
    func waterTypeOverride() async throws {
        let store = InMemoryGoodDiveStore()
        let imported = try diveUITestBundle(
            fingerprint: 0x6802,
            start: diveUITestDate(2026, 3, 1, 9, 0),
            samples: [diveUITestSample(0, depthMetres: 10, pressure: 200)]
        )
        _ = try await store.upsertImportedBundle(imported.bundle)
        let model = makeModel(store: store, diveID: imported.diveID)
        await model.reload()

        var draft = model.logbookDraft
        draft.waterTypeOverride = .brackish
        #expect(await model.saveLogbook(draft))
        #expect(try await store.dive(id: imported.diveID)?.waterType == .brackish)
        #expect(try diveDetailContent(model).logbook.waterTypeIsOverridden)
        #expect(try diveDetailContent(model).logbook.waterTypeText == "Brackish")
        #expect(model.logbookDraft.waterTypeOverride == .brackish)

        _ = try await store.upsertImportedBundle(imported.bundle)
        #expect(try await store.dive(id: imported.diveID)?.waterType == .brackish)

        draft = model.logbookDraft
        draft.waterTypeOverride = nil
        #expect(await model.saveLogbook(draft))
        #expect(try await store.dive(id: imported.diveID)?.waterType == .en13319)
        #expect(try diveDetailContent(model).logbook.waterTypeIsOverridden == false)
    }

    @Test("A computer density the app cannot map leaves Water type unrecorded until the diver chooses one")
    func unknownImportedDensity() async throws {
        let store = InMemoryGoodDiveStore()
        let imported = try diveUITestBundle(
            fingerprint: 0x6803,
            start: diveUITestDate(2026, 3, 1, 9, 0),
            samples: [diveUITestSample(0, depthMetres: 10, pressure: 200)]
        )
        var bundle = imported.bundle
        bundle.sourceRecord.densityKilogramsPerCubicMetre = 1_010
        bundle.dive.waterType = nil
        _ = try await store.upsertImportedBundle(bundle)
        let model = makeModel(store: store, diveID: imported.diveID)
        await model.reload()

        #expect(model.importedWaterType == nil)
        #expect(try diveDetailContent(model).logbook.waterTypeText == nil)
        var draft = model.logbookDraft
        draft.waterTypeOverride = .salt
        #expect(await model.saveLogbook(draft))
        #expect(try await store.dive(id: imported.diveID)?.waterType == .salt)
    }
}
