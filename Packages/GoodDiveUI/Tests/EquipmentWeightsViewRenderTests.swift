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
                trimPockets: Mass(grams: 6_000),
                ankleOther: Mass(grams: 0)
            ),
            tankGasState: .reserve,
            outcome: .neutral(stopDepth: Depth(millimetres: 5_000), reserveGas: Pressure(millibars: 50_000))
        )
        try await store.saveWeightCheck(check)
        let dive = Dive(
            id: check.linkedDiveID!,
            createdAt: date,
            startTime: date,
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
}
#endif
