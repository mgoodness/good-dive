import Testing
import GoodDiveDomain
@testable import GoodDiveUI

@Suite("Gas plan view model")
@MainActor
struct GasPlanViewModelTests {
    @Test("starts on the unit system's default cylinder set and exposes the notecard table")
    func defaults() {
        let model = GasPlanViewModel(unitSystem: .metric)

        #expect(model.unitSystem == .metric)
        #expect(model.selectedOption.preset == .twelveLitre)
        #expect(model.selectedOption.count == .doubles)
        #expect(model.selectedPickerLabel == "D12 (24 L) · 200 bar")
        #expect(model.presentation.title == "D12 (24 L) · rated fill 200 bar")
        #expect(model.presentation.rows.count == 13)
        #expect(model.presentation.rows[9].minimumGas == "50")
        #expect(model.presentation.rows[9].maxGasTimeMinutes == "45")
    }

    @Test("imperial view model pins psi and the AL80 planning table")
    func imperialDefaults() {
        let model = GasPlanViewModel(unitSystem: .imperial)

        #expect(model.unitSystem == .imperial)
        #expect(model.selectedPickerLabel == "AL80 · 3000 psi")
        #expect(model.presentation.meta.contains("SCR 0.75 ft³/min"))
        #expect(model.presentation.rows[9].turnPressureThirds == "2600")
    }

    @Test("selecting a different cylinder set swaps the displayed table")
    func singleSelectPickerSwapsTable() throws {
        let model = GasPlanViewModel(unitSystem: .metric)
        let hp100 = try #require(
            model.options.first { $0.preset == .hp100 && $0.count == .single }
        )

        model.selectCylinder(id: hp100.id)

        #expect(model.selectedOptionID == hp100.id)
        #expect(model.selectedPickerLabel == hp100.pickerLabel)
        #expect(model.presentation.title == "HP100 (12.9 L) · rated fill 237 bar")
        #expect(model.presentation.rows.count == 13)

        // Unknown ids are ignored rather than blanking the screen.
        model.selectCylinder(id: "not-a-cylinder-set")
        #expect(model.selectedOptionID == hp100.id)
    }

    @Test("pinning is one-shot so a display preference change never recomputes the plan")
    func pinnedUnitSystemDoesNotChange() {
        let model = GasPlanViewModel()
        model.pin(unitSystem: .metric, planningSCR: nil)
        let original = model.presentation

        model.pin(unitSystem: .imperial, planningSCR: 18)

        #expect(model.unitSystem == .metric)
        #expect(model.selectedOptionID == GasPlanCylinderCatalog.defaultOptionID(for: .metric))
        #expect(model.presentation == original)
    }

    @Test("pinned planning SCR override flows into the table and meta line")
    func planningSCROverride() {
        let model = GasPlanViewModel(unitSystem: .metric, planningSCR: 25)
        #expect(model.presentation.meta.contains("SCR 25 L/min"))
        #expect(model.presentation.rows[9].consumptionPer5Minutes == "21")
    }

    @Test("print dialog opens with the viewed set preselected and tracks counts separately from the picker")
    func printDialogSelectionAndCounts() throws {
        let model = GasPlanViewModel(unitSystem: .metric)
        let d12ID = model.selectedOptionID
        #expect(!model.isPrintDialogPresented)

        model.openPrintDialog()
        #expect(model.isPrintDialogPresented)
        #expect(model.printCardCount == 1)
        #expect(model.printSheetCount == 1)
        #expect(model.printCountText == "1 card → 1 Letter sheet")
        #expect(model.printButtonTitle == "Print 1 notecard")
        #expect(model.canPrint)

        let second = try #require(
            model.options.first { $0.preset == .fifteenLitre && $0.count == .single }
        )
        let third = try #require(
            model.options.first { $0.preset == .al80 && $0.count == .single }
        )
        model.setPrintSelection(id: second.id, isSelected: true)
        model.setPrintSelection(id: third.id, isSelected: true)

        #expect(model.printCardCount == 3)
        #expect(model.printSheetCount == 1)
        #expect(model.printCountText == "3 cards → 1 Letter sheet")
        #expect(model.printButtonTitle == "Print 3 notecards")

        // Dialog multi-select is independent of the single-select picker.
        #expect(model.selectedOption.preset == .twelveLitre)
        #expect(model.printSelection == [d12ID, second.id, third.id])
        #expect(model.selectedPrintOptions.map(\.id) == [
            d12ID,
            second.id,
            third.id,
        ])

        let fourth = try #require(
            model.options.first { $0.preset == .al80 && $0.count == .doubles }
        )
        model.setPrintSelection(id: fourth.id, isSelected: true)
        #expect(model.printCardCount == 4)
        #expect(model.printSheetCount == 2)
        #expect(model.printCountText == "4 cards → 2 Letter sheets")

        // Selecting in the picker does not alter the print selection.
        model.selectCylinder(id: second.id)
        #expect(model.printCardCount == 4)

        model.setPrintSelection(id: d12ID, isSelected: false)
        model.setPrintSelection(id: third.id, isSelected: false)
        model.setPrintSelection(id: fourth.id, isSelected: false)
        #expect(model.printCardCount == 1)

        model.setPrintSelection(id: second.id, isSelected: false)
        #expect(model.printCardCount == 0)
        #expect(model.printSheetCount == 0)
        #expect(model.printCountText == "0 cards → 0 Letter sheets")
        #expect(model.printButtonTitle == "Print 0 notecards")
        #expect(!model.canPrint)

        model.closePrintDialog()
        #expect(!model.isPrintDialogPresented)
    }

    @Test("confirming Print closes the dialog and returns the selected notecard document")
    func confirmPrintDocument() throws {
        let model = GasPlanViewModel(unitSystem: .metric)
        let second = try #require(
            model.options.first { $0.preset == .fifteenLitre && $0.count == .single }
        )
        model.openPrintDialog()
        model.setPrintSelection(id: second.id, isSelected: true)

        let document = try #require(model.confirmPrint())
        #expect(!model.isPrintDialogPresented)
        #expect(document.cardCount == 2)
        #expect(document.sheetCount == 1)
        #expect(document.pages.map(\.count) == [2])
        #expect(document.cards.map(\.presentation.title) == [
            "D12 (24 L) · rated fill 200 bar",
            "15 L · rated fill 200 bar",
        ])

        model.openPrintDialog()
        model.setPrintSelection(id: model.selectedOptionID, isSelected: false)
        model.setPrintSelection(id: second.id, isSelected: false)
        #expect(model.confirmPrint() == nil)
        #expect(model.isPrintDialogPresented)
    }

    @Test("print dialog describes Avery 5388 and offers no preview")
    func printDialogHint() {
        let model = GasPlanViewModel(unitSystem: .metric)
        #expect(
            model.printDialogGeometryHint
                == "Avery 5388 · 5\"×3\" cards · one full cylinder-set table per card · 3 per Letter sheet · 100% scale"
        )
        #expect(model.showsPrintPreview == false)
    }
}
