import SwiftUI
import GoodDiveDomain

/// Sheet for editing Good Dive-owned logbook metadata and reusable links
/// (SPEC §2.4; ADR-0007). Imported readings stay read-only on dive detail.
struct DiveLogbookEditorView: View {
    let model: DiveDetailViewModel
    @State private var form: DiveLogbookEditorFormModel
    @State private var saveState = EditorDialogSaveState()
    @State private var addFailureMessage: String?
    @State private var newSiteName = ""
    @State private var newTeammateName = ""
    @State private var newLabelName = ""
    @FocusState private var focusedField: Field?
    @Environment(\.dismiss) private var dismiss

    private enum Field: Hashable {
        case name
        case diveNumber
        case weather
        case visibility
        case airTemperature
        case startPressure
        case endPressure
        case duration
        case averageDepth
        case scrOverride
        case notes
    }

    private static let minimumWidth: CGFloat = 520
    private static let maximumHeight: CGFloat = 680

    init(model: DiveDetailViewModel) {
        self.model = model
        _form = State(initialValue: DiveLogbookEditorFormModel(draft: model.logbookDraft))
    }

    var body: some View {
        EditorDialogSheet(
            title: "Edit logbook",
            isSaveDisabled: !form.canSave || model.isWorking,
            isSaving: saveState.isSaving,
            errorMessage: saveState.errorMessage ?? addFailureMessage,
            minimumWidth: Self.minimumWidth,
            maximumHeight: Self.maximumHeight,
            onCancel: { dismiss() },
            onSave: {
                Task { await save() }
            }
        ) {
            diveSection
            peopleAndLabelsSection
            conditionsAndEntrySection
            linksSection
            overridesSection
            notesSection
        }
        .defaultFocus($focusedField, .name)
        .onChange(of: form.draft) { _, _ in
            saveState.clearError()
            addFailureMessage = nil
        }
    }

    // MARK: Sections

    private var diveSection: some View {
        @Bindable var form = form
        return Section("Dive & site") {
            EditorDialogField("Name", hint: "Optional") {
                TextField("Name", text: $form.draft.name, prompt: Text("Dive name"))
                    .textFieldStyle(.roundedBorder)
                    .multilineTextAlignment(.leading)
                    .focused($focusedField, equals: .name)
            }
            EditorDialogField(
                "Dive number",
                hint: "Optional",
                validationMessage: form.diveNumberValidationMessage
            ) {
                TextField("Dive number", text: $form.draft.diveNumber, prompt: Text("1"))
                    .textFieldStyle(.roundedBorder)
                    .multilineTextAlignment(.leading)
                    #if os(iOS)
                    .keyboardType(.numberPad)
                    #endif
                    .focused($focusedField, equals: .diveNumber)
            }
            EditorDialogField("Dive site") {
                Picker("Dive site", selection: $form.draft.diveSiteID) {
                    Text("None").tag(Optional<UUID>.none)
                    ForEach(model.allSites) { site in
                        Text(site.name).tag(Optional(site.id))
                    }
                }
            }
            HStack(spacing: 8) {
                TextField("New site name", text: $newSiteName)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityLabel("New site name")
                    .onChange(of: newSiteName) { _, _ in addFailureMessage = nil }
                Button("Add") {
                    let name = newSiteName
                    Task {
                        if let site = await model.createSite(name: name) {
                            form.draft.diveSiteID = site.id
                            newSiteName = ""
                            addFailureMessage = nil
                        } else {
                            addFailureMessage = model.errorMessage ?? "Could not create dive site."
                        }
                    }
                }
                .buttonStyle(.bordered)
                .disabled(trimmed(newSiteName).isEmpty)
                .accessibilityLabel("Add dive site")
            }
        }
    }

    private var peopleAndLabelsSection: some View {
        @Bindable var form = form
        return Section("People & labels") {
            Text("Teammates")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            ForEach(model.allTeammates) { teammate in
                Toggle(
                    teammate.name,
                    isOn: Binding(
                        get: { form.draft.teammateIDs.contains(teammate.id) },
                        set: { isOn in
                            if isOn {
                                form.draft.teammateIDs.insert(teammate.id)
                            } else {
                                form.draft.teammateIDs.remove(teammate.id)
                            }
                        }
                    )
                )
                #if os(macOS)
                .toggleStyle(.checkbox)
                #endif
                .accessibilityLabel(teammate.name)
            }
            HStack(spacing: 8) {
                TextField("New teammate name", text: $newTeammateName)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityLabel("New teammate name")
                    .onChange(of: newTeammateName) { _, _ in addFailureMessage = nil }
                Button("Add") {
                    let name = newTeammateName
                    Task {
                        if let teammate = await model.createTeammate(name: name) {
                            form.draft.teammateIDs.insert(teammate.id)
                            newTeammateName = ""
                            addFailureMessage = nil
                        } else {
                            addFailureMessage = model.errorMessage ?? "Could not create teammate."
                        }
                    }
                }
                .buttonStyle(.bordered)
                .disabled(trimmed(newTeammateName).isEmpty)
                .accessibilityLabel("Add teammate")
            }

            Text("Labels")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.top, 4)
            ForEach(model.allLabels) { label in
                Toggle(
                    label.name,
                    isOn: Binding(
                        get: { form.draft.labelIDs.contains(label.id) },
                        set: { isOn in
                            if isOn {
                                form.draft.labelIDs.insert(label.id)
                            } else {
                                form.draft.labelIDs.remove(label.id)
                            }
                        }
                    )
                )
                #if os(macOS)
                .toggleStyle(.checkbox)
                #endif
                .accessibilityLabel(label.name)
            }
            HStack(spacing: 8) {
                TextField("New label name", text: $newLabelName)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityLabel("New label name")
                    .onChange(of: newLabelName) { _, _ in addFailureMessage = nil }
                Button("Add") {
                    let name = newLabelName
                    Task {
                        if let label = await model.createLabel(name: name) {
                            form.draft.labelIDs.insert(label.id)
                            newLabelName = ""
                            addFailureMessage = nil
                        } else {
                            addFailureMessage = model.errorMessage ?? "Could not create label."
                        }
                    }
                }
                .buttonStyle(.bordered)
                .disabled(trimmed(newLabelName).isEmpty)
                .accessibilityLabel("Add label")
            }
        }
    }

    private var conditionsAndEntrySection: some View {
        @Bindable var form = form
        return Section("Conditions & entry") {
            EditorDialogField("Weather", hint: "Optional") {
                TextField("Weather", text: $form.draft.weather, prompt: Text("Sunny, overcast…"))
                    .textFieldStyle(.roundedBorder)
                    .multilineTextAlignment(.leading)
                    .focused($focusedField, equals: .weather)
            }
            EditorDialogField("Visibility", hint: "Optional") {
                TextField("Visibility", text: $form.draft.visibility, prompt: Text("15 m"))
                    .textFieldStyle(.roundedBorder)
                    .multilineTextAlignment(.leading)
                    .focused($focusedField, equals: .visibility)
            }
            EditorDialogField(
                "Air temperature",
                hint: "Optional",
                validationMessage: form.airTemperatureValidationMessage
            ) {
                HStack(spacing: 8) {
                    TextField(
                        "Air temperature",
                        text: $form.draft.airTemperature,
                        prompt: Text("22")
                    )
                    .textFieldStyle(.roundedBorder)
                    .multilineTextAlignment(.leading)
                    #if os(iOS)
                    .keyboardType(.numbersAndPunctuation)
                    #endif
                    .focused($focusedField, equals: .airTemperature)
                    Picker("Air temperature unit", selection: $form.draft.airTemperatureUnit) {
                        Text("°C").tag(TemperatureUnit.celsius)
                        Text("°F").tag(TemperatureUnit.fahrenheit)
                    }
                    .labelsHidden()
                    #if os(macOS)
                    .pickerStyle(.menu)
                    #else
                    .pickerStyle(.segmented)
                    #endif
                    .fixedSize()
                    .accessibilityLabel("Air temperature unit")
                }
            }
            EditorDialogField("Entry") {
                Picker("Entry", selection: $form.draft.entry) {
                    Text("None").tag(Entry?.none)
                    ForEach(Entry.allCases, id: \.rawValue) { entry in
                        Text(DiveDisplayFormat.entry(entry)).tag(Optional(entry))
                    }
                }
            }
        }
    }

    private var linksSection: some View {
        @Bindable var form = form
        return Section("Links") {
            EditorDialogField("Equipment configuration") {
                Picker("Equipment configuration", selection: $form.draft.equipmentConfigurationID) {
                    Text("None").tag(Optional<UUID>.none)
                    ForEach(model.allEquipmentConfigurations) { configuration in
                        Text(configuration.name).tag(Optional(configuration.id))
                    }
                }
            }
            EditorDialogField("Weight check") {
                Picker("Weight check", selection: $form.draft.weightCheckID) {
                    Text("None").tag(Optional<UUID>.none)
                    ForEach(model.allWeightChecks) { check in
                        Text(weightCheckLabel(check)).tag(Optional(check.id))
                    }
                }
            }
        }
    }

    private var overridesSection: some View {
        @Bindable var form = form
        return Section {
            EditorDialogField(
                "Start pressure",
                validationMessage: form.startPressureValidationMessage
            ) {
                HStack(spacing: 6) {
                    TextField(
                        "Start pressure",
                        text: $form.draft.startPressureText,
                        prompt: Text("200")
                    )
                    .textFieldStyle(.roundedBorder)
                    .multilineTextAlignment(.leading)
                    #if os(iOS)
                    .keyboardType(.decimalPad)
                    #endif
                    .focused($focusedField, equals: .startPressure)
                    Text(model.displayUnitSystem.pressureUnit.symbol)
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
            }
            EditorDialogField(
                "End pressure",
                validationMessage: form.endPressureValidationMessage
            ) {
                HStack(spacing: 6) {
                    TextField(
                        "End pressure",
                        text: $form.draft.endPressureText,
                        prompt: Text("50")
                    )
                    .textFieldStyle(.roundedBorder)
                    .multilineTextAlignment(.leading)
                    #if os(iOS)
                    .keyboardType(.decimalPad)
                    #endif
                    .focused($focusedField, equals: .endPressure)
                    Text(model.displayUnitSystem.pressureUnit.symbol)
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
            }
            EditorDialogField(
                "Duration",
                hint: "mm:ss or seconds",
                validationMessage: form.durationValidationMessage
            ) {
                TextField("Duration", text: $form.draft.durationText, prompt: Text("45:00"))
                    .textFieldStyle(.roundedBorder)
                    .multilineTextAlignment(.leading)
                    .focused($focusedField, equals: .duration)
            }
            EditorDialogField(
                "Average depth",
                validationMessage: form.averageDepthValidationMessage
            ) {
                HStack(spacing: 6) {
                    TextField(
                        "Average depth",
                        text: $form.draft.averageDepthText,
                        prompt: Text("18")
                    )
                    .textFieldStyle(.roundedBorder)
                    .multilineTextAlignment(.leading)
                    #if os(iOS)
                    .keyboardType(.decimalPad)
                    #endif
                    .focused($focusedField, equals: .averageDepth)
                    Text(model.displayUnitSystem.depthUnit.symbol)
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
            }
            EditorDialogField(
                "SCR override",
                validationMessage: form.scrOverrideValidationMessage
            ) {
                HStack(spacing: 6) {
                    TextField(
                        "SCR override",
                        text: $form.draft.scrOverrideText,
                        prompt: Text("0.9")
                    )
                    .textFieldStyle(.roundedBorder)
                    .multilineTextAlignment(.leading)
                    #if os(iOS)
                    .keyboardType(.decimalPad)
                    #endif
                    .focused($focusedField, equals: .scrOverride)
                    Text(scrUnitSymbol)
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
            }
        } header: {
            Text("Pressures & SCR override")
        } footer: {
            Text("Entered values are saved as Overrides with user + time provenance.")
                .foregroundStyle(.secondary)
        }
    }

    private var notesSection: some View {
        @Bindable var form = form
        return Section("Notes") {
            EditorDialogField("Notes", hint: "Optional") {
                TextField("Notes", text: $form.draft.notes, prompt: Text("Free-form notes"), axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .multilineTextAlignment(.leading)
                    .lineLimit(3...6)
                    .focused($focusedField, equals: .notes)
            }
        }
    }

    // MARK: Saving

    private func save() async {
        guard let draftToSave = form.makeDraft() else { return }
        let saved = await saveState.save {
            let didSave = await model.saveLogbook(draftToSave)
            return didSave ? nil : (model.errorMessage ?? "Could not save logbook.")
        }
        if saved {
            dismiss()
        }
    }

    // MARK: Helpers

    private var scrUnitSymbol: String {
        model.dive?.unitSystem.scrUnitSymbol ?? model.displayUnitSystem.scrUnitSymbol
    }

    private func trimmed(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func weightCheckLabel(_ check: WeightCheck) -> String {
        let date = check.dateTime.formatted(date: .abbreviated, time: .shortened)
        if let notes = check.notes, !notes.isEmpty {
            return "\(date) · \(notes)"
        }
        return date
    }
}
