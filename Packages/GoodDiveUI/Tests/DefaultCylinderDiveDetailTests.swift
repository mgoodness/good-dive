import Foundation
import Testing
import GoodDiveDomain
@testable import GoodDiveUI

@Suite("Dive detail default cylinder gas supply")
@MainActor
struct DefaultCylinderDiveDetailTests {
    private func makeModel(
        store: any GoodDiveStore,
        diveID: UUID,
        displayUnitSystem: UnitSystem = .metric,
        defaultCylinder: DefaultCylinder = .fallback,
        hasExplicitDefaultCylinder: Bool = false
    ) -> DiveDetailViewModel {
        DiveDetailViewModel(
            store: store,
            editingService: DiveEditingService(store: store),
            diveID: diveID,
            displayUnitSystem: displayUnitSystem,
            defaultCylinder: defaultCylinder,
            hasExplicitDefaultCylinder: hasExplicitDefaultCylinder,
            calendar: diveUITestCalendar(),
            timeZone: diveUITestUTC(),
            locale: diveUITestLocale()
        )
    }

    @Test("empty dive adds the configured default cylinder set and uses a generic add trigger")
    func addsConfiguredDefaultCylinder() async throws {
        let store = InMemoryGoodDiveStore()
        let diveID = UUID()
        let manual = Dive(
            id: diveID,
            identityKind: .manual,
            sourceRecordIDs: [],
            createdAt: diveUITestReference,
            startTime: diveUITestReference,
            unitSystem: .metric,
            waterType: .fresh,
            name: "Manual dive"
        )
        try await store.saveDive(manual)
        let model = makeModel(
            store: store,
            diveID: diveID,
            displayUnitSystem: .metric,
            defaultCylinder: DefaultCylinder(preset: .twelveLitre, count: .doubles),
            hasExplicitDefaultCylinder: true
        )
        await model.reload()
        #expect(model.gasSupplies.isEmpty)
        #expect(model.addGasSupplyTitle == "Add gas supply")

        let supplyID = try #require(await model.addGasSupply())
        let supply = try #require(try await store.gasSupply(id: supplyID))
        #expect(supply.diveID == diveID)
        #expect(supply.role == .primary)
        #expect(supply.cylinderSet.cylinder.preset == .twelveLitre)
        #expect(supply.cylinderSet.count == .doubles)
        #expect(supply.cylinderSet.valveConfiguration == ValveConfiguration(connection: .din))
        #expect(supply.gasMix == GasMix(oxygenPercent: 21, heliumPercent: 0, preset: .air))
    }

    @Test("changing the default cylinder through settings drives the dive detail add action")
    func settingsPathDrivesDiveDetail() async throws {
        let store = InMemoryGoodDiveStore()
        let diveID = UUID()
        try await store.saveDive(
            Dive(
                id: diveID,
                identityKind: .manual,
                createdAt: diveUITestReference,
                name: "Manual dive"
            )
        )
        let shell = AppShellViewModel(store: store)
        await shell.load()
        await shell.setDefaultCylinder(DefaultCylinder(preset: .hp100, count: .doubles))

        let model = makeModel(
            store: store,
            diveID: diveID,
            displayUnitSystem: .metric,
            defaultCylinder: shell.settings.defaultCylinder,
            hasExplicitDefaultCylinder: shell.settings.hasExplicitDefaultCylinder
        )
        await model.reload()
        #expect(model.addGasSupplyTitle == "Add gas supply")

        let supplyID = try #require(await model.addGasSupply())
        let supply = try #require(try await store.gasSupply(id: supplyID))
        #expect(supply.cylinderSet.cylinder.preset == .hp100)
        #expect(supply.cylinderSet.count == .doubles)
    }

    @Test("fallback default is 12 L single and chooser labels follow the display unit system")
    func defaultLabels() async throws {
        let store = InMemoryGoodDiveStore()
        let diveID = UUID()
        try await store.saveDive(
            Dive(
                id: diveID,
                identityKind: .manual,
                createdAt: diveUITestReference,
                name: "Manual dive"
            )
        )

        let metric = makeModel(store: store, diveID: diveID)
        await metric.reload()
        metric.presentGasSupplyChooser()
        #expect(metric.gasSupplyChooserSelection == DefaultCylinder(preset: .twelveLitre, count: .single))
        #expect(
            metric.gasSupplyChooserOptions.map { $0.displayLabel(unitSystem: metric.displayUnitSystem) }
                .contains("D12 (24 L)")
        )

        let imperial = makeModel(
            store: store,
            diveID: diveID,
            displayUnitSystem: .imperial,
            defaultCylinder: DefaultCylinder(preset: .al80, count: .doubles),
            hasExplicitDefaultCylinder: true
        )
        await imperial.reload()
        imperial.presentGasSupplyChooser()
        #expect(imperial.gasSupplyChooserSelection == DefaultCylinder(preset: .al80, count: .doubles))
        let labels = imperial.gasSupplyChooserOptions.map {
            $0.displayLabel(unitSystem: imperial.displayUnitSystem)
        }
        #expect(labels.contains("D80 (160 ft³)"))
        #expect(labels.contains("HP100 (100 ft³)"))
    }

    @Test("chooser lists every published preset as single and doubles and preselects the configured default")
    func chooserOptionsAndDefaultSelection() async throws {
        let store = InMemoryGoodDiveStore()
        let diveID = UUID()
        try await store.saveDive(
            Dive(
                id: diveID,
                identityKind: .manual,
                createdAt: diveUITestReference,
                name: "Manual dive"
            )
        )
        let model = makeModel(
            store: store,
            diveID: diveID,
            displayUnitSystem: .metric,
            defaultCylinder: DefaultCylinder(preset: .hp100, count: .doubles),
            hasExplicitDefaultCylinder: true
        )
        await model.reload()
        let expectedOptions = CylinderPresetCatalog.presetOrder.flatMap { preset in
            CylinderCount.allCases.map { DefaultCylinder(preset: preset, count: $0) }
        }
        #expect(model.gasSupplyChooserOptions == expectedOptions)
        #expect(model.gasSupplyChooserOptions.contains(DefaultCylinder(preset: .custom, count: .single)) == false)
        #expect(model.gasSupplyChooserOptions.count == 16)

        model.presentGasSupplyChooser()
        #expect(model.isGasSupplyChooserPresented)
        #expect(model.gasSupplyChooserSelection == DefaultCylinder(preset: .hp100, count: .doubles))

        model.cancelGasSupplyChooser()
        #expect(model.isGasSupplyChooserPresented == false)
        #expect(model.gasSupplies.isEmpty)
    }

    @Test("an explicit 12 L single default and the legacy fallback both preselect 12 L single")
    func chooserExplicitVersusLegacyFallback() async throws {
        let store = InMemoryGoodDiveStore()
        let diveID = UUID()
        try await store.saveDive(
            Dive(
                id: diveID,
                identityKind: .manual,
                createdAt: diveUITestReference,
                name: "Manual dive"
            )
        )
        let explicit = makeModel(
            store: store,
            diveID: diveID,
            defaultCylinder: .fallback,
            hasExplicitDefaultCylinder: true
        )
        await explicit.reload()
        explicit.presentGasSupplyChooser()
        #expect(explicit.gasSupplyChooserSelection == DefaultCylinder(preset: .twelveLitre, count: .single))

        let legacy = makeModel(
            store: store,
            diveID: diveID,
            defaultCylinder: DefaultCylinder(preset: .hp100, count: .doubles),
            hasExplicitDefaultCylinder: false
        )
        await legacy.reload()
        legacy.presentGasSupplyChooser()
        #expect(legacy.gasSupplyChooserSelection == DefaultCylinder(preset: .twelveLitre, count: .single))

        // The view model's own initializer default matches AppSettings'
        // non-explicit default, so an unreferenced defaultCylinder is ignored.
        let defaulted = DiveDetailViewModel(
            store: store,
            editingService: DiveEditingService(store: store),
            diveID: diveID,
            defaultCylinder: DefaultCylinder(preset: .hp100, count: .doubles),
            calendar: diveUITestCalendar(),
            timeZone: diveUITestUTC(),
            locale: diveUITestLocale()
        )
        await defaulted.reload()
        defaulted.presentGasSupplyChooser()
        #expect(defaulted.gasSupplyChooserSelection == .fallback)
    }

    @Test("chooser ignores an unavailable custom default and never confirms a custom cylinder set")
    func chooserCustomDefaultFallsBack() async throws {
        let store = InMemoryGoodDiveStore()
        let diveID = UUID()
        try await store.saveDive(
            Dive(
                id: diveID,
                identityKind: .manual,
                createdAt: diveUITestReference,
                name: "Manual dive"
            )
        )
        let model = makeModel(
            store: store,
            diveID: diveID,
            defaultCylinder: DefaultCylinder(preset: .custom, count: .doubles),
            hasExplicitDefaultCylinder: true
        )
        await model.reload()
        model.presentGasSupplyChooser()
        #expect(model.gasSupplyChooserSelection == .fallback)

        model.gasSupplyChooserSelection = DefaultCylinder(preset: .custom, count: .single)
        let supplyID = try #require(await model.confirmGasSupplyChooser())
        let supply = try #require(try await store.gasSupply(id: supplyID))
        #expect(supply.cylinderSet.cylinder.preset == .twelveLitre)
        #expect(supply.cylinderSet.count == .single)
    }

    @Test("confirming the chooser adds the selected preset and count")
    func confirmsSelectedPresetAndCount() async throws {
        let store = InMemoryGoodDiveStore()
        let diveID = UUID()
        try await store.saveDive(
            Dive(
                id: diveID,
                identityKind: .manual,
                createdAt: diveUITestReference,
                name: "Manual dive"
            )
        )
        let model = makeModel(
            store: store,
            diveID: diveID,
            displayUnitSystem: .metric,
            defaultCylinder: DefaultCylinder(preset: .hp100, count: .single),
            hasExplicitDefaultCylinder: true
        )
        await model.reload()
        model.presentGasSupplyChooser()
        model.gasSupplyChooserSelection = DefaultCylinder(preset: .lp104, count: .doubles)

        let supplyID = try #require(await model.confirmGasSupplyChooser())
        #expect(model.isGasSupplyChooserPresented == false)
        let supply = try #require(try await store.gasSupply(id: supplyID))
        #expect(supply.diveID == diveID)
        #expect(supply.role == .primary)
        #expect(supply.cylinderSet.cylinder.preset == .lp104)
        #expect(supply.cylinderSet.count == .doubles)
        #expect(supply.cylinderSet.valveConfiguration == ValveConfiguration(connection: .din))
        #expect(supply.gasMix == GasMix(oxygenPercent: 21, heliumPercent: 0, preset: .air))
        #expect(model.gasSupplies.map(\.id) == [supplyID])
    }

    @Test("cancelling or confirming without an open chooser adds no Gas supply")
    func cancelAndNoChooserAddNothing() async throws {
        let store = InMemoryGoodDiveStore()
        let diveID = UUID()
        try await store.saveDive(
            Dive(
                id: diveID,
                identityKind: .manual,
                createdAt: diveUITestReference,
                name: "Manual dive"
            )
        )
        let model = makeModel(store: store, diveID: diveID)
        await model.reload()

        #expect(await model.confirmGasSupplyChooser() == nil)
        #expect(try await store.gasSupplies(diveID: diveID).isEmpty)
        #expect(model.gasSupplies.isEmpty)

        model.presentGasSupplyChooser()
        model.gasSupplyChooserSelection = DefaultCylinder(preset: .al80, count: .doubles)
        model.cancelGasSupplyChooser()
        #expect(model.isGasSupplyChooserPresented == false)
        #expect(await model.confirmGasSupplyChooser() == nil)
        #expect(try await store.gasSupplies(diveID: diveID).isEmpty)
        #expect(model.gasSupplies.isEmpty)
        #expect(model.errorMessage == nil)
    }

    @Test("a store failure confirming the chooser leaves the empty state with an error")
    func confirmStoreFailureLeavesEmptyState() async throws {
        let inner = InMemoryGoodDiveStore()
        let diveID = UUID()
        try await inner.saveDive(
            Dive(
                id: diveID,
                identityKind: .manual,
                createdAt: diveUITestReference,
                name: "Manual dive"
            )
        )
        let model = makeModel(
            store: FailingGasSupplyStore(inner: inner, failing: .save),
            diveID: diveID
        )
        await model.reload()
        model.presentGasSupplyChooser()
        model.gasSupplyChooserSelection = DefaultCylinder(preset: .al80, count: .single)

        let supplyID = await model.confirmGasSupplyChooser()
        #expect(supplyID == nil)
        #expect(model.gasSupplies.isEmpty)
        #expect(model.isGasSupplyChooserPresented)
        #expect(try await inner.gasSupplies(diveID: diveID).isEmpty)
        #expect(model.errorMessage == "Could not add gas supply: Storage unavailable")
    }
}
