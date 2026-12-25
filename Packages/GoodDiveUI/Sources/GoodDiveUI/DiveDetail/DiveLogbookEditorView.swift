import SwiftUI
import GoodDiveDomain

/// Sheet for editing Good Dive-owned logbook metadata and reusable links
/// (SPEC §2.4; ADR-0007). Imported readings stay read-only on dive detail.
struct DiveLogbookEditorView: View {
    let model: DiveDetailViewModel
    @State private var draft: DiveLogbookDraft
    @State private var newSiteName = ""
    @State private var newTeammateName = ""
    @State private var newLabelName = ""
    @Environment(\.dismiss) private var dismiss

    init(model: DiveDetailViewModel) {
        self.model = model
        _draft = State(initialValue: model.logbookDraft)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Dive") {
                    TextField("Name", text: $draft.name)
                    TextField("Dive number", text: $draft.diveNumber)
                        #if os(iOS)
                        .keyboardType(.numberPad)
                        #endif

                    Picker("Dive site", selection: $draft.diveSiteID) {
                        Text("None").tag(Optional<UUID>.none)
                        ForEach(model.allSites) { site in
                            Text(site.name).tag(Optional(site.id))
                        }
                    }

                    HStack {
                        TextField("New site name", text: $newSiteName)
                        Button("Add") {
                            let name = newSiteName
                            Task {
                                if let site = await model.createSite(name: name) {
                                    draft.diveSiteID = site.id
                                    newSiteName = ""
                                }
                            }
                        }
                        .disabled(trimmed(newSiteName).isEmpty)
                    }
                }

                Section("Teammates") {
                    ForEach(model.allTeammates) { teammate in
                        Toggle(
                            teammate.name,
                            isOn: Binding(
                                get: { draft.teammateIDs.contains(teammate.id) },
                                set: { isOn in
                                    if isOn {
                                        draft.teammateIDs.insert(teammate.id)
                                    } else {
                                        draft.teammateIDs.remove(teammate.id)
                                    }
                                }
                            )
                        )
                    }
                    HStack {
                        TextField("New teammate name", text: $newTeammateName)
                        Button("Add") {
                            let name = newTeammateName
                            Task {
                                if let teammate = await model.createTeammate(name: name) {
                                    draft.teammateIDs.insert(teammate.id)
                                    newTeammateName = ""
                                }
                            }
                        }
                        .disabled(trimmed(newTeammateName).isEmpty)
                    }
                }

                Section("Labels") {
                    ForEach(model.allLabels) { label in
                        Toggle(
                            label.name,
                            isOn: Binding(
                                get: { draft.labelIDs.contains(label.id) },
                                set: { isOn in
                                    if isOn {
                                        draft.labelIDs.insert(label.id)
                                    } else {
                                        draft.labelIDs.remove(label.id)
                                    }
                                }
                            )
                        )
                    }
                    HStack {
                        TextField("New label name", text: $newLabelName)
                        Button("Add") {
                            let name = newLabelName
                            Task {
                                if let label = await model.createLabel(name: name) {
                                    draft.labelIDs.insert(label.id)
                                    newLabelName = ""
                                }
                            }
                        }
                        .disabled(trimmed(newLabelName).isEmpty)
                    }
                }

                Section("Conditions") {
                    TextField("Weather", text: $draft.weather)
                    TextField("Visibility", text: $draft.visibility)
                    HStack {
                        TextField("Air temperature", text: $draft.airTemperature)
                            #if os(iOS)
                            .keyboardType(.numbersAndPunctuation)
                            #endif
                        Picker("Air temperature unit", selection: $draft.airTemperatureUnit) {
                            Text("°C").tag(TemperatureUnit.celsius)
                            Text("°F").tag(TemperatureUnit.fahrenheit)
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .frame(maxWidth: 120)
                    }
                }

                Section("Entry") {
                    Picker("Entry", selection: $draft.entry) {
                        Text("None").tag(Entry?.none)
                        ForEach(Entry.allCases, id: \.rawValue) { entry in
                            Text(DiveDisplayFormat.entry(entry)).tag(Optional(entry))
                        }
                    }
                }

                Section("Links") {
                    Picker("Equipment configuration", selection: $draft.equipmentConfigurationID) {
                        Text("None").tag(Optional<UUID>.none)
                        ForEach(model.allEquipmentConfigurations) { configuration in
                            Text(configuration.name).tag(Optional(configuration.id))
                        }
                    }
                    Picker("Weight check", selection: $draft.weightCheckID) {
                        Text("None").tag(Optional<UUID>.none)
                        ForEach(model.allWeightChecks) { check in
                            Text(weightCheckLabel(check)).tag(Optional(check.id))
                        }
                    }
                }

                Section("Pressures & SCR override") {
                    HStack {
                        TextField("Start pressure", text: $draft.startPressureText)
                            #if os(iOS)
                            .keyboardType(.decimalPad)
                            #endif
                        Text(model.displayUnitSystem.pressureUnit.symbol)
                            .foregroundStyle(.secondary)
                    }
                    HStack {
                        TextField("End pressure", text: $draft.endPressureText)
                            #if os(iOS)
                            .keyboardType(.decimalPad)
                            #endif
                        Text(model.displayUnitSystem.pressureUnit.symbol)
                            .foregroundStyle(.secondary)
                    }
                    TextField("Duration (mm:ss)", text: $draft.durationText)
                    HStack {
                        TextField("Average depth", text: $draft.averageDepthText)
                            #if os(iOS)
                            .keyboardType(.decimalPad)
                            #endif
                        Text(model.displayUnitSystem.depthUnit.symbol)
                            .foregroundStyle(.secondary)
                    }
                    HStack {
                        TextField("SCR override", text: $draft.scrOverrideText)
                            #if os(iOS)
                            .keyboardType(.decimalPad)
                            #endif
                        Text(model.dive?.unitSystem.scrUnitSymbol ?? model.displayUnitSystem.scrUnitSymbol)
                            .foregroundStyle(.secondary)
                    }
                    Text("Entered values are saved as Overrides with user + time provenance.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                Section("Notes") {
                    TextField("Notes", text: $draft.notes, axis: .vertical)
                        .lineLimit(3...6)
                }

                if let errorMessage = model.errorMessage {
                    Section {
                        Text(errorMessage)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("Edit logbook")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        let draftToSave = draft
                        Task {
                            if await model.saveLogbook(draftToSave) {
                                dismiss()
                            }
                        }
                    }
                    .disabled(model.isWorking)
                }
            }
        }
        .frame(minWidth: 380, minHeight: 520)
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
