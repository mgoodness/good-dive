import SwiftUI
import GoodDiveDomain

/// Sheet for entering or editing a dive's Gas supply cylinder capacity so an
/// imported/manual dive can produce a Dive SCR (SPEC §2.2, §5.2).
struct DiveGasSupplyEditorSheet: View {
    let model: DiveDetailViewModel
    @State private var draft: DiveGasSupplyDraft
    @State private var isSaving = false
    @Environment(\.dismiss) private var dismiss

    init(model: DiveDetailViewModel, draft: DiveGasSupplyDraft) {
        self.model = model
        _draft = State(initialValue: draft)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Cylinder") {
                    Picker("Preset", selection: $draft.preset) {
                        ForEach(CylinderPresetCatalog.presetOrder + [.custom], id: \.self) { preset in
                            Text(EquipmentWeightsDisplay.cylinderPresetTitle(preset))
                                .tag(preset)
                        }
                    }
                    TextField("Cylinder name", text: $draft.name)
                    Picker("Count", selection: $draft.count) {
                        Text("Single").tag(CylinderCount.single)
                        Text("Doubles").tag(CylinderCount.doubles)
                    }
                    HStack {
                        TextField("Water capacity", text: $draft.waterCapacityText)
                        Text(model.displayUnitSystem.volumeUnit.symbol)
                            .foregroundStyle(.secondary)
                    }
                    HStack {
                        TextField("Rated pressure", text: $draft.ratedPressureText)
                        Text(model.displayUnitSystem.pressureUnit.symbol)
                            .foregroundStyle(.secondary)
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
            .navigationTitle("Edit gas supply")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        Task {
                            isSaving = true
                            defer { isSaving = false }
                            if await model.saveGasSupply(draft) {
                                dismiss()
                            }
                        }
                    }
                    .disabled(isSaving)
                }
            }
        }
        .frame(minWidth: 360, minHeight: 360)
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
