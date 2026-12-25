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
            isSaveDisabled: !form.canSave,
            isSaving: saveState.isSaving,
            errorMessage: saveState.errorMessage,
            onCancel: { dismiss() },
            onSave: { Task { await save() } }
        ) {
            Section("Cylinder") {
                EditorDialogField("Preset") {
                    Picker("Preset", selection: $form.preset) {
                        ForEach(CylinderPresetCatalog.presetOrder + [.custom], id: \.self) { preset in
                            Text(EquipmentWeightsDisplay.cylinderPresetTitle(preset))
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
                    hint: "Positive number in \(model.displayUnitSystem.volumeUnit.symbol)",
                    validationMessage: form.waterCapacityValidationMessage
                ) {
                    HStack(spacing: 6) {
                        TextField("Water capacity", text: $form.waterCapacityText, prompt: Text("12"))
                            .textFieldStyle(.roundedBorder)
                            .multilineTextAlignment(.trailing)
                            .focused($focusedField, equals: .waterCapacity)
                            .accessibilityLabel("Water capacity (\(model.displayUnitSystem.volumeUnit.symbol))")
                            .onChange(of: form.waterCapacityText) { _, _ in saveState.clearError() }
                        Text(model.displayUnitSystem.volumeUnit.symbol)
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
                            .accessibilityLabel("Rated pressure (\(model.displayUnitSystem.pressureUnit.symbol))")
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
        guard let draft = form.makeDraft() else { return }
        let saved = await saveState.save {
            let succeeded = await model.saveGasSupply(draft)
            return succeeded ? nil : (model.errorMessage ?? "Could not save gas supply.")
        }
        if saved {
            dismiss()
        }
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
                    weightedField("Ditchable", text: $form.ditchableText)
                    weightedField("Plate / P-weight", text: $form.backplateText)
                    weightedField("Trim pockets", text: $form.trimPocketsText)
                    weightedField("Ankle / other", text: $form.ankleOtherText)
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
