import SwiftUI
import GoodDiveDomain

struct WeightCheckFormSection: View {
    let model: EquipmentWeightsViewModel
    let presentation: EquipmentWeightsPresentation

    @State private var form: WeightCheckFormModel
    @State private var isSaving = false
    @State private var confirmationMessage: String?

    init(
        model: EquipmentWeightsViewModel,
        presentation: EquipmentWeightsPresentation
    ) {
        self.model = model
        self.presentation = presentation
        _form = State(initialValue: model.makeWeightCheckForm())
    }

    var body: some View {
        @Bindable var form = form
        EquipmentCard(title: "Log a weight check") {
            VStack(alignment: .leading, spacing: 10) {
                Picker("Configuration", selection: $form.configurationID) {
                    Text("Select configuration").tag(UUID?.none)
                    ForEach(presentation.configurations) { configuration in
                        Text(configuration.name).tag(Optional(configuration.id))
                    }
                }

                DatePicker(
                    "Date & time",
                    selection: $form.dateTime,
                    displayedComponents: [.date, .hourAndMinute]
                )

                Picker("Water type", selection: $form.waterType) {
                    ForEach(WaterType.allCases, id: \.self) { type in
                        Text(WeightPresentationFormatting.waterType(type)).tag(type)
                    }
                }

                massField(
                    label: "Total weight",
                    text: $form.totalWeightText,
                    unit: form.massUnitSymbol
                )

                VStack(alignment: .leading, spacing: 6) {
                    Text("Distribution buckets")
                        .font(.subheadline.weight(.semibold))
                    massField(label: "Ditchable", text: $form.ditchableText, unit: form.massUnitSymbol)
                    massField(
                        label: "Plate / P-weight",
                        text: $form.backplateText,
                        unit: form.massUnitSymbol
                    )
                    massField(
                        label: "Trim pockets",
                        text: $form.trimPocketsText,
                        unit: form.massUnitSymbol
                    )
                    massField(
                        label: "Ankle / other",
                        text: $form.ankleOtherText,
                        unit: form.massUnitSymbol
                    )
                    if let distributed = form.parsedDistributionTotal,
                        let total = form.parsedTotal,
                        distributed != total
                    {
                        Text(
                            "Buckets total \(WeightPresentationFormatting.mass(distributed, in: form.unitSystem, increment: 0.1)) — must equal \(WeightPresentationFormatting.mass(total, in: form.unitSystem, increment: 0.1))."
                        )
                        .font(.caption)
                        .foregroundStyle(.orange)
                    } else if let distributed = form.parsedDistributionTotal {
                        Text(
                            "Buckets total \(WeightPresentationFormatting.mass(distributed, in: form.unitSystem, increment: 0.1))"
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                }

                Picker("Gas state", selection: $form.gasStateChoice) {
                    ForEach(WeightCheckGasStateChoice.allCases) { choice in
                        Text(choice.title).tag(choice)
                    }
                }
                if form.gasStateChoice == .pressure {
                    HStack {
                        Text("Pressure")
                        TextField("0", text: $form.pressureText)
                            .textFieldStyle(.roundedBorder)
                            .frame(maxWidth: 120)
                        Text(form.pressureUnitSymbol)
                            .foregroundStyle(.secondary)
                    }
                }

                Picker("Outcome", selection: $form.outcomeChoice) {
                    ForEach(WeightCheckOutcomeChoice.allCases) { choice in
                        Text(choice.title).tag(choice)
                    }
                }
                if form.outcomeChoice == .overweighted || form.outcomeChoice == .underweighted {
                    massField(
                        label: form.outcomeChoice == .overweighted
                            ? "Overweighted by" : "Underweighted by",
                        text: $form.outcomeAmountText,
                        unit: form.massUnitSymbol
                    )
                } else {
                    HStack {
                        Text("Stop depth (optional)")
                        TextField("0", text: $form.stopDepthText)
                            .textFieldStyle(.roundedBorder)
                            .frame(maxWidth: 120)
                        Text(form.depthUnitSymbol)
                            .foregroundStyle(.secondary)
                    }
                    HStack {
                        Text("Reserve gas (optional)")
                        TextField("0", text: $form.reserveGasText)
                            .textFieldStyle(.roundedBorder)
                            .frame(maxWidth: 120)
                        Text(form.pressureUnitSymbol)
                            .foregroundStyle(.secondary)
                    }
                }

                TextField("Notes", text: $form.notes)

                Picker("Linked dive", selection: $form.linkedDiveID) {
                    Text("None").tag(UUID?.none)
                    ForEach(presentation.dives) { dive in
                        Text(EquipmentWeightsDisplay.diveTitle(dive))
                            .tag(Optional(dive.id))
                    }
                }

                if !form.validationIssues.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(form.validationIssues, id: \.self) { issue in
                            Text(issue.message)
                                .font(.caption)
                                .foregroundStyle(.orange)
                        }
                    }
                }

                if let errorMessage = model.errorMessage {
                    Text(errorMessage)
                        .font(.caption)
                        .foregroundStyle(.red)
                }

                HStack(spacing: 10) {
                    Button("Log weight check") {
                        Task { await save() }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!form.isValid || isSaving)

                    if let confirmationMessage {
                        Text(confirmationMessage)
                            .font(.caption)
                            .foregroundStyle(.green)
                    }
                }
            }
        }
        .onChange(of: model.selectedConfigurationID) { _, newValue in
            form.configurationID = newValue
        }
        .onChange(of: model.selectedWaterType) { _, newValue in
            form.waterType = newValue
        }
    }

    private func massField(
        label: String,
        text: Binding<String>,
        unit: String
    ) -> some View {
        HStack {
            Text(label)
            TextField("0.0", text: text)
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: 120)
            Text(unit)
                .foregroundStyle(.secondary)
        }
    }

    private func save() async {
        isSaving = true
        defer { isSaving = false }
        if let saved = await model.saveWeightCheck(form) {
            confirmationMessage = "Saved weight check."
            form = model.makeWeightCheckForm(linkedDiveID: saved.linkedDiveID)
        } else {
            confirmationMessage = nil
        }
    }
}
