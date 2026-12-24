import Foundation
import SwiftUI
import Testing
import GoodDiveDomain
@testable import GoodDiveUI

@Suite("App shell views and seams")
@MainActor
struct AppShellViewTests {
    @Test("Environment injects a GoodDiveStore abstraction")
    func environmentStoreInjection() async throws {
        var environment = EnvironmentValues()
        let store = InMemoryGoodDiveStore()
        environment.goodDiveStore = store

        let dive = Dive(id: UUID(), createdAt: Date(timeIntervalSince1970: 0))
        try await environment.goodDiveStore.saveDive(dive)
        #expect(try await store.dive(id: dive.id) == dive)

        let fresh = EnvironmentValues()
        #expect(try await fresh.goodDiveStore.dives().isEmpty)
    }

    @Test("Environment exposes an export archive service seam")
    func environmentExportServiceInjection() async {
        var environment = EnvironmentValues()
        #expect(environment.exportArchiveService is UnavailableExportArchiveService)
        environment.exportArchiveService = StubExportService()
        let url = try? await environment.exportArchiveService.exportArchive()
        #expect(url == URL(fileURLWithPath: "/tmp/archive.zip"))
    }

    @Test("Body mass display converts for presentation without rewriting storage")
    func bodyMassDisplay() async throws {
        let store = InMemoryGoodDiveStore()
        let model = AppShellViewModel(store: store)
        await model.load()

        await model.setBodyMass(EnteredMass(value: 190, unit: .pounds))
        #expect(Decimal(string: model.bodyMassDisplayText) == Decimal(string: "86.2"))

        await model.setDisplayUnitSystem(.imperial)
        #expect(Decimal(string: model.bodyMassDisplayText) == Decimal(190))
        #expect(try await store.settings()?.bodyMass?.unit == .pounds)

        await model.setDisplayUnitSystem(.metric)
        #expect(Decimal(string: model.bodyMassDisplayText) == Decimal(string: "86.2"))
        #expect(try await store.settings()?.bodyMass?.unit == .pounds)

        await model.setBodyMass(nil)
        #expect(model.bodyMassDisplayText.isEmpty)
    }

    @Test("Planning SCR display reflects the stored value")
    func planningSCRDisplay() async {
        let model = AppShellViewModel(store: InMemoryGoodDiveStore())
        await model.load()
        #expect(model.planningSCRDisplayText.isEmpty)

        await model.setPlanningSCR(SCR(value: Decimal(20), unitSystem: .metric))
        #expect(Decimal(string: model.planningSCRDisplayText) == Decimal(20))

        await model.setPlanningSCR(nil)
        #expect(model.planningSCRDisplayText.isEmpty)
    }

    @Test("Root view constructs for every platform and section with the in-memory store")
    func rootViewConstructsForAllPlatforms() {
        let store = InMemoryGoodDiveStore()
        for platform in [AppPlatform.macOS, .iPad, .iPhone] {
            for section in AppSection.allCases {
                _ = GoodDiveRootView(
                    store: store,
                    platform: platform,
                    syncStatus: .localOnly,
                    initialSection: section
                )
            }
        }
    }

    @Test("Previews use an offline in-memory store")
    func previewsAreOfflineSafe() async throws {
        let store = PreviewFixtures.store()
        #expect(try await store.dives().isEmpty)
        #expect(try await store.settings() == nil)
        _ = GoodDiveRootView(store: store, platform: .iPhone)
    }

    @Test("Settings and sync chip views construct with environment dependencies")
    func screenViewsConstruct() {
        let store = InMemoryGoodDiveStore()
        let model = AppShellViewModel(
            store: store,
            syncStatus: .synced(lastSynced: Date(timeIntervalSince1970: 1_000))
        )
        let screens: [AnyView] = [
            AnyView(DiveLogScreen()),
            AnyView(DiveDetailScreen(diveID: UUID())),
            AnyView(EquipmentAndWeightsScreen()),
            AnyView(GasPlanScreen()),
            AnyView(ImportScreen()),
            AnyView(SettingsScreen()),
            AnyView(SyncStatusChip(status: .localOnly)),
        ]
        for screen in screens {
            _ = screen
                .environment(model)
                .environment(\.goodDiveStore, store)
        }
    }

    @Test("Tab bar includes the four primary sections plus Settings")
    func tabBarSections() {
        #expect(AppSection.tabBarSections == [
            .diveLog,
            .equipmentAndWeights,
            .gasPlan,
            .importDives,
            .settings,
        ])
    }
}

private struct StubExportService: ExportArchiveService {
    func exportArchive() async throws -> URL {
        URL(fileURLWithPath: "/tmp/archive.zip")
    }
}
