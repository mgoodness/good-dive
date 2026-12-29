import Foundation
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
        #expect(model.selectedPickerLabel == "D12 · 24 L@200 bar")
        #expect(model.presentation.title == "D12 (24 L) · rated fill 200 bar")
        #expect(model.presentation.rows.count == 13)
        #expect(model.presentation.rows[9].minimumGas == "50")
        #expect(model.presentation.rows[9].maxGasTimeMinutes == "45")
    }

    @Test("imperial view model pins psi and the AL80 planning table")
    func imperialDefaults() {
        let model = GasPlanViewModel(unitSystem: .imperial)

        #expect(model.unitSystem == .imperial)
        #expect(model.selectedPickerLabel == "AL80 · 80 ft³@3000 psi")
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
        #expect(model.selectedPickerLabel == "HP100 · 12.9 L@237 bar")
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
        #expect(
            model.selectedPrintOptions.map(\.id) == [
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
        #expect(
            document.cards.map(\.presentation.title) == [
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

    @Test("legacy installs keep the unit-based default until an explicit default cylinder is chosen")
    func legacyDefaultKeepsUnitDefault() {
        let legacyMetric = GasPlanViewModel(unitSystem: .metric)
        #expect(legacyMetric.selectedOptionID == GasPlanCylinderCatalog.defaultOptionID(for: .metric))
        #expect(legacyMetric.selectedOption.preset == .twelveLitre)
        #expect(legacyMetric.selectedOption.count == .doubles)

        let legacyImperial = GasPlanViewModel(unitSystem: .imperial)
        #expect(legacyImperial.selectedOptionID == GasPlanCylinderCatalog.defaultOptionID(for: .imperial))
        #expect(legacyImperial.selectedOption.preset == .al80)
        #expect(legacyImperial.selectedOption.count == .single)
    }

    @Test("an explicit configured default cylinder is preselected, including 12 L single")
    func configuredDefaultCylinder() {
        let metric = GasPlanViewModel(
            unitSystem: .metric,
            defaultCylinder: DefaultCylinder(preset: .hp100, count: .single)
        )
        #expect(metric.selectedOptionID == "hp100-1")
        #expect(metric.selectedOption.preset == .hp100)
        #expect(metric.selectedOption.count == .single)

        let explicitFallbackMetric = GasPlanViewModel(
            unitSystem: .metric,
            defaultCylinder: .fallback
        )
        #expect(explicitFallbackMetric.selectedOptionID == "twelveLitre-1")
        #expect(explicitFallbackMetric.selectedOption.preset == .twelveLitre)
        #expect(explicitFallbackMetric.selectedOption.count == .single)

        let imperial = GasPlanViewModel(
            unitSystem: .imperial,
            defaultCylinder: DefaultCylinder(preset: .lp104, count: .doubles)
        )
        #expect(imperial.selectedOptionID == "lp104-2")
        #expect(imperial.selectedOption.preset == .lp104)
        #expect(imperial.selectedOption.count == .doubles)
    }

    @Test("unavailable explicit default cylinder falls back to the unit system's existing default")
    func defaultCylinderFallback() {
        let metric = GasPlanViewModel(
            unitSystem: .metric,
            defaultCylinder: DefaultCylinder(preset: .lp85, count: .single)
        )
        #expect(metric.selectedOptionID == GasPlanCylinderCatalog.defaultOptionID(for: .metric))

        let imperial = GasPlanViewModel(
            unitSystem: .imperial,
            defaultCylinder: DefaultCylinder(preset: .twelveLitre, count: .doubles)
        )
        #expect(imperial.selectedOptionID == GasPlanCylinderCatalog.defaultOptionID(for: .imperial))
    }

    @Test("initial model from loaded settings opens immediately on the configured default cylinder")
    func initialModelLoadsConfiguredDefaultImmediately() {
        var settings = AppSettings()
        settings.defaultCylinder = DefaultCylinder(preset: .hp100, count: .single)
        settings.hasExplicitDefaultCylinder = true
        let model = GasPlanViewModel.initialModel(settings: settings)
        #expect(model.isPinned)
        #expect(model.selectedOptionID == "hp100-1")
        #expect(model.selectedOption.preset == .hp100)
        #expect(model.selectedOption.count == .single)

        var explicitFallback = AppSettings()
        explicitFallback.defaultCylinder = .fallback
        explicitFallback.hasExplicitDefaultCylinder = true
        let explicitFallbackModel = GasPlanViewModel.initialModel(settings: explicitFallback)
        #expect(explicitFallbackModel.selectedOptionID == "twelveLitre-1")

        var legacy = AppSettings()
        legacy.defaultCylinder = DefaultCylinder(preset: .hp100, count: .single)
        legacy.hasExplicitDefaultCylinder = false
        let legacyModel = GasPlanViewModel.initialModel(settings: legacy)
        #expect(legacyModel.selectedOptionID == GasPlanCylinderCatalog.defaultOptionID(for: .metric))

        var imperial = AppSettings(displayUnitSystem: .imperial)
        imperial.defaultCylinder = DefaultCylinder(preset: .lp104, count: .doubles)
        imperial.hasExplicitDefaultCylinder = true
        imperial.defaultPlanningSCR = SCR(value: 0.8, unitSystem: .imperial)
        let imperialModel = GasPlanViewModel.initialModel(settings: imperial)
        #expect(imperialModel.unitSystem == .imperial)
        #expect(imperialModel.selectedOptionID == "lp104-2")
        #expect(imperialModel.presentation.meta.contains("SCR 0.8 ft³/min"))
    }

    @Test("pinning applies an explicit configured default cylinder and user selection afterwards still works")
    func pinAppliesConfiguredDefaultCylinder() throws {
        let model = GasPlanViewModel()
        model.pin(
            unitSystem: .metric,
            planningSCR: nil,
            defaultCylinder: DefaultCylinder(preset: .fifteenLitre, count: .single)
        )
        #expect(model.selectedOptionID == "fifteenLitre-1")
        #expect(model.selectedPickerLabel == "15 L@200 bar")
        #expect(model.printSelection == ["fifteenLitre-1"])

        let d12 = try #require(
            model.options.first { $0.preset == .twelveLitre && $0.count == .doubles }
        )
        model.selectCylinder(id: d12.id)
        #expect(model.selectedOptionID == d12.id)
    }

    private func recentEntry(
        _ index: Int,
        scr: Decimal,
        durationSeconds: Int? = 600
    ) -> RecentDiveSCR {
        RecentDiveSCR(
            diveID: UUID(uuidString: String(format: "%08x-0000-4000-8000-000000000000", index))!,
            occurredAt: LocalDateTime(wallClockSeconds: TimeInterval(index * 86_400)),
            scr: SCR(value: scr, unitSystem: .metric),
            duration: durationSeconds.map { DeviceDuration(seconds: $0) },
            unitSystem: .metric
        )
    }

    @Test("Override edits persist the stored Planning SCR and clearing returns to the GUE default")
    func planningSCROverridePersists() {
        var persisted: [SCR?] = []
        let model = GasPlanViewModel.initialModel(settings: AppSettings()) { scr in
            persisted.append(scr)
        }

        model.updateOverrideText("25")
        #expect(persisted.count == 1)
        #expect(persisted[0] == SCR(value: 25, unitSystem: .metric))

        // Unchanged or invalid text does not write again.
        model.updateOverrideText("25")
        model.updateOverrideText("fast")
        #expect(persisted.count == 1)

        model.updateOverrideText("")
        #expect(persisted.count == 2)
        #expect(persisted[1] == nil)
    }

    @Test("seeding a plan from a stored Override does not rewrite the store")
    func seedingFromStoredOverrideDoesNotPersist() {
        var seededSettings = AppSettings()
        seededSettings.defaultPlanningSCR = SCR(value: Decimal(string: "0.8")!, unitSystem: .metric)
        var persisted: [SCR?] = []
        let model = GasPlanViewModel.initialModel(settings: seededSettings) { scr in
            persisted.append(scr)
        }

        #expect(model.overrideSCRValue == Decimal(string: "0.8")!)
        #expect(persisted.isEmpty)
    }

    @Test("a persisted Override seeds the next Gas plan and a unit-system change falls back to the GUE default")
    func planningSCROverrideSurvivesRelaunch() async throws {
        let store = InMemoryGoodDiveStore()
        let shell = AppShellViewModel(store: store)
        await shell.load()
        let model = GasPlanViewModel.initialModel(settings: shell.settings) { scr in
            Task { await shell.setPlanningSCR(scr) }
        }

        model.updateOverrideText("25")
        for _ in 0..<10_000 {
            if shell.settings.defaultPlanningSCR == SCR(value: 25, unitSystem: .metric) { break }
            await Task.yield()
        }
        #expect(shell.settings.defaultPlanningSCR == SCR(value: 25, unitSystem: .metric))
        #expect(try await store.settings()?.defaultPlanningSCR == SCR(value: 25, unitSystem: .metric))

        let relaunched = AppShellViewModel(store: store)
        await relaunched.load()
        let next = GasPlanViewModel.initialModel(settings: relaunched.settings)
        #expect(next.overrideSCRValue == 25)
        #expect(next.planningSCROriginText == "Override")

        await relaunched.setDisplayUnitSystem(.imperial)
        let imperial = GasPlanViewModel.initialModel(settings: relaunched.settings)
        #expect(imperial.overrideSCRValue == nil)
        #expect(imperial.planningSCROriginText == "GUE default")
    }

    @Test("log-derived Planning SCR uses 75th percentile default, selectable methods and include/exclude")
    func logDerivedPlanningSCR() {
        let entries = [
            recentEntry(1, scr: 10),
            recentEntry(2, scr: 12),
            recentEntry(3, scr: 14),
            recentEntry(4, scr: 16),
            recentEntry(5, scr: 20, durationSeconds: 120),
        ]
        let shortID = entries[4].diveID
        let model = GasPlanViewModel()
        model.pin(unitSystem: .metric, planningSCR: nil, recentDiveEntries: entries)
        model.setUseLogDerivedSCR(true)

        #expect(model.planningSCROriginText == "Log-derived · 75th percentile")
        #expect(model.planningSCR == 16)
        #expect(model.planningSCRAggregateCountText == "5 contributing dives")
        #expect(model.recentDiveRows.count == 5)
        #expect(model.recentDiveRows.first { $0.diveID == shortID }?.isContributing == true)
        #expect(model.recentDiveRows.first { $0.diveID == shortID }?.durationText == "2:00")

        model.setAggregationMethod(.mean)
        #expect(model.planningSCR == Decimal(string: "14.4")!)
        #expect(model.planningSCROriginText == "Log-derived · Mean")
        model.setAggregationMethod(.median)
        #expect(model.planningSCR == 14)
        #expect(model.planningSCROriginText == "Log-derived · Median")

        model.setDiveIncluded(shortID, isIncluded: false)
        #expect(model.planningSCRAggregateCountText == "4 contributing dives")
        #expect(model.recentDiveRows.first { $0.diveID == shortID }?.isExcluded == true)
        model.setAggregationMethod(.mean)
        #expect(model.planningSCR == 13)

        model.setDiveIncluded(shortID, isIncluded: true)
        #expect(model.planningSCRAggregateCountText == "5 contributing dives")
        #expect(model.recentDiveRows.first { $0.diveID == shortID }?.isExcluded == false)
    }

    @Test("Planning SCR override replaces log-derived SCR and travels with the plan and prints")
    func planningSCROverrideTravelsWithPlan() {
        let entries = [recentEntry(1, scr: 10), recentEntry(2, scr: 12)]
        let model = GasPlanViewModel()
        model.pin(unitSystem: .metric, planningSCR: nil, recentDiveEntries: entries)
        model.setUseLogDerivedSCR(true)
        model.setOverride(25)

        #expect(model.planningSCROriginText == "Override")
        #expect(model.planningSCROverrideText == "25")
        #expect(model.planningSCRValueText == "25 L/min")
        #expect(model.presentation.meta.contains("SCR 25 L/min"))
        #expect(model.printTables.first?.planningSCR == 25)

        model.updateOverrideText("22.5")
        #expect(model.planningSCR == Decimal(string: "22.5")!)
        model.updateOverrideText("")
        #expect(model.planningSCROriginText.contains("Log-derived"))
        #expect(model.planningSCR == Decimal(string: "11.5")!)
    }

    @Test("manual-pressure dive with an assigned cylinder set contributes without manual include")
    func manualPressureDiveContributes() async throws {
        let store = InMemoryGoodDiveStore()
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let dive = Dive(
            id: UUID(),
            identityKind: .manual,
            sourceRecordIDs: [],
            createdAt: start,
            startDateTime: LocalDateTime(storedWallClock: start),
            unitSystem: .metric,
            waterType: .fresh,
            name: "Manual pressure dive"
        )
        try await store.saveDive(dive)
        let supply = GasSupply(
            diveID: dive.id,
            role: .primary,
            gasMix: GasMixCatalog.mix(for: .nx32) ?? GasMix(oxygenPercent: 32, heliumPercent: 0),
            cylinderSet: CylinderSet(
                cylinder: CylinderPresetCatalog.cylinder(for: .twelveLitre),
                count: .single,
                valveConfiguration: ValveConfiguration(connection: .din)
            ),
            createdAt: start
        )
        try await store.saveGasSupply(supply)
        let overrides: [(OverrideFieldKey, OverrideValue)] = [
            (.startPressure, .pressure(UnitConversion.pressure(Decimal(200), in: .bar))),
            (.endPressure, .pressure(UnitConversion.pressure(Decimal(150), in: .bar))),
            (.duration, .duration(DeviceDuration(seconds: 600))),
            (.averageDepth, .depth(UnitConversion.depth(Decimal(10), in: .metres))),
        ]
        for (key, value) in overrides {
            try await store.saveOverride(
                Override(
                    targetID: dive.id,
                    fieldKey: key.rawValue,
                    value: value,
                    source: .userEntered,
                    recordedAt: start
                )
            )
        }

        let entries = try await GasPlanRecentDiveLoader.load(
            store: store,
            editingService: DiveEditingService(store: store)
        )
        #expect(entries.count == 1)
        #expect(entries[0].scr.value == Decimal(30))
        #expect(entries[0].duration == DeviceDuration(seconds: 600))

        let model = GasPlanViewModel()
        model.pin(unitSystem: .metric, planningSCR: nil, recentDiveEntries: entries)
        model.setUseLogDerivedSCR(true)
        #expect(model.planningSCRAggregateCountText == "1 contributing dive")
        #expect(model.recentDiveRows.first?.isContributing == true)
        #expect(model.recentDiveRows.first?.durationText == "10:00")
    }

    @Test("direct SCR Override dive is eligible for the pool")
    func directSCROverrideDiveContributes() async throws {
        let store = InMemoryGoodDiveStore()
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let dive = Dive(
            id: UUID(),
            identityKind: .manual,
            sourceRecordIDs: [],
            createdAt: start,
            startDateTime: LocalDateTime(storedWallClock: start),
            unitSystem: .metric,
            waterType: .fresh,
            name: "Direct SCR override"
        )
        try await store.saveDive(dive)
        try await store.saveOverride(
            Override(
                targetID: dive.id,
                fieldKey: OverrideFieldKey.scr.rawValue,
                value: .number(Decimal(string: "17.5")!),
                source: .userEntered,
                recordedAt: start
            )
        )

        let entries = try await GasPlanRecentDiveLoader.load(
            store: store,
            editingService: DiveEditingService(store: store)
        )
        #expect(entries.count == 1)
        #expect(entries[0].scr.value == Decimal(string: "17.5")!)

        let model = GasPlanViewModel()
        model.pin(unitSystem: .metric, planningSCR: nil, recentDiveEntries: entries)
        model.setUseLogDerivedSCR(true)
        #expect(model.planningSCRAggregateCountText == "1 contributing dive")
        #expect(model.recentDiveRows.first?.isContributing == true)
        #expect(model.recentDiveRows.first?.durationText == nil)
    }

    @Test("recent dive loader collects valid Dive SCRs with their effective durations")
    func recentDiveLoader() async throws {
        let store = InMemoryGoodDiveStore()
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let imported = try diveUITestBundle(
            fingerprint: 0x9191,
            start: start,
            samples: [
                diveUITestSample(0, depthMetres: 10, pressure: 200),
                diveUITestSample(600, depthMetres: 10, pressure: 150),
            ]
        )
        _ = try await store.upsertImportedBundle(imported.bundle)
        let service = DiveEditingService(store: store)
        let entries = try await GasPlanRecentDiveLoader.load(store: store, editingService: service)
        #expect(entries.count == 1)
        #expect(entries[0].diveID == imported.diveID)
        #expect(entries[0].duration == DeviceDuration(seconds: 600))
        #expect(entries[0].scr.value == 30)
    }
}
