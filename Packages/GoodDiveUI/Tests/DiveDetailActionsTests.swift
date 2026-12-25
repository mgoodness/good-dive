import Foundation
import Testing
import GoodDiveDomain
@testable import GoodDiveUI

private func actionSplitStream() -> [DiveSample] {
    var samples: [DiveSample] = []
    samples.append(diveUITestSample(10, depthMetres: 2))
    samples.append(diveUITestSample(20, depthMetres: 2))
    samples.append(diveUITestSample(30, depthMetres: 2))
    for second in stride(from: 40, through: 100, by: 10) {
        samples.append(diveUITestSample(Int64(second), depthMetres: 0))
    }
    samples.append(diveUITestSample(110, depthMetres: 3))
    samples.append(diveUITestSample(120, depthMetres: 3))
    samples.append(diveUITestSample(130, depthMetres: 3))
    return samples
}

@Suite("Dive detail split, merge and undo actions")
@MainActor
struct DiveDetailActionsTests {
    @Test("Only valid split points are exposed and split followed by unsplit restores the dive")
    func splitAndUnsplit() async throws {
        let store = InMemoryGoodDiveStore()
        let imported = try diveUITestBundle(
            fingerprint: 0x3001,
            start: diveUITestReference,
            samples: actionSplitStream()
        )
        _ = try await store.upsertImportedBundle(imported.bundle)
        let service = DiveEditingService(store: store, now: { diveUITestReference.addingTimeInterval(500) })
        let model = DiveDetailViewModel(
            store: store,
            editingService: service,
            diveID: imported.diveID,
            calendar: diveUITestCalendar(),
            timeZone: diveUITestUTC(),
            locale: diveUITestLocale()
        )
        await model.reload()
        #expect(model.canSplit == true)
        #expect(try diveDetailContent(model).splitCandidates.count == 1)
        let candidate = try diveDetailContent(model).splitCandidates[0]
        #expect(candidate.title == "Split at 1:50")
        #expect(candidate.detailText == "Surface interval 1:00 · 3 samples before, 3 after")
        #expect(model.canUndo == false)

        await model.split(at: candidate.candidate)
        #expect(model.errorMessage == nil)
        #expect(try await store.dives().count == 2)
        #expect(model.canUndo == true)
        #expect(try diveDetailContent(model).undoKind == .split)
        #expect(model.undoActionTitle == "Unsplit")

        await model.requestUndo()
        #expect(model.pendingUndoConfirmation == nil)
        #expect(try await store.dives().count == 1)
        #expect(try diveDetailContent(model).undoKind == nil)
        #expect(model.errorMessage == nil)
    }

    @Test("Unsplit warns when a half was edited and discards edits only after confirmation")
    func unsplitEditConfirmation() async throws {
        let store = InMemoryGoodDiveStore()
        let imported = try diveUITestBundle(
            fingerprint: 0x3002,
            start: diveUITestReference,
            samples: actionSplitStream()
        )
        _ = try await store.upsertImportedBundle(imported.bundle)
        let service = DiveEditingService(store: store, now: { diveUITestReference.addingTimeInterval(500) })
        let model = DiveDetailViewModel(
            store: store,
            editingService: service,
            diveID: imported.diveID,
            calendar: diveUITestCalendar(),
            timeZone: diveUITestUTC(),
            locale: diveUITestLocale()
        )
        await model.reload()
        let candidate = try #require(try diveDetailContent(model).splitCandidates.first)
        await model.split(at: candidate.candidate)
        let secondHalfID = try #require(
            try await store.dives().map(\.id).first { $0 != imported.diveID }
        )
        var edited = try #require(try await store.dive(id: secondHalfID))
        edited.name = "Edited half"
        edited.logbookRevision += 1
        try await store.saveDive(edited)

        await model.requestUndo()
        let pending = try #require(model.pendingUndoConfirmation)
        #expect(pending.kind == .split)
        #expect(pending.message.contains("discard edits"))
        #expect(try await store.dives().count == 2)

        model.cancelUndoConfirmation()
        #expect(model.pendingUndoConfirmation == nil)
        #expect(try await store.dives().count == 2)

        await model.requestUndo()
        #expect(model.pendingUndoConfirmation != nil)
        await model.confirmPendingUndo()
        #expect(model.pendingUndoConfirmation == nil)
        #expect(try await store.dives().count == 1)
        #expect(try await store.dive(id: imported.diveID)?.name == imported.dive.name)
    }
    @Test("Merge requires two selected dives and unmerge warns when the merged dive was edited")
    func mergeAndUnmerge() async throws {
        let store = InMemoryGoodDiveStore()
        let startA = diveUITestDate(2026, 1, 15, 9, 0)
        let startB = diveUITestDate(2026, 1, 15, 10, 0)
        var diveA = diveUITestDive(name: "First", startTime: startA)
        var diveB = diveUITestDive(name: "Second", startTime: startB)
        let importedA = try diveUITestBundle(
            fingerprint: 0x3101,
            start: startA,
            samples: [
                diveUITestSample(0, depthMetres: 10, pressure: 200),
                diveUITestSample(600, depthMetres: 12, pressure: 160),
            ],
            dive: diveA
        )
        diveA = importedA.dive
        _ = try await store.upsertImportedBundle(importedA.bundle)
        let importedB = try diveUITestBundle(
            fingerprint: 0x3102,
            start: startB,
            samples: [
                diveUITestSample(0, depthMetres: 8, pressure: 190),
                diveUITestSample(300, depthMetres: 9, pressure: 165),
            ],
            dive: diveB
        )
        diveB = importedB.dive
        _ = try await store.upsertImportedBundle(importedB.bundle)

        let service = DiveEditingService(store: store)
        let model = DiveDetailViewModel(
            store: store,
            editingService: service,
            diveID: importedB.diveID,
            calendar: diveUITestCalendar(),
            timeZone: diveUITestUTC(),
            locale: diveUITestLocale()
        )
        await model.reload()
        #expect(try diveDetailContent(model).mergeChoices.count == 2)
        #expect(model.canMergeSelection == false)
        await model.mergeSelected()
        #expect(model.errorMessage == "Select at least two dives to merge")
        #expect(try await store.dives().count == 2)

        model.toggleMergeSelection(importedA.diveID)
        #expect(model.canMergeSelection == true)
        await model.mergeSelected()
        #expect(model.errorMessage == nil)
        #expect(try await store.dives().count == 1)
        #expect(try await store.dive(id: importedA.diveID) != nil)
        #expect(model.replacementDiveID == importedA.diveID)
        #expect(model.statusMessage?.contains("Merged 2") == true)

        let mergedModel = DiveDetailViewModel(
            store: store,
            editingService: service,
            diveID: importedA.diveID,
            calendar: diveUITestCalendar(),
            timeZone: diveUITestUTC(),
            locale: diveUITestLocale()
        )
        await mergedModel.reload()
        #expect(try diveDetailContent(mergedModel).undoKind == .merge)
        #expect(mergedModel.undoActionTitle == "Unmerge")

        var editedMerged = try #require(try await store.dive(id: importedA.diveID))
        editedMerged.name = "Merged edited"
        editedMerged.logbookRevision += 1
        try await store.saveDive(editedMerged)

        await mergedModel.requestUndo()
        let pending = try #require(mergedModel.pendingUndoConfirmation)
        #expect(pending.kind == .merge)
        #expect(pending.message.contains("discard edits"))
        #expect(try await store.dives().count == 1)
        mergedModel.cancelUndoConfirmation()
        #expect(mergedModel.pendingUndoConfirmation == nil)
        await mergedModel.requestUndo()
        await mergedModel.confirmPendingUndo()
        #expect(mergedModel.pendingUndoConfirmation == nil)
        #expect(try await store.dives().count == 2)
        #expect(try await store.dive(id: importedA.diveID)?.name == "First")
        #expect(try await store.dive(id: importedB.diveID)?.name == "Second")
    }
}
