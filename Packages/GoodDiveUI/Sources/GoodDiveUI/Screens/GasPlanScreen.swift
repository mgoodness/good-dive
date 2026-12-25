import SwiftUI
import GoodDiveDomain

/// Gas plan screen (SPEC §6.3, prototype variant 6).
///
/// Primary: view the notecard-layout planning table for the cylinder set
/// chosen in the single-select drop-down picker. Secondary: the low-emphasis
/// `Print notecards…` ghost button opens the multi-select print dialog (no
/// preview). Gas plans are never saved.
public struct GasPlanScreen: View {
    @Environment(AppShellViewModel.self) private var shell

    public init() {}

    public var body: some View {
        GasPlanScreenContent(
            settings: shell.state.content ?? AppSettings(),
            isSettingsLoaded: shell.state.content != nil
        )
    }
}

private struct GasPlanScreenContent: View {
    @Environment(AppShellViewModel.self) private var shell
    @Environment(\.diveEditingService) private var editingService
    @Environment(\.goodDiveStore) private var store
    @State private var model: GasPlanViewModel

    init(settings: AppSettings, isSettingsLoaded: Bool) {
        _model = State(
            initialValue: GasPlanViewModel.initialModel(
                settings: settings,
                isSettingsLoaded: isSettingsLoaded
            )
        )
    }

    var body: some View {
        LoadStateView(state: model.state) { presentation in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Gas plan")
                                .font(.title2.bold())
                            Text("Pick a cylinder set to view its gas plan")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 8)
                        Button("Print notecards…") {
                            model.openPrintDialog()
                        }
                        .buttonStyle(GasPlanGhostButtonStyle())
                        .accessibilityIdentifier("gas-plan-print-notecards")
                    }

                    GasPlanCylinderPickerRow(model: model)

                    planningSCRCard

                    VStack(alignment: .leading, spacing: 10) {
                        Text("Gas plan · \(presentation.title)")
                            .font(.headline)
                        Text(presentation.meta)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        GasPlanNotecardTableView(presentation: presentation)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .background(
                        RoundedRectangle(cornerRadius: 12)
                            .fill(Color.secondary.opacity(0.06))
                    )
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
            }
        }
        .task {
            await loadInitialData()
        }
        .sheet(
            isPresented: Binding(
                get: { model.isPrintDialogPresented },
                set: { isPresented in
                    if !isPresented {
                        model.closePrintDialog()
                    }
                }
            )
        ) {
            GasPlanPrintDialog(model: model)
        }
    }

    private var planningSCRCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Planning SCR")
                    .font(.headline)
                Spacer()
                Text("\(model.planningSCRValueText) · \(model.planningSCROriginText)")
                    .font(.callout.weight(.semibold))
                    .accessibilityIdentifier("gas-plan-planning-scr-value")
            }
            HStack {
                Text("Override (\(model.unitSystem.scrUnitSymbol))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField(
                    "GUE default",
                    text: Binding(
                        get: { model.planningSCROverrideText },
                        set: { model.updateOverrideText($0) }
                    )
                )
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: 120)
                .accessibilityIdentifier("gas-plan-planning-scr-override")
            }
            Toggle(
                "Derive from recent dives",
                isOn: Binding(
                    get: { model.useLogDerivedSCR },
                    set: { model.setUseLogDerivedSCR($0) }
                )
            )
            if model.useLogDerivedSCR {
                Picker(
                    "Aggregate",
                    selection: Binding(
                        get: { model.aggregationMethod },
                        set: { model.setAggregationMethod($0) }
                    )
                ) {
                    Text("75th percentile").tag(PlanningSCRAggregationMethod.percentile75)
                    Text("Mean").tag(PlanningSCRAggregationMethod.mean)
                    Text("Median").tag(PlanningSCRAggregationMethod.median)
                }
                .pickerStyle(.segmented)
                Text(model.planningSCRAggregateCountText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if model.recentDiveRows.isEmpty {
                    Text("No dives with a valid SCR in this unit system yet.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Underlying dives")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        ForEach(model.recentDiveRows) { row in
                            HStack(spacing: 8) {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text("\(row.scrText) · \(row.windowText)")
                                        .font(.caption)
                                    Text(
                                        row.isShortWindow
                                            ? "Short pressure window — include manually"
                                            : WeightPresentationFormatting.date(row.occurredAt)
                                    )
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if row.isContributing {
                                    Text("Contributing")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(Color.accentColor)
                                }
                                Button(row.isExcluded ? "Include" : "Exclude") {
                                    model.setDiveIncluded(row.diveID, isIncluded: row.isExcluded)
                                }
                                .buttonStyle(.bordered)
                            }
                        }
                    }
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(Color.secondary.opacity(0.06))
        )
    }

    private func loadInitialData() async {
        if shell.state.content == nil {
            await shell.load()
        }
        guard case .loaded(let settings) = shell.state else {
            model.failLoading(shell.state.errorMessage ?? "Could not load settings")
            return
        }
        if !model.isPinned {
            model.pin(
                unitSystem: settings.displayUnitSystem,
                planningSCR: pinnedPlanningSCR(for: settings),
                defaultCylinder: settings.hasExplicitDefaultCylinder
                    ? settings.defaultCylinder
                    : nil
            )
        }
        await model.loadRecentDives(
            store: store,
            editingService: editingService ?? DiveEditingService(store: store)
        )
    }

    /// Settings overrides only apply when they were entered in the same unit
    /// system the plan is pinned to; otherwise the pinned GUE default applies.
    private func pinnedPlanningSCR(for settings: AppSettings) -> Decimal? {
        guard let scr = settings.defaultPlanningSCR,
              scr.unitSystem == settings.displayUnitSystem
        else {
            return nil
        }
        return scr.value
    }
}

/// Single-select cylinder-set picker row on the Gas plan screen (SPEC §6.3).
struct GasPlanCylinderPickerRow: View {
    let model: GasPlanViewModel

    var body: some View {
        HStack(spacing: 10) {
            Text("Cylinder set")
                .font(.callout)
                .foregroundStyle(.secondary)
            Picker(
                "Cylinder set",
                selection: Binding(
                    get: { model.selectedOptionID },
                    set: { id in model.selectCylinder(id: id) }
                )
            ) {
                ForEach(model.options) { option in
                    Text(option.pickerLabel)
                        .accessibilityLabel(option.accessibilityLabel)
                        .tag(option.id)
                }
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .accessibilityIdentifier("gas-plan-cylinder-picker")

            Spacer(minLength: 8)
        }
    }
}
