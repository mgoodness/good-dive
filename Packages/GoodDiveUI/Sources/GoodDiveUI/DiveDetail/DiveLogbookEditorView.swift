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
    @State private var newTripName = ""
    @State private var newOperatorName = ""
    @State private var newLeaderName = ""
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
        case weightCarriedTotal
        case weightCarriedBucket(WeightDistribution.Bucket)
        case weightCarriedNote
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
            isSaveDisabled: !form.isValid || model.isWorking,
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
            leadershipSection
            peopleAndLabelsSection
            conditionsAndEntrySection
            weightCarriedSection
            // Equipment configuration link: post-v1, UI hidden.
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
            diveStartField
            EditorDialogField("Dive site") {
                Picker("Dive site", selection: $form.draft.diveSiteID) {
                    Text("None").tag(Optional<UUID>.none)
                    ForEach(model.allSites) { site in
                        Text(site.name).tag(Optional(site.id))
                    }
                }
            }
            EditorDialogRow(label: "New site name") {
                HStack(spacing: 8) {
                    TextField("New site name", text: $newSiteName)
                        .textFieldStyle(.roundedBorder)
                        .labelsHidden()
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
            EditorDialogField("Trip", hint: "At most one") {
                Picker("Trip", selection: $form.draft.tripID) {
                    Text("None").tag(Optional<UUID>.none)
                    ForEach(model.allTrips) { trip in
                        Text(trip.name).tag(Optional(trip.id))
                    }
                }
            }
            EditorDialogRow(label: "New trip name") {
                HStack(spacing: 8) {
                    TextField("New trip name", text: $newTripName)
                        .textFieldStyle(.roundedBorder)
                        .labelsHidden()
                        .accessibilityLabel("New trip name")
                        .onChange(of: newTripName) { _, _ in addFailureMessage = nil }
                    Button("Add") {
                        let name = newTripName
                        Task {
                            if let trip = await model.createTrip(name: name) {
                                form.draft.tripID = trip.id
                                newTripName = ""
                                addFailureMessage = nil
                            } else {
                                addFailureMessage = model.errorMessage ?? "Could not create trip."
                            }
                        }
                    }
                    .buttonStyle(.bordered)
                    .disabled(trimmed(newTripName).isEmpty)
                    .accessibilityLabel("Add trip")
                }
            }
            EditorDialogField(
                "Operator",
                hint: inheritedOperatorHint
            ) {
                Picker("Operator", selection: $form.draft.operatorOverrideID) {
                    Text(inheritedOperatorName).tag(Optional<UUID>.none)
                    ForEach(model.allOperators) { operatorRecord in
                        Text(operatorRecord.name).tag(Optional(operatorRecord.id))
                    }
                }
                .accessibilityLabel("Dive operator")
            }
            EditorDialogRow(label: "New operator name") {
                HStack(spacing: 8) {
                    TextField("New operator name", text: $newOperatorName)
                        .textFieldStyle(.roundedBorder)
                        .labelsHidden()
                        .accessibilityLabel("New operator name")
                        .onChange(of: newOperatorName) { _, _ in addFailureMessage = nil }
                    Button("Add") {
                        let name = newOperatorName
                        Task {
                            if let operatorRecord = await model.createOperator(name: name) {
                                form.draft.operatorOverrideID = operatorRecord.id
                                newOperatorName = ""
                                addFailureMessage = nil
                            } else {
                                addFailureMessage = model.errorMessage ?? "Could not create operator."
                            }
                        }
                    }
                    .buttonStyle(.bordered)
                    .disabled(trimmed(newOperatorName).isEmpty)
                    .accessibilityLabel("Add operator")
                }
            }
        }
    }

    /// The Operator the Dive inherits from the Trip its draft selects; the
    /// picker's nil tag chooses it.
    private var inheritedOperatorName: String {
        guard let tripID = form.draft.tripID,
            let trip = model.allTrips.first(where: { $0.id == tripID }),
            let operatorID = trip.operatorID,
            let operatorRecord = model.allOperators.first(where: { $0.id == operatorID })
        else {
            return "None"
        }
        return "Inherited: \(operatorRecord.name)"
    }

    private var inheritedOperatorHint: String {
        form.draft.tripID == nil
            ? "At most one · no Trip linked, so no Operator is inherited"
            : "At most one · inherited from the Trip unless overridden"
    }

    /// Dive start (ADR-0015): a zone-free local date-time. The picker renders the
    /// stored wall clock through a fixed UTC calendar so it never shifts with the
    /// device's zone; the computer's original reading sits beneath it.
    private var diveStartField: some View {
        @Bindable var form = form
        let imported = model.importedStart
        return EditorDialogField("Dive start (local time)") {
            VStack(alignment: .leading, spacing: 6) {
                if let start = form.draft.startDateTime {
                    HStack(spacing: 8) {
                        DatePicker(
                            "Dive start (local time)",
                            selection: Binding(
                                get: { start.storedWallClock },
                                set: { form.draft.startDateTime = LocalDateTime(storedWallClock: $0) }
                            ),
                            displayedComponents: [.date, .hourAndMinute]
                        )
                        .environment(\.timeZone, TimeZone(secondsFromGMT: 0)!)
                        .labelsHidden()
                        if imported == nil {
                            Button("Clear") { form.draft.startDateTime = nil }
                                .buttonStyle(.bordered)
                                .accessibilityLabel("Clear dive start")
                        }
                    }
                } else {
                    HStack(spacing: 8) {
                        Text("Not set")
                            .foregroundStyle(.secondary)
                        Button("Set start") {
                            form.draft.startDateTime = model.defaultDiveStart()
                        }
                        .buttonStyle(.bordered)
                        .accessibilityLabel("Set dive start")
                    }
                }
                if let imported {
                    HStack(spacing: 8) {
                        Text("Computer recorded \(DiveDisplayFormat.dateTime(imported))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Button("Revert") { form.draft.startDateTime = imported }
                            #if os(macOS)
                                .buttonStyle(.link)
                            #else
                                .buttonStyle(.borderless)
                            #endif
                            .disabled(form.draft.startDateTime == imported)
                            .accessibilityLabel("Revert dive start to computer reading")
                    }
                }
            }
        }
    }

    /// One optional leadership relationship plus the diver's Own role
    /// (GLOSSARY: Dive leader, Instructor, Own role; ADR-0019).
    private var leadershipSection: some View {
        @Bindable var form = form
        return Section("Dive leader, Instructor & own role") {
            EditorDialogField(
                "Dive leader / Instructor",
                hint: "One Dive leader or one Instructor"
            ) {
                Picker("Dive leader / Instructor", selection: $form.draft.leadershipRole) {
                    Text("None").tag(DiveLeadershipRole?.none)
                    ForEach(DiveLeadershipRole.allCases, id: \.self) { role in
                        Text(role.displayName).tag(Optional(role))
                    }
                }
            }
            if let role = form.draft.leadershipRole {
                EditorDialogField(
                    role.displayName,
                    validationMessage: form.leadershipPersonValidationMessage
                ) {
                    Picker(role.displayName, selection: $form.draft.leadershipPersonID) {
                        Text("Choose a person").tag(Optional<UUID>.none)
                        ForEach(model.allPeople) { person in
                            Text(person.name).tag(Optional(person.id))
                        }
                    }
                }
                EditorDialogRow(label: "New person name") {
                    HStack(spacing: 8) {
                        TextField("New person name", text: $newLeaderName)
                            .textFieldStyle(.roundedBorder)
                            .labelsHidden()
                            .accessibilityLabel("New person name")
                            .onChange(of: newLeaderName) { _, _ in addFailureMessage = nil }
                        Button("Add") {
                            let name = newLeaderName
                            Task {
                                if let person = await model.createPerson(name: name) {
                                    form.draft.leadershipPersonID = person.id
                                    newLeaderName = ""
                                    addFailureMessage = nil
                                } else {
                                    addFailureMessage = model.errorMessage ?? "Could not create person."
                                }
                            }
                        }
                        .buttonStyle(.bordered)
                        .disabled(trimmed(newLeaderName).isEmpty)
                        .accessibilityLabel("Add \(role.displayName) person")
                    }
                }
            }
            EditorDialogField("Own role", hint: "Optional") {
                Picker("Own role", selection: $form.draft.ownRole) {
                    Text("Ordinary dive").tag(OwnRole?.none)
                    ForEach(OwnRole.allCases, id: \.self) { role in
                        Text(role.displayName).tag(Optional(role))
                    }
                }
            }
        }
    }

    private var peopleAndLabelsSection: some View {
        @Bindable var form = form
        return Section("People & labels") {
            groupHeader("Teammates")
            ForEach(model.allPeople) { person in
                EditorDialogRow(label: person.name) {
                    Toggle(
                        person.name,
                        isOn: Binding(
                            get: { form.draft.teammateIDs.contains(person.id) },
                            set: { isOn in
                                if isOn {
                                    form.draft.teammateIDs.insert(person.id)
                                } else {
                                    form.draft.teammateIDs.remove(person.id)
                                }
                            }
                        )
                    )
                    #if os(macOS)
                        .toggleStyle(.checkbox)
                    #endif
                    .labelsHidden()
                    .accessibilityLabel(person.name)
                }
            }
            EditorDialogRow(label: "New teammate name") {
                HStack(spacing: 8) {
                    TextField("New teammate name", text: $newTeammateName)
                        .textFieldStyle(.roundedBorder)
                        .labelsHidden()
                        .accessibilityLabel("New teammate name")
                        .onChange(of: newTeammateName) { _, _ in addFailureMessage = nil }
                    Button("Add") {
                        let name = newTeammateName
                        Task {
                            if let person = await model.createPerson(name: name) {
                                form.draft.teammateIDs.insert(person.id)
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
            }

            groupHeader("Labels")
                .padding(.top, 4)
            ForEach(model.allLabels) { label in
                EditorDialogRow(label: label.name) {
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
                    .labelsHidden()
                    .accessibilityLabel(label.name)
                }
            }
            EditorDialogRow(label: "New label name") {
                HStack(spacing: 8) {
                    TextField("New label name", text: $newLabelName)
                        .textFieldStyle(.roundedBorder)
                        .labelsHidden()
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
    }

    private func groupHeader(_ title: String) -> some View {
        Text(title)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var conditionsAndEntrySection: some View {
        @Bindable var form = form
        return Section("Conditions & entry") {
            EditorDialogField(
                "Water type",
                hint: waterTypeHint
            ) {
                Picker("Water type", selection: $form.draft.waterTypeOverride) {
                    Text(importedWaterTypeChoiceLabel).tag(WaterType?.none)
                    ForEach(WaterType.allCases, id: \.self) { type in
                        Text(DiveDisplayFormat.waterType(type)).tag(Optional(type))
                    }
                }
            }
            EditorDialogField("Weather", hint: "Optional") {
                TextField("Weather", text: $form.draft.weather, prompt: Text("Sunny, overcast…"))
                    .textFieldStyle(.roundedBorder)
                    .multilineTextAlignment(.leading)
                    .focused($focusedField, equals: .weather)
            }
            EditorDialogField(
                "Visibility",
                hint: "Optional",
                validationMessage: form.visibilityValidationMessage
            ) {
                HStack(spacing: 8) {
                    TextField(
                        "Visibility",
                        text: $form.draft.visibility,
                        prompt: Text(form.visibilityPlaceholder)
                    )
                    .textFieldStyle(.roundedBorder)
                    .multilineTextAlignment(.leading)
                    #if os(iOS)
                        .keyboardType(.decimalPad)
                    #endif
                    .focused($focusedField, equals: .visibility)
                    Text(form.visibilityUnitSymbol)
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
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
                        prompt: Text(form.airTemperaturePlaceholder)
                    )
                    .textFieldStyle(.roundedBorder)
                    .multilineTextAlignment(.leading)
                    #if os(iOS)
                        .keyboardType(.numbersAndPunctuation)
                    #endif
                    .focused($focusedField, equals: .airTemperature)
                    Text(form.temperatureUnitSymbol)
                        .foregroundStyle(.secondary)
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

    private var weightCarriedSection: some View {
        @Bindable var form = form
        let symbol = model.displayUnitSystem.massUnit.symbol
        return Section {
            EditorDialogField(
                "Total weight carried",
                hint: "Optional",
                validationMessage: form.weightCarriedTotalValidationMessage
            ) {
                weightField(
                    "Total weight carried", text: $form.draft.weightCarried.total, focus: .weightCarriedTotal,
                    symbol: symbol)
            }
            EditorDialogField(
                "Distribution",
                hint: "Optional · buckets must add up to the total",
                validationMessage: form.weightCarriedDistributionValidationMessage
            ) {
                VStack(spacing: 6) {
                    ForEach(WeightDistribution.Bucket.allCases, id: \.self) { bucket in
                        weightField(
                            bucket.editorLabel,
                            text: bucketTextBinding(bucket),
                            focus: .weightCarriedBucket(bucket),
                            symbol: symbol
                        )
                    }
                }
            }
            EditorDialogField("Weight note", hint: "Optional") {
                TextField("Weight note", text: $form.draft.weightCarried.note, prompt: Text("Steel plate, 2 mm suit…"))
                    .textFieldStyle(.roundedBorder)
                    .multilineTextAlignment(.leading)
                    .focused($focusedField, equals: .weightCarriedNote)
            }
        } header: {
            Text("Weight carried")
        } footer: {
            Text("Weight carried is not a Weight check: it has no outcome or gas state.")
                .foregroundStyle(.secondary)
        }
    }

    private func bucketTextBinding(_ bucket: WeightDistribution.Bucket) -> Binding<String> {
        Binding(
            get: { form.draft.weightCarried.bucketTexts[bucket] ?? "" },
            set: { form.draft.weightCarried.bucketTexts[bucket] = $0 }
        )
    }

    private func weightField(
        _ title: String,
        text: Binding<String>,
        focus: Field,
        symbol: String
    ) -> some View {
        HStack(spacing: 6) {
            TextField(title, text: text, prompt: Text(title))
                .textFieldStyle(.roundedBorder)
                .multilineTextAlignment(.leading)
                #if os(iOS)
                    .keyboardType(.decimalPad)
                #endif
                .focused($focusedField, equals: focus)
            Text(symbol)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
        }
    }

    /// Imported Water type shown read-only; choosing another value is an Override.
    private var importedWaterTypeChoiceLabel: String {
        if let imported = model.importedWaterType {
            return "Imported: \(DiveDisplayFormat.waterType(imported))"
        }
        return "Not recorded"
    }

    private var waterTypeHint: String {
        if let imported = model.importedWaterType {
            let importedName = DiveDisplayFormat.waterType(imported)
            if form.draft.waterTypeOverride != nil {
                return "Override affects weighting only; depths stay \(importedName)-computed"
            }
            return "From the dive computer (\(importedName)) · choose another to Override"
        }
        if form.draft.waterTypeOverride != nil {
            return "Override affects weighting only; depths unchanged"
        }
        return "Computer did not report a Water type"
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
                        prompt: Text(form.startPressurePlaceholder)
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
                        prompt: Text(form.endPressurePlaceholder)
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
                        prompt: Text(form.averageDepthPlaceholder)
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
        await saveState.saveAndDismiss(
            input: form.makeDraft,
            fallbackMessage: "Could not save logbook.",
            operation: { await model.saveLogbook($0) },
            errorMessage: { model.errorMessage },
            dismiss: { dismiss() }
        )
    }

    // MARK: Helpers

    private var scrUnitSymbol: String {
        model.dive?.unitSystem.scrUnitSymbol ?? model.displayUnitSystem.scrUnitSymbol
    }

    private func trimmed(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
