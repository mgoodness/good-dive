#if os(macOS)
    import AppKit
    import SwiftUI
    import Testing
    import GoodDiveDomain
    @testable import GoodDiveUI

    @Suite("Dive gas supply editor sheet render")
    @MainActor
    struct DiveGasSupplyEditorRenderTests {
        @Test("Gas supply editor sheet uses shared macOS dialog proportions")
        func usesSharedDialogProportions() {
            let size = dialogHost(sheet(draft: diveUITestGasSupplyDraft()))
            #expect(size.width >= EditorDialogMetrics.minimumWidth)
            #expect(size.height > 0)
            #expect(size.height < 900)
        }

        @Test("Gas supply editor sheet shows inline validation for invalid capacity or pressure")
        func showsInlineValidation() {
            let valid = dialogHost(sheet(draft: diveUITestGasSupplyDraft()))

            var invalidCapacity = diveUITestGasSupplyDraft()
            invalidCapacity.waterCapacityText = "0"
            let invalidCapacitySize = dialogHost(sheet(draft: invalidCapacity))
            #expect(invalidCapacitySize.height > valid.height)

            var invalidPressure = diveUITestGasSupplyDraft()
            invalidPressure.ratedPressureText = "abc"
            let invalidPressureSize = dialogHost(sheet(draft: invalidPressure))
            #expect(invalidPressureSize.height > valid.height)
        }

        private func sheet(draft: DiveGasSupplyDraft) -> some View {
            let store = InMemoryGoodDiveStore()
            let model = DiveDetailViewModel(
                store: store,
                editingService: DiveEditingService(store: store),
                diveID: UUID(),
                displayUnitSystem: .metric
            )
            return DiveGasSupplyEditorSheet(model: model, draft: draft)
        }
    }
#endif
