#if os(macOS)
    import AppKit
    import SwiftUI
    import Testing
    import GoodDiveDomain
    @testable import GoodDiveUI

    @Suite("Equipment and weights headless render")
    @MainActor
    struct EquipmentWeightsViewRenderTests {
        @Test("Equipment screen and dive lookup panel render without crashing")
        func rendersEquipmentScreenAndDiveLookup() async throws {
            let store = InMemoryGoodDiveStore()
            try await store.saveSettings(AppSettings(displayUnitSystem: .metric))
            let configuration = EquipmentConfiguration(
                createdAt: Date(timeIntervalSince1970: 0),
                name: "D12 · Drysuit · Steel plate",
                cylinderSet: CylinderSet(
                    cylinder: Cylinder(
                        name: "12 L",
                        waterCapacity: Volume(millilitres: 12_000),
                        ratedPressure: Pressure(millibars: 200_000),
                        preset: .twelveLitre
                    ),
                    count: .doubles,
                    valveConfiguration: ValveConfiguration(connection: .din, hasIsolationManifold: true)
                ),
                exposureSuit: ExposureSuit(kind: .drysuit),
                rig: Rig(backplateMaterial: .stainlessSteel)
            )
            try await store.saveEquipmentConfiguration(configuration)
            let date = Date(timeIntervalSince1970: 300)
            let check = WeightCheck(
                createdAt: date,
                dateTime: date,
                linkedDiveID: UUID(),
                equipmentConfigurationID: configuration.id,
                waterType: .salt,
                totalWeight: Mass(grams: 14_000),
                distribution: WeightDistribution(
                    ditchable: Mass(grams: 4_000),
                    backplate: Mass(grams: 4_000),
                    trimPockets: Mass(grams: 6_000)
                ),
                tankGasState: .reserve,
                outcome: .neutral(stopDepth: Depth(millimetres: 5_000), reserveGas: Pressure(millibars: 50_000))
            )
            try await store.saveWeightCheck(check)
            let dive = Dive(
                id: check.linkedDiveID!,
                createdAt: date,
                startDateTime: LocalDateTime(storedWallClock: date),
                waterType: .salt,
                equipmentConfigurationID: configuration.id,
                weightCheckID: check.id
            )
            try await store.saveDive(dive)
            let shell = AppShellViewModel(store: store, initialSection: .equipmentAndWeights)
            await shell.load()

            let screen = NSHostingView(
                rootView: EquipmentAndWeightsScreen()
                    .environment(shell)
                    .environment(\.goodDiveStore, store)
            )
            screen.frame = NSRect(x: 0, y: 0, width: 1180, height: 740)
            screen.layoutSubtreeIfNeeded()
            #expect(screen.fittingSize.width >= 0)

            let lookup = NSHostingView(
                rootView: DiveWeightCheckLookupPanel(dive: dive, check: check)
                    .environment(shell)
                    .environment(\.goodDiveStore, store)
            )
            lookup.frame = NSRect(x: 0, y: 0, width: 392, height: 800)
            lookup.layoutSubtreeIfNeeded()
            #expect(lookup.fittingSize.width >= 0)
        }

        @Test("New and edit configuration sheets render with shared dialog proportions")
        func rendersConfigurationEditorSheets() async throws {
            let store = InMemoryGoodDiveStore()
            try await store.saveSettings(AppSettings(displayUnitSystem: .metric))
            let configuration = EquipmentConfiguration(
                createdAt: Date(timeIntervalSince1970: 0),
                name: "D12 · Drysuit · Steel plate",
                cylinderSet: CylinderSet(
                    cylinder: Cylinder(
                        name: "12 L",
                        waterCapacity: Volume(millilitres: 12_000),
                        ratedPressure: Pressure(millibars: 200_000),
                        preset: .twelveLitre
                    ),
                    count: .doubles,
                    valveConfiguration: ValveConfiguration(connection: .din, hasIsolationManifold: true)
                ),
                exposureSuit: ExposureSuit(
                    kind: .drysuit,
                    undergarment: Undergarment(name: "Thermal", thicknessMillimetres: 400)
                ),
                rig: Rig(
                    name: "Halcyon DIR",
                    backplateMaterial: .stainlessSteel,
                    wing: "Eclipse 30",
                    harness: "DIR harness"
                ),
                accessories: [Accessory(name: "Halcyon Explorer 9", category: .canisterLight)]
            )
            try await store.saveEquipmentConfiguration(configuration)
            let model = EquipmentWeightsViewModel(store: store)
            await model.load()

            let newSize = dialogHost(EquipmentConfigurationEditorSheet(model: model, editing: nil))
            let editSize = dialogHost(
                EquipmentConfigurationEditorSheet(model: model, editing: configuration)
            )

            let minimumWidth = EquipmentConfigurationEditorSheet.dialogMinimumWidth
            #expect(minimumWidth >= 460 && minimumWidth <= 520)
            #expect(newSize.width >= minimumWidth)
            #expect(editSize.width >= minimumWidth)
            #expect(newSize.height > 0)
            #expect(editSize.height > 0)
            #expect(newSize.height < 900)
            #expect(editSize.height < 900)
        }
    }
#endif
