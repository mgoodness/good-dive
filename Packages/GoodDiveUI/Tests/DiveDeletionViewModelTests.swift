import Foundation
import Testing
import GoodDiveDomain
@testable import GoodDiveUI

@Suite("Dive deletion view models")
@MainActor
struct DiveDeletionViewModelTests {
    private static let samples = [
        diveUITestSample(0, depthMetres: 10, pressure: 200),
        diveUITestSample(600, depthMetres: 10, pressure: 150),
    ]

    private func makeStoreWithTwoDives() async throws -> (InMemoryGoodDiveStore, DiveUITestImported, DiveUITestImported)
    {
        let store = InMemoryGoodDiveStore()
        let first = try diveUITestBundle(
            fingerprint: 0x9101, start: diveUITestDate(2026, 3, 1, 9, 0), samples: Self.samples)
        let second = try diveUITestBundle(
            fingerprint: 0x9102, start: diveUITestDate(2026, 3, 1, 9, 30), samples: Self.samples)
        _ = try await store.upsertImportedBundle(first.bundle)
        _ = try await store.upsertImportedBundle(second.bundle)
        return (store, first, second)
    }

    private func logModel(_ store: InMemoryGoodDiveStore) -> DiveLogViewModel {
        DiveLogViewModel(
            store: store,
            editingService: DiveEditingService(store: store),
            calendar: diveUITestCalendar(),
            locale: diveUITestLocale(),
            now: { diveUITestReference }
        )
    }

    @Test("Log: requesting deletion asks first, cancelling deletes nothing")
    func logCancelDeletesNothing() async throws {
        let (store, first, _) = try await makeStoreWithTwoDives()
        let model = logModel(store)
        await model.reload()

        await model.requestDeletion(of: first.diveID)

        let pending = try #require(model.pendingDeletion)
        #expect(pending.requestedDiveID == first.diveID)
        #expect(pending.confirmationMessage.contains("import it again"))
        #expect(try await store.dive(id: first.diveID) != nil)

        model.cancelDeletion()
        #expect(model.pendingDeletion == nil)
        #expect(try await store.dive(id: first.diveID) != nil)
        #expect(try loadedRows(model).count == 2)
    }

    @Test("Log: confirming deletes the dive and reloads the list")
    func logConfirmDeletes() async throws {
        let (store, first, second) = try await makeStoreWithTwoDives()
        let model = logModel(store)
        await model.reload()
        await model.requestDeletion(of: first.diveID)
        let plan = try #require(model.pendingDeletion)
        // The dialog's binding clears the pending plan as it dismisses, before
        // the Delete action's task runs; confirming must not depend on it.
        model.cancelDeletion()

        await model.confirmDeletion(plan)

        #expect(model.pendingDeletion == nil)
        #expect(model.errorMessage == nil)
        #expect(model.statusMessage == "Dive deleted")
        #expect(try await store.dive(id: first.diveID) == nil)
        #expect(try await store.sourceRecord(id: first.sourceID) == nil)
        #expect(try loadedRows(model).map(\.diveID) == [second.diveID])
    }

    @Test("Log: a merged dive's confirmation names the group it deletes")
    func logMergedConfirmationNamesGroup() async throws {
        let (store, first, second) = try await makeStoreWithTwoDives()
        let merged = try await DiveEditingService(store: store)
            .merge(diveIDs: [first.diveID, second.diveID]).mergedDive
        let model = logModel(store)
        await model.reload()

        await model.requestDeletion(of: merged.id)

        let message = try #require(model.pendingDeletion).confirmationMessage
        #expect(message.contains("merged from 2 dives"))
    }

    @Test("Detail: confirming deletes the dive and reports it deleted")
    func detailConfirmDeletes() async throws {
        let (store, first, second) = try await makeStoreWithTwoDives()
        let model = DiveDetailViewModel(
            store: store,
            editingService: DiveEditingService(store: store),
            diveID: first.diveID,
            calendar: diveUITestCalendar(),
            locale: diveUITestLocale(),
            now: { diveUITestReference }
        )
        await model.reload()

        await model.requestDeletion()
        #expect(model.pendingDeletion != nil)
        model.cancelDeletion()
        #expect(model.pendingDeletion == nil)
        #expect(try await store.dive(id: first.diveID) != nil)
        #expect(model.didDeleteDive == false)

        await model.requestDeletion()
        let plan = try #require(model.pendingDeletion)
        model.cancelDeletion()
        await model.confirmDeletion(plan)

        #expect(model.didDeleteDive)
        #expect(model.deletedDiveIDs == [first.diveID])
        #expect(model.errorMessage == nil)
        #expect(try await store.dive(id: first.diveID) == nil)
        #expect(try await store.dive(id: second.diveID) != nil)
    }

    @Test("Log: removing deleted rows updates the list without a reload")
    func logRemovesRowsWithoutReload() async throws {
        let (store, first, second) = try await makeStoreWithTwoDives()
        let model = logModel(store)
        await model.reload()

        model.removeRows(for: [first.diveID])

        #expect(try loadedRows(model).map(\.diveID) == [second.diveID])
    }

    private func loadedRows(_ model: DiveLogViewModel) throws -> [DiveLogRowPresentation] {
        try #require(model.state.content).rows
    }
}
