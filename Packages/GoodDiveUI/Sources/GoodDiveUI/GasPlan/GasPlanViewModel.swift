import Foundation
import GoodDiveDomain
import Observation

/// `@MainActor` view model for the Gas plan screen (SPEC §6.3, prototype
/// variant 6).
///
/// Primary state is the single selected cylinder set whose notecard-layout
/// planning table is displayed. The print dialog owns a separate multi-select
/// set of cylinder sets, one card each; `Print notecards…` produces Avery 5388
/// notecard pages with no in-dialog preview. No gas plans are saved.
@MainActor
@Observable
final class GasPlanViewModel {
    private static let cardsPerSheet = 3

    private(set) var unitSystem: UnitSystem
    private(set) var planningSCR: Decimal?
    private(set) var isPinned: Bool
    private(set) var options: [GasPlanCylinderOption]
    private(set) var selectedOptionID: String
    private(set) var table: PlanningTable
    private(set) var presentation: GasPlanTablePresentation

    /// Open state of the secondary Print notecards dialog (no preview).
    private(set) var isPrintDialogPresented: Bool = false
    /// Multi-select print checklist, separate from the single-select picker.
    private(set) var printSelection: Set<String>

    /// The print dialog never shows a preview; the UI table is the notecard
    /// layout (SPEC §6.3).
    let showsPrintPreview: Bool = false

    let printDialogGeometryHint =
        "Avery 5388 · 5\"×3\" cards · one full cylinder-set table per card · 3 per Letter sheet · 100% scale"

    /// Creates the view model. Passing `unitSystem` pins the plan immediately;
    /// the screen creates an unpinned model and calls `pin(unitSystem:planningSCR:)`
    /// once the persisted display preference has loaded.
    init(unitSystem: UnitSystem? = nil, planningSCR: Decimal? = nil) {
        let resolvedUnit = unitSystem ?? .metric
        let catalog = GasPlanCylinderCatalog.options(for: resolvedUnit)
        let defaultID = GasPlanCylinderCatalog.defaultOptionID(for: resolvedUnit)
        let option = catalog.first { $0.id == defaultID } ?? catalog[0]
        let generated = GasPlanViewModel.generateTable(
            option: option,
            unitSystem: resolvedUnit,
            planningSCR: planningSCR
        )
        self.unitSystem = resolvedUnit
        self.planningSCR = planningSCR
        self.isPinned = unitSystem != nil
        self.options = catalog
        self.selectedOptionID = defaultID
        self.table = generated
        self.presentation = GasPlanTablePresentation(table: generated)
        self.printSelection = [defaultID]
    }

    /// Pins the unit system and optional Planning SCR override once. Later calls
    /// are ignored so a display-preference change never recomputes a pinned plan
    /// (SPEC §5.1; ADR-0004).
    func pin(unitSystem: UnitSystem, planningSCR: Decimal?) {
        guard !isPinned else { return }
        isPinned = true
        self.unitSystem = unitSystem
        self.planningSCR = planningSCR
        let catalog = GasPlanCylinderCatalog.options(for: unitSystem)
        options = catalog
        let defaultID = GasPlanCylinderCatalog.defaultOptionID(for: unitSystem)
        selectedOptionID = defaultID
        printSelection = [defaultID]
        let option = catalog.first { $0.id == defaultID } ?? catalog[0]
        refreshTable(for: option)
    }

    var selectedOption: GasPlanCylinderOption {
        options.first { $0.id == selectedOptionID } ?? options[0]
    }

    var selectedPickerLabel: String {
        selectedOption.pickerLabel
    }

    /// Single-select picker change: swaps the displayed planning table.
    func selectCylinder(id: String) {
        guard id != selectedOptionID, let option = options.first(where: { $0.id == id }) else {
            return
        }
        selectedOptionID = id
        refreshTable(for: option)
    }

    // MARK: Print notecards dialog

    func openPrintDialog() {
        isPrintDialogPresented = true
    }

    func closePrintDialog() {
        isPrintDialogPresented = false
    }

    func setPrintSelection(id: String, isSelected: Bool) {
        guard options.contains(where: { $0.id == id }) else { return }
        if isSelected {
            printSelection.insert(id)
        } else {
            printSelection.remove(id)
        }
    }

    func togglePrintSelection(id: String) {
        setPrintSelection(id: id, isSelected: !printSelection.contains(id))
    }

    /// Selected cylinder sets in catalog order (one card each).
    var selectedPrintOptions: [GasPlanCylinderOption] {
        options.filter { printSelection.contains($0.id) }
    }

    var printCardCount: Int {
        selectedPrintOptions.count
    }

    var printSheetCount: Int {
        guard printCardCount > 0 else { return 0 }
        return (printCardCount + Self.cardsPerSheet - 1) / Self.cardsPerSheet
    }

    var canPrint: Bool {
        printCardCount > 0
    }

    var printCountText: String {
        let cards = printCardCount
        let sheets = printSheetCount
        return "\(cards) card\(cards == 1 ? "" : "s") → \(sheets) Letter sheet\(sheets == 1 ? "" : "s")"
    }

    var printButtonTitle: String {
        let cards = printCardCount
        return "Print \(cards) notecard\(cards == 1 ? "" : "s")"
    }

    /// Planning tables for the selected print cylinder sets, in catalog order.
    var printTables: [PlanningTable] {
        selectedPrintOptions.map { option in
            GasPlanViewModel.generateTable(
                option: option,
                unitSystem: unitSystem,
                planningSCR: planningSCR
            )
        }
    }

    /// Confirms the print dialog: closes it and returns the selected notecard
    /// document, or nil when nothing is checked.
    func confirmPrint() -> GasPlanNotecardDocument? {
        guard canPrint else { return nil }
        let document = GasPlanNotecardDocument(tables: printTables)
        isPrintDialogPresented = false
        return document
    }

    // MARK: Private

    private func refreshTable(for option: GasPlanCylinderOption) {
        let generated = GasPlanViewModel.generateTable(
            option: option,
            unitSystem: unitSystem,
            planningSCR: planningSCR
        )
        table = generated
        presentation = GasPlanTablePresentation(table: generated)
    }

    private static func generateTable(
        option: GasPlanCylinderOption,
        unitSystem: UnitSystem,
        planningSCR: Decimal?
    ) -> PlanningTable {
        PlanningTableGenerator.generate(
            cylinderSet: option.cylinderSet,
            unitSystem: unitSystem,
            planningSCR: planningSCR,
            preset: option.preset,
            label: option.name
        )
    }
}
