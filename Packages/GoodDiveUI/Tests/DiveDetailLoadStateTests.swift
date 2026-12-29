import Foundation
import Testing
import GoodDiveDomain
@testable import GoodDiveUI

private func diveDetailSplitStream() -> [DiveSample] {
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

@Suite("Dive detail load state")
@MainActor
struct DiveDetailLoadStateTests {
    @Test("Initial state is loading and every field action is unavailable")
    func initialStateAndActionsGated() async throws {
        let store = InMemoryGoodDiveStore()
        let imported = try diveUITestBundle(
            fingerprint: 0x6201,
            start: diveUITestReference,
            samples: diveDetailSplitStream()
        )
        _ = try await store.upsertImportedBundle(imported.bundle)
        let model = DiveDetailViewModel(
            store: store,
            editingService: DiveEditingService(store: store),
            diveID: imported.diveID,
            calendar: diveUITestCalendar(),
            locale: diveUITestLocale()
        )

        #expect(model.state.isInitialLoading)
        #expect(model.state.content == nil)
        #expect(!model.canEditLogbook)
        #expect(!model.canMerge)
        #expect(!model.canSplit)
        #expect(!model.canUndo)
        #expect(!model.canEditGasSupplies)
        #expect(!model.canEditWeightCheck)
    }

    @Test("Loaded state carries real presentation values and enables actions")
    func loadedStateEnablesActions() async throws {
        let store = InMemoryGoodDiveStore()
        let imported = try diveUITestBundle(
            fingerprint: 0x6202,
            start: diveUITestReference,
            samples: diveDetailSplitStream()
        )
        var dive = imported.dive
        dive.name = "Loaded dive"
        var bundle = imported.bundle
        bundle.dive = dive
        _ = try await store.upsertImportedBundle(bundle)
        let second = diveUITestDive(
            name: "Second dive",
            startDateTime: LocalDateTime(storedWallClock: diveUITestReference.addingTimeInterval(86_400))
        )
        try await store.saveDive(second)

        let model = DiveDetailViewModel(
            store: store,
            editingService: DiveEditingService(store: store),
            diveID: imported.diveID,
            calendar: diveUITestCalendar(),
            locale: diveUITestLocale()
        )
        await model.reload()

        let content = try #require(model.state.content)
        #expect(content.displayName == "Loaded dive")
        #expect(model.canEditLogbook)
        #expect(model.canMerge)
        #expect(model.canSplit)
        #expect(model.canEditGasSupplies)
        #expect(model.canEditWeightCheck)
        let candidate = try #require(content.splitCandidates.first)
        await model.split(at: candidate.candidate)
        #expect(model.canUndo)
        #expect(model.undoActionTitle == "Unsplit")
    }

    @Test("A failed initial load exposes an error instead of empty placeholders")
    func failedInitialLoad() async {
        let inner = InMemoryGoodDiveStore()
        let diveID = UUID()
        let store = FailingGasSupplyStore(inner: inner, failing: .readAll)
        let model = DiveDetailViewModel(
            store: store,
            editingService: DiveEditingService(store: store),
            diveID: diveID,
            calendar: diveUITestCalendar(),
            locale: diveUITestLocale()
        )
        await model.reload()

        #expect(model.state.content == nil)
        #expect(model.state.errorMessage == "Could not load dive: Storage unavailable")
        #expect(!model.canEditLogbook)
        #expect(!model.canEditGasSupplies)
        #expect(!model.canEditWeightCheck)
    }

    @Test("Reload after loaded keeps the previous content visible and never re-enters initial loading")
    func reloadKeepsLoadedContent() async throws {
        let inner = InMemoryGoodDiveStore()
        let failureSwitch = StoreReadFailureSwitch()
        let dive = diveUITestDive(
            name: "Kept loaded dive",
            startDateTime: LocalDateTime(storedWallClock: diveUITestReference)
        )
        try await inner.saveDive(dive)
        let store = FailingGasSupplyStore(
            inner: inner,
            failing: .save,
            readFailureSwitch: failureSwitch
        )
        let model = DiveDetailViewModel(
            store: store,
            editingService: DiveEditingService(store: store),
            diveID: dive.id,
            calendar: diveUITestCalendar(),
            locale: diveUITestLocale()
        )
        await model.reload()
        #expect(model.state.content?.displayName == "Kept loaded dive")

        await failureSwitch.setFailing(true)
        await model.reload()

        #expect(!model.state.isInitialLoading)
        #expect(model.state.content?.displayName == "Kept loaded dive")
        #expect(model.reloadErrorMessage == "Could not load dive: Storage unavailable")
    }
}

#if os(macOS)
    @Suite("Dive detail pre-load render")
    @MainActor
    struct DiveDetailPreLoadRenderTests {
        @Test("Pre-load dive detail renders the shared loading view and no field content or actions")
        func preLoadRendersLoadingOnly() {
            let store = InMemoryGoodDiveStore()
            let view = DiveDetailContentView(
                store: store,
                editingService: nil,
                diveID: UUID(),
                displayUnitSystem: .metric,
                onBack: {},
                onOpenDive: { _ in }
            )
            let text = renderedPDFText(view, size: CGSize(width: 900, height: 1400))

            #expect(text.contains(LoadingView.accessibilityLabel))
            #expect(!text.contains("Edit logbook"))
            #expect(!text.contains("Merge"))
            #expect(!text.contains("Duration"))
            #expect(!text.contains("Max depth"))
            #expect(!text.contains("Dive not found"))
            #expect(!text.contains("Metadata & logbook"))
        }

        @Test("Failed shell settings load shows the explicit error instead of dive detail data")
        func failedShellSettingsLoadShowsError() async {
            let inner = InMemoryGoodDiveStore()
            let store = FailingGasSupplyStore(inner: inner, failing: .readAll)
            let shell = AppShellViewModel(store: store)
            await shell.load()
            let view = DiveDetailScreen(diveID: UUID())
                .environment(shell)
                .environment(\.goodDiveStore, store)
            let text = renderedPDFText(view, size: CGSize(width: 900, height: 1400))

            #expect(text.contains("Could not load settings: Storage unavailable"))
            #expect(!text.contains("Edit logbook"))
            #expect(!text.contains("Duration"))
            #expect(!text.contains("Dive not found"))
        }
    }
#endif
