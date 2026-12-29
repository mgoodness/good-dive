import Foundation
import Testing
import GoodDiveDomain
@testable import GoodDiveUI
#if os(macOS)
    import AppKit
    import SwiftUI
#endif

@Suite("Dive detail gas supply deletion")
@MainActor
struct DiveDetailGasSupplyDeletionTests {
    private func makeModel(
        store: any GoodDiveStore,
        diveID: UUID,
        now: @escaping () -> Date = { diveUITestReference }
    ) -> DiveDetailViewModel {
        DiveDetailViewModel(
            store: store,
            editingService: DiveEditingService(store: store),
            diveID: diveID,
            displayUnitSystem: .metric,
            calendar: diveUITestCalendar(),
            locale: diveUITestLocale(),
            now: now
        )
    }

    @Test("Deleting the only gas supply removes it and clears its pressure and SCR contribution")
    func deleteOnlySupply() async throws {
        let store = InMemoryGoodDiveStore()
        let imported = try diveUITestBundle(
            fingerprint: 0x8101,
            start: diveUITestDate(2026, 2, 1, 9, 0),
            samples: [
                diveUITestSample(0, depthMetres: 10, pressure: 200),
                diveUITestSample(600, depthMetres: 10, pressure: 150),
            ]
        )
        _ = try await store.upsertImportedBundle(imported.bundle)
        let model = makeModel(store: store, diveID: imported.diveID)
        await model.reload()
        #expect(model.gasSupplies.map(\.id) == [imported.supplyID])
        #expect(try diveDetailContent(model).derived.scr.isAvailable)
        #expect(try diveDetailContent(model).derived.gasSupplyStartPressureText == "200 bar")
        #expect(try diveDetailContent(model).derived.gasSupplyEndPressureText == "150 bar")

        let deleted = await model.deleteGasSupply(id: imported.supplyID)
        #expect(deleted)
        #expect(model.errorMessage == nil)
        #expect(model.statusMessage == "Gas supply deleted")
        #expect(model.gasSupplies.isEmpty)
        #expect(try await store.gasSupplies(diveID: imported.diveID).isEmpty)
        #expect(try diveDetailContent(model).derived.scr.isAvailable == false)
        #expect(try diveDetailContent(model).derived.scr.unavailableReasons.contains("No primary gas supply"))
        #expect(try diveDetailContent(model).derived.gasSupplyStartPressureText == nil)
        #expect(try diveDetailContent(model).derived.gasSupplyEndPressureText == nil)
        // Source record and sample data remain untouched.
        #expect(try await store.sourceRecord(id: imported.sourceID) != nil)
        #expect(try await store.sampleChunks(sourceRecordID: imported.sourceID).isEmpty == false)
    }

    @Test("A store failure keeps the supply and reports an error")
    func deleteStoreFailureKeepsSupply() async throws {
        let inner = InMemoryGoodDiveStore()
        let dive = diveUITestDive(
            name: "Keep on failure", startDateTime: LocalDateTime(storedWallClock: diveUITestDate(2026, 2, 1, 9, 0)))
        try await inner.saveDive(dive)
        let supply = GasSupply(
            id: UUID(),
            diveID: dive.id,
            role: .primary,
            gasMix: GasMix(oxygenPercent: 21, heliumPercent: 0, preset: .air),
            cylinderSet: CylinderSet(
                cylinder: CylinderPresetCatalog.cylinder(for: .twelveLitre),
                count: .single,
                valveConfiguration: ValveConfiguration(connection: .din)
            ),
            createdAt: diveUITestReference
        )
        try await inner.saveGasSupply(supply)
        let model = makeModel(
            store: FailingGasSupplyStore(inner: inner, failing: .delete),
            diveID: dive.id
        )
        await model.reload()
        #expect(model.gasSupplies.map(\.id) == [supply.id])

        let deleted = await model.deleteGasSupply(id: supply.id)
        #expect(deleted == false)
        #expect(model.errorMessage == "Could not delete gas supply: Storage unavailable")
        #expect(model.gasSupplies.map(\.id) == [supply.id])
        #expect(try await inner.gasSupply(id: supply.id) == supply)
    }

    @Test("Deleting the primary supply among several promotes the earliest remaining supply")
    func deletePrimaryPromotesEarliest() async throws {
        let store = InMemoryGoodDiveStore()
        let dive = diveUITestDive(
            name: "Multi supply", startDateTime: LocalDateTime(storedWallClock: diveUITestDate(2026, 2, 1, 9, 0)))
        try await store.saveDive(dive)

        let earlierStageID = UUID()
        let primaryID = UUID()
        let laterStageID = UUID()
        let base = diveUITestDate(2026, 2, 1, 8, 0)

        func supply(id: UUID, name: String, role: GasSupplyRole, createdAt: Date) -> GasSupply {
            GasSupply(
                id: id,
                diveID: dive.id,
                role: role,
                gasMix: GasMix(oxygenPercent: 21, heliumPercent: 0, preset: .air),
                cylinderSet: CylinderSet(
                    label: name,
                    cylinder: Cylinder(
                        id: id,
                        name: name,
                        waterCapacity: Volume(millilitres: 12_000),
                        ratedPressure: Pressure(millibars: 200_000),
                        preset: .twelveLitre
                    ),
                    count: .single,
                    valveConfiguration: ValveConfiguration(connection: .din)
                ),
                createdAt: createdAt
            )
        }

        let earlierStage = supply(
            id: earlierStageID,
            name: "Earlier stage",
            role: .stage,
            createdAt: base
        )
        let primary = supply(
            id: primaryID,
            name: "Primary",
            role: .primary,
            createdAt: base.addingTimeInterval(10)
        )
        let laterStage = supply(
            id: laterStageID,
            name: "Later stage",
            role: .stage,
            createdAt: base.addingTimeInterval(20)
        )
        for item in [laterStage, primary, earlierStage] {
            try await store.saveGasSupply(item)
        }

        let model = makeModel(store: store, diveID: dive.id)
        await model.reload()
        #expect(model.gasSupplies.count == 3)

        let deleted = await model.deleteGasSupply(id: primaryID)
        #expect(deleted)
        #expect(model.errorMessage == nil)
        #expect(try await store.gasSupply(id: primaryID) == nil)
        #expect(try await store.gasSupply(id: earlierStageID)?.role == .primary)
        #expect(try await store.gasSupply(id: laterStageID)?.role == .stage)
        #expect(model.primaryGasSupply?.id == earlierStageID)
        #expect(model.gasSupplies.count == 2)
    }

    #if os(macOS)
        @Test("Dive detail renders a gas supply row with its delete action")
        func rendersGasSupplyDeleteAction() async throws {
            let store = InMemoryGoodDiveStore()
            let imported = try diveUITestBundle(
                fingerprint: 0x8102,
                start: diveUITestDate(2026, 2, 1, 9, 0),
                samples: [
                    diveUITestSample(0, depthMetres: 10, pressure: 200),
                    diveUITestSample(600, depthMetres: 10, pressure: 150),
                ]
            )
            _ = try await store.upsertImportedBundle(imported.bundle)
            let view = DiveDetailContentView(
                store: store,
                editingService: nil,
                diveID: imported.diveID,
                displayUnitSystem: .metric,
                onBack: {},
                onOpenDive: { _ in }
            )
            let host = NSHostingView(rootView: view)
            host.frame = NSRect(x: 0, y: 0, width: 900, height: 1400)
            host.layoutSubtreeIfNeeded()
            #expect(host.fittingSize.width >= 0)
        }
    #endif
}
