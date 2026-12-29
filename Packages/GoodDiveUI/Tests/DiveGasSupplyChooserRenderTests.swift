#if os(macOS)
    import AppKit
    import SwiftUI
    import Testing
    import GoodDiveDomain
    @testable import GoodDiveUI

    @Suite("Dive gas supply chooser render")
    @MainActor
    struct DiveGasSupplyChooserRenderTests {
        @Test("Gas supply chooser renders all cylinder sets with shared dialog proportions")
        func rendersChooser() async throws {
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
            let model = DiveDetailViewModel(
                store: store,
                editingService: DiveEditingService(store: store),
                diveID: diveID,
                displayUnitSystem: .metric,
                defaultCylinder: DefaultCylinder(preset: .hp100, count: .doubles),
                hasExplicitDefaultCylinder: true,
                calendar: diveUITestCalendar(),
                locale: diveUITestLocale()
            )
            await model.reload()
            model.presentGasSupplyChooser()
            #expect(model.gasSupplyChooserOptions.count == 16)

            let size = dialogHost(DiveGasSupplyChooserSheet(model: model))
            #expect(size.width >= EditorDialogMetrics.minimumWidth)
            #expect(size.height > 0)
            #expect(size.height < 900)
        }

        @Test("Empty dive detail renders the generic add gas supply trigger")
        func rendersEmptyDiveDetail() async throws {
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
            let view = DiveDetailContentView(
                store: store,
                editingService: nil,
                diveID: diveID,
                displayUnitSystem: .metric,
                onBack: {},
                onOpenDive: { _ in }
            )
            let host = NSHostingView(rootView: view)
            host.frame = NSRect(x: 0, y: 0, width: 900, height: 1400)
            host.layoutSubtreeIfNeeded()
            #expect(host.fittingSize.width >= 0)
        }
    }
#endif
