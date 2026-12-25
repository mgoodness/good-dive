#if DEBUG
import SwiftUI
import GoodDiveDomain

/// PROTOTYPE — throwaway, not production.
///
/// Answers: "Which weight-check entry shape should the app use — a shared form
/// body in two hosts (A), one dialog with two entry points (B), or today's two
/// independent layouts (C)?"
///
/// Run with `scripts/prototype-weight-check-form.sh`. Three variants mount in
/// place of the real weight-check entry on the Equipment & weights screen,
/// switchable from the floating bottom bar (or ← / → keys). Save is inert: the
/// fields bind to a local `WeightCheckFormModel` and the footer surfaces the
/// parsed/validation state.

@MainActor
@Observable
final class PrototypeWeightCheckState {
    var variant: PrototypeWeightCheckVariant = .a

    static var isEnabled: Bool {
        ProcessInfo.processInfo.environment["GOODDIVE_PROTOTYPE_WEIGHT_CHECK"] == "1"
    }

    func next() {
        let all = PrototypeWeightCheckVariant.allCases
        guard let index = all.firstIndex(of: variant) else { return }
        variant = all[(index + 1) % all.count]
    }

    func previous() {
        let all = PrototypeWeightCheckVariant.allCases
        guard let index = all.firstIndex(of: variant) else { return }
        variant = all[(index - 1 + all.count) % all.count]
    }
}

enum PrototypeWeightCheckVariant: String, CaseIterable, Identifiable {
    case a
    case b
    case c

    var id: String { rawValue }

    var title: String {
        switch self {
        case .a: return "Shared body, two hosts"
        case .b: return "One dialog, two entry points"
        case .c: return "Status quo (two layouts)"
        }
    }
}

struct PrototypeSwitcherBar: View {
    let variant: PrototypeWeightCheckVariant
    let onPrevious: () -> Void
    let onNext: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            Button {
                onPrevious()
            } label: {
                Image(systemName: "chevron.left")
            }
            .buttonStyle(.plain)

            Text("PROTOTYPE · \(variant.rawValue.uppercased()) — \(variant.title)")
                .font(.callout.monospaced())

            Button {
                onNext()
            } label: {
                Image(systemName: "chevron.right")
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Capsule().fill(Color.black.opacity(0.85)))
        .foregroundStyle(.white)
        .overlay(Capsule().stroke(Color.white.opacity(0.25)))
        .shadow(radius: 8)
        .onKeyPress(.leftArrow) {
            onPrevious()
            return .handled
        }
        .onKeyPress(.rightArrow) {
            onNext()
            return .handled
        }
        .focusable()
    }
}

/// The unified weight-check fields body the prototype is proposing: labelled
/// rows, units attached to fields, validation surfaced inline per field and in
/// the footer — usable both inside `EditorDialogSheet` and inside a card.
@MainActor
struct PrototypeWeightCheckFields: View {
    @Bindable var form: WeightCheckFormModel
    let configurations: [EquipmentConfiguration]
    let dives: [Dive]
    let showsLinkedDive: Bool

    var body: some View {
        EditorDialogField("Configuration", validationMessage: fieldMessage(.missingConfiguration)) {
            Picker("Configuration", selection: $form.configurationID) {
                Text("Select configuration").tag(UUID?.none)
                ForEach(configurations) { configuration in
                    Text(configuration.name).tag(Optional(configuration.id))
                }
            }
        }
        EditorDialogField("Date & time") {
            DatePicker(
                "Date & time",
                selection: $form.dateTime,
                displayedComponents: [.date, .hourAndMinute]
            )
            .labelsHidden()
        }
        EditorDialogField("Water type") {
            Picker("Water type", selection: $form.waterType) {
                ForEach(WaterType.allCases, id: \.self) { type in
                    Text(WeightPresentationFormatting.waterType(type)).tag(type)
                }
            }
        }
        massRow(
            "Total weight",
            text: $form.totalWeightText,
            validation: totalWeightMessage
        )
        massRow("Ditchable", text: $form.ditchableText, validation: bucketMessage(.ditchable))
        massRow("Plate / P-weight", text: $form.backplateText, validation: bucketMessage(.backplate))
        massRow("Trim pockets", text: $form.trimPocketsText, validation: bucketMessage(.trimPockets))
        massRow("Ankle / other", text: $form.ankleOtherText, validation: bucketMessage(.ankleOther))
        EditorDialogField("Gas state", validationMessage: fieldMessage(.invalidGasPressure)) {
            Picker("Gas state", selection: $form.gasStateChoice) {
                ForEach(WeightCheckGasStateChoice.allCases) { choice in
                    Text(choice.title).tag(choice)
                }
            }
        }
        if form.gasStateChoice == .pressure {
            EditorDialogField("Pressure") {
                unitField(text: $form.pressureText, unit: form.pressureUnitSymbol)
            }
        }
        EditorDialogField("Outcome", validationMessage: outcomeMessage) {
            Picker("Outcome", selection: $form.outcomeChoice) {
                ForEach(WeightCheckOutcomeChoice.allCases) { choice in
                    Text(choice.title).tag(choice)
                }
            }
        }
        if form.outcomeChoice == .neutral {
            EditorDialogField("Stop depth (optional)", validationMessage: fieldMessage(.invalidStopDepth)) {
                unitField(text: $form.stopDepthText, unit: form.depthUnitSymbol)
            }
            EditorDialogField("Reserve gas (optional)", validationMessage: fieldMessage(.invalidReserveGas)) {
                unitField(text: $form.reserveGasText, unit: form.pressureUnitSymbol)
            }
        } else {
            massRow(
                form.outcomeChoice == .overweighted ? "Overweighted by" : "Underweighted by",
                text: $form.outcomeAmountText,
                validation: outcomeAmountMessage
            )
        }
        EditorDialogField("Notes") {
            TextField("Notes", text: $form.notes)
                .textFieldStyle(.roundedBorder)
        }
        if showsLinkedDive {
            EditorDialogField("Linked dive", validationMessage: fieldMessage(.linkedDiveAlreadyHasWeightCheck(diveID: UUID()))) {
                Picker("Linked dive", selection: $form.linkedDiveID) {
                    Text("None").tag(UUID?.none)
                    ForEach(dives) { dive in
                        Text(EquipmentWeightsDisplay.diveTitle(dive)).tag(Optional(dive.id))
                    }
                }
            }
        }
    }

    private func massRow(
        _ label: String,
        text: Binding<String>,
        validation: String?
    ) -> some View {
        EditorDialogField(label, validationMessage: validation) {
            unitField(text: text, unit: form.massUnitSymbol)
        }
    }

    private func unitField(text: Binding<String>, unit: String) -> some View {
        HStack(spacing: 6) {
            TextField("0.0", text: text)
                .textFieldStyle(.roundedBorder)
                .multilineTextAlignment(.trailing)
            Text(unit)
                .foregroundStyle(.secondary)
                .frame(width: 32, alignment: .leading)
        }
    }

    private func fieldMessage(_ issue: WeightCheckFormIssue) -> String? {
        form.validationIssues.contains(issue) ? issue.message : nil
    }

    private var totalWeightMessage: String? {
        guard let issue = form.validationIssues.first(where: { issue in
            if case .invalidMass(field: .total) = issue { return true }
            if case .missingTotalWeight = issue { return true }
            return false
        }) else { return nil }
        return issue.message
    }

    private func bucketMessage(_ field: WeightCheckMassField) -> String? {
        guard let issue = form.validationIssues.first(where: { issue in
            if case .invalidMass(field: field) = issue { return true }
            return false
        }) else { return nil }
        return issue.message
    }

    private var outcomeMessage: String? {
        guard let issue = form.validationIssues.first(where: { issue in
            switch issue {
            case .missingOutcomeAmount, .invalidOutcomeAmount: return true
            default: return false
            }
        }) else { return nil }
        return issue.message
    }

    private var outcomeAmountMessage: String? {
        outcomeMessage
    }
}

/// Surface the parsed state after every edit so the variant differences are
/// about shape, not hidden behaviour.
@MainActor
struct PrototypeWeightCheckFooter: View {
    let form: WeightCheckFormModel

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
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
            Text(
                form.isValid
                    ? "PROTOTYPE state: valid — Save would dismiss"
                    : "PROTOTYPE state: \(form.validationIssues.count) validation issue(s)"
            )
            .font(.caption.monospaced())
            .foregroundStyle(form.isValid ? .green : .orange)
        }
    }
}

@MainActor
struct PrototypeWeightCheckEntry: View {
    let model: EquipmentWeightsViewModel
    let presentation: EquipmentWeightsPresentation
    let variant: PrototypeWeightCheckVariant

    @State private var cardForm: WeightCheckFormModel
    @State private var dialogForm: WeightCheckFormModel
    @State private var showsDialog = false

    init(
        model: EquipmentWeightsViewModel,
        presentation: EquipmentWeightsPresentation,
        variant: PrototypeWeightCheckVariant
    ) {
        self.model = model
        self.presentation = presentation
        self.variant = variant
        _cardForm = State(initialValue: model.makeWeightCheckForm())
        _dialogForm = State(initialValue: model.makeWeightCheckForm())
    }

    var body: some View {
        switch variant {
        case .a:
            variantA
        case .b:
            variantB
        case .c:
            variantC
        }
    }

    // MARK: A — shared body, two hosts

    private var variantA: some View {
        VStack(alignment: .leading, spacing: 14) {
            EquipmentCard(title: "Log a weight check — PROTOTYPE A · card host") {
                VStack(alignment: .leading, spacing: 10) {
                    PrototypeWeightCheckFields(
                        form: cardForm,
                        configurations: presentation.configurations,
                        dives: presentation.dives,
                        showsLinkedDive: true
                    )
                    PrototypeWeightCheckFooter(form: cardForm)
                    Button("Log weight check (inert)") {}
                        .buttonStyle(.borderedProminent)
                        .disabled(!cardForm.isValid)
                }
            }
            Button("Open the same body in the dialog host…") {
                showsDialog = true
            }
            .buttonStyle(.bordered)
        }
        .sheet(isPresented: $showsDialog) {
            EditorDialogSheet(
                title: "Log weight check — PROTOTYPE A · dialog host",
                isSaveDisabled: !dialogForm.isValid,
                onCancel: { showsDialog = false },
                onSave: { showsDialog = false }
            ) {
                Section("Weight check") {
                    PrototypeWeightCheckFields(
                        form: dialogForm,
                        configurations: presentation.configurations,
                        dives: presentation.dives,
                        showsLinkedDive: false
                    )
                }
                Section {
                    PrototypeWeightCheckFooter(form: dialogForm)
                }
            }
        }
    }

    // MARK: B — one dialog, two entry points

    private var variantB: some View {
        EquipmentCard(title: "Log a weight check — PROTOTYPE B") {
            VStack(alignment: .leading, spacing: 8) {
                if let latest = presentation.configurationChecks.first {
                    Text("Last check: \(WeightPresentationFormatting.mass(latest.totalWeight, in: formUnitSystem, increment: 0.1)) · \(latest.waterType.displayName)")
                        .foregroundStyle(.secondary)
                } else {
                    Text("No weight checks logged for this configuration and water type.")
                        .foregroundStyle(.secondary)
                }
                Button("Log weight check…") {
                    showsDialog = true
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .sheet(isPresented: $showsDialog) {
            EditorDialogSheet(
                title: "Log weight check — PROTOTYPE B",
                isSaveDisabled: !dialogForm.isValid,
                onCancel: { showsDialog = false },
                onSave: { showsDialog = false }
            ) {
                Section("Weight check") {
                    PrototypeWeightCheckFields(
                        form: dialogForm,
                        configurations: presentation.configurations,
                        dives: presentation.dives,
                        showsLinkedDive: true
                    )
                }
                Section {
                    PrototypeWeightCheckFooter(form: dialogForm)
                }
            }
        }
    }

    private var formUnitSystem: UnitSystem {
        presentation.settings.displayUnitSystem
    }

    // MARK: C — status quo baseline (two independent layouts)

    private var variantC: some View {
        VStack(alignment: .leading, spacing: 14) {
            WeightCheckFormSection(model: model, presentation: presentation)
            Button("Open the current dive-detail sheet…") {
                showsDialog = true
            }
            .buttonStyle(.bordered)
        }
        .sheet(isPresented: $showsDialog) {
            PrototypeStatusQuoSheet(
                form: dialogForm,
                configurations: presentation.configurations
            )
        }
    }
}

/// Replica of today's `DiveWeightCheckEditorSheet`: bare `Form` in a
/// `NavigationStack`, loose unit texts, bottom Validation section.
@MainActor
private struct PrototypeStatusQuoSheet: View {
    @Bindable var form: WeightCheckFormModel
    let configurations: [EquipmentConfiguration]

    var body: some View {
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
                        ForEach(configurations) { configuration in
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
            }
            .navigationTitle("Log weight check")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {}
                        .keyboardShortcut(.cancelAction)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {}
                        .disabled(!form.isValid)
                        .keyboardShortcut(.defaultAction)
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
#endif
