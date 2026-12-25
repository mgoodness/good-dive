import Foundation
import GoodDiveDomain
import Observation

/// One visible dive in the log-derived Planning SCR pool.
struct PlanningSCRDiveRow: Identifiable, Hashable, Sendable {
    let diveID: UUID
    let occurredAt: Date
    let scrText: String
    let windowText: String
    let isShortWindow: Bool
    let isExcluded: Bool
    let isManuallyIncluded: Bool
    let isContributing: Bool

    var id: UUID { diveID }
}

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
    private(set) var overrideSCRValue: Decimal?
    private(set) var isPinned: Bool
    private(set) var useLogDerivedSCR: Bool = false
    private(set) var aggregationMethod: PlanningSCRAggregationMethod = .percentile75
    private(set) var recentDiveEntries: [RecentDiveSCR] = []
    private(set) var aggregationResult: PlanningSCRAggregationResult?
    private(set) var manuallyIncludedDiveIDs: Set<UUID> = []
    private(set) var excludedDiveIDs: Set<UUID> = []
    private(set) var options: [GasPlanCylinderOption]
    private(set) var selectedOptionID: String
    private(set) var table: PlanningTable
    private(set) var presentation: GasPlanTablePresentation
    /// Initial-load state; `.initialLoading` until settings are loaded, the
    /// plan is pinned and the recent-dive SCR entries have finished loading.
    private(set) var state: LoadState<GasPlanTablePresentation> = .initialLoading
    private(set) var errorMessage: String?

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
    ///
    /// `defaultCylinder` is the user's explicitly chosen default (nil when the
    /// setting was never explicitly picked), so legacy installs keep the
    /// unit-based default option.
    init(
        unitSystem: UnitSystem? = nil,
        planningSCR: Decimal? = nil,
        defaultCylinder: DefaultCylinder? = nil
    ) {
        let resolvedUnit = unitSystem ?? .metric
        let catalog = GasPlanCylinderCatalog.options(for: resolvedUnit)
        let defaultID = GasPlanCylinderCatalog.initialOptionID(
            for: resolvedUnit,
            options: catalog,
            defaultCylinder: defaultCylinder
        )
        let option = catalog.first { $0.id == defaultID } ?? catalog[0]
        let generated = GasPlanViewModel.generateTable(
            option: option,
            unitSystem: resolvedUnit,
            planningSCR: planningSCR
        )
        self.unitSystem = resolvedUnit
        self.planningSCR = planningSCR
        self.overrideSCRValue = planningSCR
        self.isPinned = unitSystem != nil
        self.options = catalog
        self.selectedOptionID = defaultID
        self.table = generated
        self.presentation = GasPlanTablePresentation(table: generated)
        self.printSelection = [defaultID]
    }

    /// Creates the initial model synchronously from settings the shell has
    /// already loaded, so the Gas plan opens directly on the configured default
    /// cylinder instead of showing the unit default until async loading finishes.
    /// When settings have not loaded yet, the model stays unpinned so the screen
    /// can pin it once `shell.load()` completes.
    static func initialModel(
        settings: AppSettings,
        isSettingsLoaded: Bool
    ) -> GasPlanViewModel {
        guard isSettingsLoaded else { return GasPlanViewModel() }
        let defaultCylinder: DefaultCylinder? = settings.hasExplicitDefaultCylinder
            ? settings.defaultCylinder
            : nil
        let planningSCR: Decimal? = {
            guard let scr = settings.defaultPlanningSCR,
                  scr.unitSystem == settings.displayUnitSystem
            else { return nil }
            return scr.value
        }()
        return GasPlanViewModel(
            unitSystem: settings.displayUnitSystem,
            planningSCR: planningSCR,
            defaultCylinder: defaultCylinder
        )
    }

    /// Pins the unit system and optional Planning SCR override once. Later calls
    /// are ignored so a display-preference change never recomputes a pinned plan
    /// (SPEC §5.1; ADR-0004).
    func pin(
        unitSystem: UnitSystem,
        planningSCR: Decimal?,
        defaultCylinder: DefaultCylinder? = nil,
        recentDiveEntries: [RecentDiveSCR] = []
    ) {
        guard !isPinned else { return }
        isPinned = true
        self.unitSystem = unitSystem
        self.overrideSCRValue = planningSCR
        self.recentDiveEntries = recentDiveEntries
        let catalog = GasPlanCylinderCatalog.options(for: unitSystem)
        options = catalog
        let defaultID = GasPlanCylinderCatalog.initialOptionID(
            for: unitSystem,
            options: catalog,
            defaultCylinder: defaultCylinder
        )
        selectedOptionID = defaultID
        printSelection = [defaultID]
        applyPlanningSCRSelection()
    }

    // MARK: Log-derived Planning SCR (SPEC §5.2)

    /// Supplies valid recent dives; the plan keeps the pinned unit system and
    /// recomputes the aggregate only when log-derived SCR is selected.
    func setRecentDiveEntries(_ entries: [RecentDiveSCR]) {
        recentDiveEntries = entries
        applyPlanningSCRSelection()
    }

    /// Loads the recent-dive SCR pool and marks the screen's initial load
    /// complete. The planning-SCR recent-dives section is only rendered from
    /// `.loaded`, so it never treats an in-flight load as an empty list.
    func loadRecentDives(
        store: any GoodDiveStore,
        editingService: DiveEditingService
    ) async {
        do {
            let entries = try await GasPlanRecentDiveLoader.load(
                store: store,
                editingService: editingService
            )
            recentDiveEntries = entries
            applyPlanningSCRSelection()
            errorMessage = nil
            state = .loaded(presentation)
        } catch {
            let message = "Could not load recent dives: \(error.localizedDescription)"
            errorMessage = message
            if state.content == nil {
                state = .failed(message)
            }
        }
    }

    /// Records an initial load failure (for example settings loading failed)
    /// so the screen renders the explicit error state instead of placeholders.
    func failLoading(_ message: String) {
        errorMessage = message
        if state.content == nil {
            state = .failed(message)
        }
    }

    func setUseLogDerivedSCR(_ enabled: Bool) {
        useLogDerivedSCR = enabled
        applyPlanningSCRSelection()
    }

    func setAggregationMethod(_ method: PlanningSCRAggregationMethod) {
        aggregationMethod = method
        applyPlanningSCRSelection()
    }

    func setDiveIncluded(_ diveID: UUID, isIncluded: Bool) {
        guard let entry = recentDiveEntries.first(where: { $0.diveID == diveID }) else { return }
        if isIncluded {
            excludedDiveIDs.remove(diveID)
            let minimum = GUEConstants.forUnitSystem(unitSystem).recentDiveMinimumWindowSeconds
            if entry.pressureWindow.seconds < minimum {
                manuallyIncludedDiveIDs.insert(diveID)
            }
        } else {
            excludedDiveIDs.insert(diveID)
            manuallyIncludedDiveIDs.remove(diveID)
        }
        applyPlanningSCRSelection()
    }

    func setOverride(_ value: Decimal?) {
        overrideSCRValue = value
        applyPlanningSCRSelection()
    }

    var planningSCROverrideText: String {
        guard let overrideSCRValue else { return "" }
        return DisplayNumber.string(overrideSCRValue, maxFractionDigits: 2)
    }

    func updateOverrideText(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            setOverride(nil)
            return
        }
        let normalized = trimmed.replacingOccurrences(of: ",", with: ".")
        guard let value = Decimal(string: normalized, locale: Locale(identifier: "en_US_POSIX")),
              value > 0
        else { return }
        setOverride(value)
    }

    var planningSCROriginText: String {
        if overrideSCRValue != nil { return "Override" }
        if useLogDerivedSCR, aggregationResult?.planningSCR.origin == .recentDiveAggregate {
            switch aggregationMethod {
            case .percentile75: return "Log-derived · 75th percentile"
            case .mean: return "Log-derived · Mean"
            case .median: return "Log-derived · Median"
            }
        }
        return "GUE default"
    }

    var planningSCRValueText: String {
        let value = planningSCR
            ?? GUEConstants.forUnitSystem(unitSystem).defaultPlanningSCR
        return "\(DisplayNumber.string(value, maxFractionDigits: 2)) \(unitSystem.scrUnitSymbol)"
    }

    var planningSCRAggregateCountText: String {
        guard let result = aggregationResult,
              result.planningSCR.origin == .recentDiveAggregate
        else {
            return "No valid recent dives contribute yet"
        }
        let count = result.contributingDiveIDs.count
        return "\(count) contributing \(count == 1 ? "dive" : "dives")"
    }

    /// Recent valid dives in the plan's unit system, newest first, with their
    /// per-dive include/exclude and contributing state visible.
    var recentDiveRows: [PlanningSCRDiveRow] {
        let minimum = GUEConstants.forUnitSystem(unitSystem).recentDiveMinimumWindowSeconds
        let contributing = Set(aggregationResult?.contributingDiveIDs ?? [])
        return recentDiveEntries
            .filter { $0.unitSystem == unitSystem }
            .sorted { lhs, rhs in
                if lhs.occurredAt != rhs.occurredAt {
                    return lhs.occurredAt > rhs.occurredAt
                }
                return lhs.diveID.uuidString < rhs.diveID.uuidString
            }
            .map { entry in
                let excluded = excludedDiveIDs.contains(entry.diveID)
                let manual = manuallyIncludedDiveIDs.contains(entry.diveID)
                let minutes = max(0, entry.pressureWindow.seconds) / 60
                let seconds = max(0, entry.pressureWindow.seconds) % 60
                let windowText = String(format: "%d:%02d", minutes, seconds)
                return PlanningSCRDiveRow(
                    diveID: entry.diveID,
                    occurredAt: entry.occurredAt,
                    scrText: "\(entry.scr.displayString) \(entry.unitSystem.scrUnitSymbol)",
                    windowText: windowText,
                    isShortWindow: entry.pressureWindow.seconds < minimum,
                    isExcluded: excluded,
                    isManuallyIncluded: manual,
                    isContributing: contributing.contains(entry.diveID)
                )
            }
    }

    private func applyPlanningSCRSelection() {
        if let overrideSCRValue {
            planningSCR = overrideSCRValue
            aggregationResult = PlanningSCRBuilder.recentDiveAggregate(
                entries: effectiveEntries(),
                unitSystem: unitSystem,
                method: aggregationMethod,
                override: SCR(value: overrideSCRValue, unitSystem: unitSystem)
            )
        } else if useLogDerivedSCR, !recentDiveEntries.isEmpty {
            let result = PlanningSCRBuilder.recentDiveAggregate(
                entries: effectiveEntries(),
                unitSystem: unitSystem,
                method: aggregationMethod
            )
            aggregationResult = result
            if result.planningSCR.origin == .recentDiveAggregate {
                planningSCR = result.planningSCR.scr.value
            } else {
                planningSCR = nil
            }
        } else {
            aggregationResult = nil
            planningSCR = nil
        }
        refreshTable(for: selectedOption)
    }

    private func effectiveEntries() -> [RecentDiveSCR] {
        recentDiveEntries.map { entry in
            RecentDiveSCR(
                diveID: entry.diveID,
                occurredAt: entry.occurredAt,
                scr: entry.scr,
                pressureWindow: entry.pressureWindow,
                unitSystem: entry.unitSystem,
                cylinderSetID: entry.cylinderSetID,
                isManuallyIncluded: manuallyIncludedDiveIDs.contains(entry.diveID),
                isExcluded: excludedDiveIDs.contains(entry.diveID)
            )
        }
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
        if case .loaded = state {
            state = .loaded(presentation)
        }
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


/// Loads valid recent dives from the store for the log-derived Planning SCR
/// pool (SPEC §5.2: last 10 valid dives, no cylinder-set filter).
@MainActor
enum GasPlanRecentDiveLoader {
    static func load(
        store: any GoodDiveStore,
        editingService: DiveEditingService
    ) async throws -> [RecentDiveSCR] {
        let dives = try await store.dives()
        var entries: [RecentDiveSCR] = []
        for dive in dives {
            guard let summary = try? await editingService.derivedSummary(for: dive.id),
                  let scr = summary.scrResult.scr
            else { continue }
            entries.append(
                RecentDiveSCR(
                    diveID: dive.id,
                    occurredAt: dive.startTime ?? dive.createdAt,
                    scr: scr,
                    pressureWindow: summary.pressureWindow,
                    unitSystem: scr.unitSystem
                )
            )
        }
        return entries
    }
}
