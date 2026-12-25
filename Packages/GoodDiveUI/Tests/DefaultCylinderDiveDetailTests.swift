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
        defaultCylinder: DefaultCylinder = .fallback
    ) -> DiveDetailViewModel {
        DiveDetailViewModel(
            store: store,
            editingService: DiveEditingService(store: store),
            diveID: diveID,
            displayUnitSystem: displayUnitSystem,
            defaultCylinder: defaultCylinder,
            calendar: diveUITestCalendar(),
            timeZone: diveUITestUTC(),
            locale: diveUITestLocale()
        )
    }

    @Test("empty dive adds the configured default cylinder set and labels the action with it")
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
            defaultCylinder: DefaultCylinder(preset: .twelveLitre, count: .doubles)
        )
        await model.reload()
        #expect(model.gasSupplies.isEmpty)
        #expect(model.addGasSupplyTitle == "Add D12 (24 L) gas supply")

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
            defaultCylinder: shell.settings.defaultCylinder
        )
        await model.reload()
        #expect(model.addGasSupplyTitle == "Add DHP100 (25.8 L) gas supply")

        let supplyID = try #require(await model.addGasSupply())
        let supply = try #require(try await store.gasSupply(id: supplyID))
        #expect(supply.cylinderSet.cylinder.preset == .hp100)
        #expect(supply.cylinderSet.count == .doubles)
    }

    @Test("fallback default is 12 L single and labels follow the display unit system")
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
        #expect(metric.addGasSupplyTitle == "Add 12 L gas supply")

        let imperial = makeModel(
            store: store,
            diveID: diveID,
            displayUnitSystem: .imperial,
            defaultCylinder: DefaultCylinder(preset: .al80, count: .doubles)
        )
        await imperial.reload()
        #expect(imperial.addGasSupplyTitle == "Add D80 (160 ft³) gas supply")
    }
}
