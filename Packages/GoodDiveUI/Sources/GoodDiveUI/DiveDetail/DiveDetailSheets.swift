import SwiftUI
import GoodDiveDomain

/// Sheet for entering or editing a dive's Gas supply cylinder capacity so an
/// imported/manual dive can produce a Dive SCR (SPEC §2.2, §5.2).
struct DiveGasSupplyEditorSheet: View {
    let model: DiveDetailViewModel
    @State private var form: GasSupplyEditorFormModel
    @State private var saveState = EditorDialogSaveState()
    @FocusState private var focusedField: Field?
    @Environment(\.dismiss) private var dismiss

    private enum Field: Hashable {
        case name
        case waterCapacity
        case ratedPressure
    }

    init(model: DiveDetailViewModel, draft: DiveGasSupplyDraft) {
        self.model = model
        _form = State(initialValue: GasSupplyEditorFormModel(draft: draft))
    }

    var body: some View {
        @Bindable var form = form
        EditorDialogSheet(
            title: "Edit gas supply",
            isSaveDisabled: !form.isValid,
            isSaving: saveState.isSaving,
            errorMessage: saveState.errorMessage,
            onCancel: { dismiss() },
            onSave: { Task { await save() } }
        ) {
            Section("Cylinder") {
                EditorDialogField("Preset") {
                    Picker("Preset", selection: $form.preset) {
                        ForEach(CylinderPresetCatalog.presetOrder + [.custom], id: \.self) { preset in
                            Text(CylinderPresetCatalog.presetTitle(preset))
                                .tag(preset)
                        }
                    }
                    .pickerStyle(.menu)
                    .onChange(of: form.preset) { _, _ in saveState.clearError() }
                }
                EditorDialogField("Name") {
                    TextField("Cylinder name", text: $form.name, prompt: Text("Cylinder name"))
                        .textFieldStyle(.roundedBorder)
                        .multilineTextAlignment(.leading)
                        .focused($focusedField, equals: .name)
                        .onChange(of: form.name) { _, _ in saveState.clearError() }
                }
                EditorDialogField("Count") {
                    Picker("Count", selection: $form.count) {
                        Text("Single").tag(CylinderCount.single)
                        Text("Doubles").tag(CylinderCount.doubles)
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: form.count) { _, _ in saveState.clearError() }
                }
            }
            Section("Capacity & pressure") {
                EditorDialogField(
                    "Water capacity",
                    hint: "Positive number in \(EditableWaterCapacity.unitSymbol)",
                    validationMessage: form.waterCapacityValidationMessage
                ) {
                    HStack(spacing: 6) {
                        TextField("Water capacity", text: $form.waterCapacityText, prompt: Text("12"))
                            .textFieldStyle(.roundedBorder)
                            .multilineTextAlignment(.trailing)
                            .focused($focusedField, equals: .waterCapacity)
                            .onChange(of: form.waterCapacityText) { _, _ in saveState.clearError() }
                        Text(EditableWaterCapacity.unitSymbol)
                            .foregroundStyle(.secondary)
                            .frame(width: 32, alignment: .leading)
                            .accessibilityHidden(true)
                    }
                }
                EditorDialogField(
                    "Rated pressure",
                    hint: "Positive number in \(model.displayUnitSystem.pressureUnit.symbol)",
                    validationMessage: form.ratedPressureValidationMessage
                ) {
                    HStack(spacing: 6) {
                        TextField("Rated pressure", text: $form.ratedPressureText, prompt: Text("200"))
                            .textFieldStyle(.roundedBorder)
                            .multilineTextAlignment(.trailing)
                            .focused($focusedField, equals: .ratedPressure)
                            .onChange(of: form.ratedPressureText) { _, _ in saveState.clearError() }
                        Text(model.displayUnitSystem.pressureUnit.symbol)
                            .foregroundStyle(.secondary)
                            .frame(width: 32, alignment: .leading)
                            .accessibilityHidden(true)
                    }
                }
            }
        }
        .defaultFocus($focusedField, .waterCapacity)
    }

    private func save() async {
        await saveState.saveAndDismiss(
            input: form.makeDraft,
            fallbackMessage: "Could not save gas supply.",
            operation: { await model.saveGasSupply($0) },
            errorMessage: { model.errorMessage },
            dismiss: { dismiss() }
        )
    }
}

/// Chooser for adding a Gas supply to a dive (SPEC §2.2): every published
/// Cylinder preset as Single and Doubles (excluding Custom), with the
/// configured default preselected. Confirming uses the existing primary/air/DIN
/// Gas-supply semantics; cancelling leaves the dive untouched.
struct DiveGasSupplyChooserSheet: View {
    let model: DiveDetailViewModel
    @State private var isAdding = false
    @FocusState private var focusedOption: DefaultCylinder?
    @Environment(\.dismiss) private var dismiss

    init(model: DiveDetailViewModel) {
        self.model = model
    }

    var body: some View {
        EditorDialogSheet(
            title: "Add gas supply",
            saveTitle: "Add",
            isSaveDisabled: false,
            isSaving: isAdding,
            errorMessage: model.errorMessage,
            maximumHeight: 520,
            onCancel: {
                model.cancelGasSupplyChooser()
                dismiss()
            },
            onSave: { Task { await confirm() } }
        ) {
            Section("Cylinder set") {
                ForEach(model.gasSupplyChooserOptions, id: \.self) { option in
                    cylinderOptionRow(option, selection: model.gasSupplyChooserSelection)
                }
            }
        }
        .defaultFocus($focusedOption, model.gasSupplyChooserSelection)
        .accessibilityIdentifier("gas-supply-chooser")
    }

    @ViewBuilder
    private func cylinderOptionRow(
        _ option: DefaultCylinder,
        selection: DefaultCylinder
    ) -> some View {
        let label = option.displayLabel(unitSystem: model.displayUnitSystem)
        let isSelected = option == selection
        Button {
            model.gasSupplyChooserSelection = option
        } label: {
            HStack(spacing: 8) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                    .accessibilityHidden(true)
                Text(label)
                    .foregroundStyle(.primary)
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focused($focusedOption, equals: option)
        .accessibilityLabel(label)
        .accessibilityValue(isSelected ? "Selected" : "")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier(
            "gas-supply-chooser-\(option.preset.rawValue)-\(option.count.rawValue)"
        )
    }

    private func confirm() async {
        guard !isAdding else { return }
        isAdding = true
        defer { isAdding = false }
        if await model.confirmGasSupplyChooser() != nil {
            dismiss()
        }
    }
}

/// Sheet presenting the offline pre-dive weight lookup prefilled from a
/// dive's weight-check card (SPEC §6.4). Uses the shared sheet toolbar so
/// Done (and Escape) always dismiss it.
struct DiveWeightCheckLookupSheet: View {
    let dive: Dive
    let check: WeightCheck?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                DiveWeightCheckLookupPanel(
                    dive: dive,
                    check: check,
                    title: "",
                    allowsSelection: false
                )
                .padding()
            }
            .navigationTitle("Pre-dive weight lookup")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        dismiss()
                    }
                    .keyboardShortcut(.cancelAction)
                }
            }
        }
        .frame(minWidth: EditorDialogMetrics.minimumWidth)
    }
}

/// Weight-check entry on dive detail (SPEC §2.3, §6.2), prefilled with the
/// dive's configuration, water type and link and carrying a date/time field
/// plus neutral-check reserve gas.
struct DiveWeightCheckEditorSheet: View {
    let model: DiveDetailViewModel
    @State private var form: WeightCheckFormModel
    @State private var isSaving = false
    @Environment(\.dismiss) private var dismiss

    init(model: DiveDetailViewModel) {
        self.model = model
        _form = State(initialValue: model.makeWeightCheckForm())
    }

    var body: some View {
        @Bindable var form = form
        NavigationStack {
            Form {
                Section("Weight check") {
                    DatePicker(
                        "Date & time",
                        selection: $form.dateTime,
                        displayedComponents: [.date, .hourAndMinute]
                    )
                    Picker("Configuration", selection: $form.configurationID) {
                        Text("Select configuration").tag(UUID?.none)
                        ForEach(model.allEquipmentConfigurations) { configuration in
                            Text(configuration.name).tag(Optional(configuration.id))
                        }
                    }
                    Picker("Water type", selection: $form.waterType) {
                        ForEach(WaterType.allCases, id: \.self) { type in
                            Text(type.displayName).tag(type)
                        }
                    }
                }
                Section("Weight & distribution") {
                    weightedField("Total weight", text: $form.totalWeightText)
                    ForEach(WeightDistribution.Bucket.allCases, id: \.self) { bucket in
                        weightedField(bucket.weightCheckFieldLabel, text: bucketTextBinding(bucket))
                    }
                }
                Section("Gas state") {
                    Picker("Gas state", selection: $form.gasStateChoice) {
                        ForEach(WeightCheckGasStateChoice.allCases) { choice in
                            Text(choice.title).tag(choice)
                        }
                    }
                    if form.gasStateChoice == .pressure {
                        HStack {
                            TextField("Pressure", text: $form.pressureText)
                            Text(form.pressureUnitSymbol)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                Section("Outcome") {
                    Picker("Outcome", selection: $form.outcomeChoice) {
                        ForEach(WeightCheckOutcomeChoice.allCases) { choice in
                            Text(choice.title).tag(choice)
                        }
                    }
                    if form.outcomeChoice == .neutral {
                        HStack {
                            Text("Stop depth (optional)")
                            TextField("0", text: $form.stopDepthText)
                                .frame(maxWidth: 100)
                            Text(form.depthUnitSymbol)
                                .foregroundStyle(.secondary)
                        }
                        HStack {
                            Text("Reserve gas (optional)")
                            TextField("0", text: $form.reserveGasText)
                                .frame(maxWidth: 100)
                            Text(form.pressureUnitSymbol)
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        weightedField(
                            form.outcomeChoice == .overweighted ? "Overweighted by" : "Underweighted by",
                            text: $form.outcomeAmountText
                        )
                    }
                    TextField("Notes", text: $form.notes)
                }
                if !form.validationIssues.isEmpty {
                    Section("Validation") {
                        ForEach(form.validationIssues, id: \.self) { issue in
                            Text(issue.message)
                                .font(.caption)
                                .foregroundStyle(.orange)
                        }
                    }
                }
                if let errorMessage = model.errorMessage {
                    Section {
                        Text(errorMessage)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("Log weight check")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .keyboardShortcut(.cancelAction)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        Task {
                            isSaving = true
                            defer { isSaving = false }
                            if await model.saveWeightCheck(form) {
                                dismiss()
                            }
                        }
                    }
                    .disabled(!form.isValid || isSaving)
                }
            }
        }
        .frame(minWidth: 380, minHeight: 520)
    }

    private func bucketTextBinding(_ bucket: WeightDistribution.Bucket) -> Binding<String> {
        Binding(
            get: { form.bucketTexts[bucket] ?? "" },
            set: { form.bucketTexts[bucket] = $0 }
        )
    }

    private func weightedField(_ label: String, text: Binding<String>) -> some View {
        HStack {
            Text(label)
            TextField("0.0", text: text)
                .multilineTextAlignment(.trailing)
            Text(form.massUnitSymbol)
                .foregroundStyle(.secondary)
        }
    }
}
