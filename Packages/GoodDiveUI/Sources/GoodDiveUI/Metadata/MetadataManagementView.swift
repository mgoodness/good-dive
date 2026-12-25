import SwiftUI
import GoodDiveDomain

/// Settings card for reusable metadata management (SPEC §2.4): edit sites
/// (including location/coordinates), teammates (including notes) and labels,
/// or delete them with propagation to dives.
struct MetadataManagementSection: View {
    @State private var model: MetadataManagementViewModel
    @State private var editorTarget: MetadataEditorTarget?

    init(store: any GoodDiveStore) {
        _model = State(initialValue: MetadataManagementViewModel(store: store))
    }

    var body: some View {
        SettingsCard(title: "Sites, teammates & labels") {
            LoadStateView(state: model.state) { content in
                VStack(alignment: .leading, spacing: 10) {
                    if let reloadError = model.reloadErrorMessage {
                        LoadErrorView(message: reloadError)
                    }
                    if let errorMessage = model.errorMessage {
                        Text(errorMessage)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                    siteList(content.sites)
                    Divider()
                    teammateList(content.teammates)
                    Divider()
                    labelList(content.labels)
                }
            }
        }
        .task { await model.load() }
        .sheet(item: $editorTarget) { target in
            switch target.entity {
            case .site(let site):
                SiteEditorSheet(site: site) { values in
                    await saveSite(site: site, values: values)
                }
            case .teammate(let teammate):
                TeammateEditorSheet(teammate: teammate) { values in
                    await saveTeammate(teammate: teammate, values: values)
                }
            case .label(let label):
                LabelEditorSheet(label: label) { values in
                    await saveLabel(label: label, values: values)
                }
            }
        }
    }

    // MARK: Saving

    private func saveSite(
        site: DiveSite?,
        values: SiteEditorValues
    ) async -> EditorDialogSaveOutcome {
        let succeeded: Bool
        if let site {
            var updated = site
            updated.name = values.name
            updated.location = values.location
            updated.coordinates = values.coordinates
            succeeded = await model.updateSite(updated)
        } else {
            succeeded = await model.createSite(
                name: values.name,
                location: values.location,
                coordinates: values.coordinates
            )
        }
        return succeeded
            ? .saved
            : .failed(message: model.errorMessage ?? "Could not save dive site.")
    }

    private func saveTeammate(
        teammate: Teammate?,
        values: TeammateEditorValues
    ) async -> EditorDialogSaveOutcome {
        let succeeded: Bool
        if let teammate {
            var updated = teammate
            updated.name = values.name
            updated.notes = values.notes
            succeeded = await model.updateTeammate(updated)
        } else {
            succeeded = await model.createTeammate(
                name: values.name,
                notes: values.notes
            )
        }
        return succeeded
            ? .saved
            : .failed(message: model.errorMessage ?? "Could not save teammate.")
    }

    private func saveLabel(
        label: GoodDiveDomain.Label?,
        values: LabelEditorValues
    ) async -> EditorDialogSaveOutcome {
        let succeeded: Bool
        if let label {
            succeeded = await model.renameLabel(id: label.id, to: values.name)
        } else {
            succeeded = await model.createLabel(name: values.name)
        }
        return succeeded
            ? .saved
            : .failed(message: model.errorMessage ?? "Could not save label.")
    }

    // MARK: Lists

    private func siteList(_ sites: [DiveSite]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Dive sites")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    editorTarget = MetadataEditorTarget(entity: .site(nil))
                } label: {
                    Label("Add site", systemImage: "plus")
                }
                .buttonStyle(.bordered)
                .accessibilityLabel("Add dive site")
            }
            ForEach(sites) { site in
                HStack {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(site.name)
                        if let location = site.location, !location.isEmpty {
                            Text(location)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        if site.coordinates != nil {
                            Text("Coordinates set")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Button("Edit") {
                        editorTarget = MetadataEditorTarget(entity: .site(site))
                    }
                    .buttonStyle(.bordered)
                    .accessibilityLabel("Edit \(site.name)")
                    Button(role: .destructive) {
                        Task { await model.deleteSite(id: site.id) }
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Delete \(site.name)")
                }
            }
        }
    }

    private func teammateList(_ teammates: [Teammate]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Teammates")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    editorTarget = MetadataEditorTarget(entity: .teammate(nil))
                } label: {
                    Label("Add teammate", systemImage: "plus")
                }
                .buttonStyle(.bordered)
                .accessibilityLabel("Add teammate")
            }
            ForEach(teammates) { teammate in
                HStack {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(teammate.name)
                        if let notes = teammate.notes, !notes.isEmpty {
                            Text(notes)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Button("Edit") {
                        editorTarget = MetadataEditorTarget(entity: .teammate(teammate))
                    }
                    .buttonStyle(.bordered)
                    .accessibilityLabel("Edit \(teammate.name)")
                    Button(role: .destructive) {
                        Task { await model.deleteTeammate(id: teammate.id) }
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Delete \(teammate.name)")
                }
            }
        }
    }

    private func labelList(_ labels: [GoodDiveDomain.Label]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Labels")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    editorTarget = MetadataEditorTarget(entity: .label(nil))
                } label: {
                    Label("Add label", systemImage: "plus")
                }
                .buttonStyle(.bordered)
                .accessibilityLabel("Add label")
            }
            ForEach(labels) { label in
                HStack {
                    Text(label.name)
                    Spacer()
                    Button("Edit") {
                        editorTarget = MetadataEditorTarget(entity: .label(label))
                    }
                    .buttonStyle(.bordered)
                    .accessibilityLabel("Edit \(label.name)")
                    Button(role: .destructive) {
                        Task { await model.deleteLabel(id: label.id) }
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Delete \(label.name)")
                }
            }
        }
    }
}

private struct MetadataEditorTarget: Identifiable {
    let id = UUID()
    let entity: Entity

    enum Entity {
        case site(DiveSite?)
        case teammate(Teammate?)
        case label(GoodDiveDomain.Label?)
    }
}

/// Add/edit sheet for a **Dive site** (GLOSSARY: Dive site; SPEC §2.4).
struct SiteEditorSheet: View {
    let site: DiveSite?
    let onSave: @MainActor @Sendable (SiteEditorValues) async -> EditorDialogSaveOutcome

    @Environment(\.dismiss) private var dismiss
    @State private var form: SiteEditorFormModel
    @State private var saveState = EditorDialogSaveState()
    @State private var didInteractWithName = false
    @FocusState private var focusedField: Field?

    private enum Field: Hashable {
        case name
        case location
        case latitude
        case longitude
    }

    init(
        site: DiveSite?,
        onSave: @escaping @MainActor @Sendable (SiteEditorValues) async -> EditorDialogSaveOutcome
    ) {
        self.site = site
        self.onSave = onSave
        _form = State(initialValue: SiteEditorFormModel(site: site))
    }

    var body: some View {
        @Bindable var form = form
        EditorDialogSheet(
            title: site == nil ? "New dive site" : "Edit dive site",
            isSaveDisabled: !form.isValid,
            isSaving: saveState.isSaving,
            errorMessage: saveState.errorMessage,
            onCancel: { dismiss() },
            onSave: {
                Task { await save() }
            }
        ) {
            Section("Identity") {
                EditorDialogField(
                    "Name",
                    validationMessage: didInteractWithName ? form.nameValidationMessage : nil
                ) {
                    TextField("Name", text: $form.name, prompt: Text("Required"))
                        .textFieldStyle(.roundedBorder)
                        .multilineTextAlignment(.leading)
                        .focused($focusedField, equals: .name)
                        .onChange(of: form.name) { _, _ in
                            didInteractWithName = true
                            saveState.clearError()
                        }
                }
                EditorDialogField("Location", hint: "Optional") {
                    TextField("Location", text: $form.location, prompt: Text("Harbour, cove, or city"))
                        .textFieldStyle(.roundedBorder)
                        .multilineTextAlignment(.leading)
                        .focused($focusedField, equals: .location)
                        .onChange(of: form.location) { _, _ in saveState.clearError() }
                }
            }
            Section("Coordinates") {
                HStack(alignment: .top, spacing: 12) {
                    EditorDialogField(
                        "Latitude",
                        layout: .stacked,
                        hint: "Decimal degrees, -90 to 90",
                        validationMessage: form.latitudeValidationMessage
                    ) {
                        TextField("Latitude", text: $form.latitudeText, prompt: Text("36.6094"))
                            .textFieldStyle(.roundedBorder)
                            .multilineTextAlignment(.leading)
                            .focused($focusedField, equals: .latitude)
                            .onChange(of: form.latitudeText) { _, _ in saveState.clearError() }
                    }
                    EditorDialogField(
                        "Longitude",
                        layout: .stacked,
                        hint: "Decimal degrees, -180 to 180",
                        validationMessage: form.longitudeValidationMessage
                    ) {
                        TextField("Longitude", text: $form.longitudeText, prompt: Text("-121.883"))
                            .textFieldStyle(.roundedBorder)
                            .multilineTextAlignment(.leading)
                            .focused($focusedField, equals: .longitude)
                            .onChange(of: form.longitudeText) { _, _ in saveState.clearError() }
                    }
                }
                if let message = form.coordinatesValidationMessage {
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
        }
        .defaultFocus($focusedField, .name)
    }

    private func save() async {
        await saveState.saveAndDismiss(
            input: form.makeValues,
            operation: onSave,
            dismiss: { dismiss() }
        )
    }
}

/// Add/edit sheet for a **Teammate** (GLOSSARY: Teammate; SPEC §2.4).
struct TeammateEditorSheet: View {
    let teammate: Teammate?
    let onSave: @MainActor @Sendable (TeammateEditorValues) async -> EditorDialogSaveOutcome

    @Environment(\.dismiss) private var dismiss
    @State private var form: TeammateEditorFormModel
    @State private var saveState = EditorDialogSaveState()
    @State private var didInteractWithName = false
    @FocusState private var focusedField: Field?

    private enum Field: Hashable {
        case name
        case notes
    }

    init(
        teammate: Teammate?,
        onSave: @escaping @MainActor @Sendable (TeammateEditorValues) async -> EditorDialogSaveOutcome
    ) {
        self.teammate = teammate
        self.onSave = onSave
        _form = State(initialValue: TeammateEditorFormModel(teammate: teammate))
    }

    var body: some View {
        @Bindable var form = form
        EditorDialogSheet(
            title: teammate == nil ? "New teammate" : "Edit teammate",
            isSaveDisabled: !form.isValid,
            isSaving: saveState.isSaving,
            errorMessage: saveState.errorMessage,
            onCancel: { dismiss() },
            onSave: {
                Task { await save() }
            }
        ) {
            Section("Teammate") {
                EditorDialogField(
                    "Name",
                    validationMessage: didInteractWithName ? form.nameValidationMessage : nil
                ) {
                    TextField("Name", text: $form.name, prompt: Text("Required"))
                        .textFieldStyle(.roundedBorder)
                        .multilineTextAlignment(.leading)
                        .focused($focusedField, equals: .name)
                        .onChange(of: form.name) { _, _ in
                            didInteractWithName = true
                            saveState.clearError()
                        }
                }
                EditorDialogField("Notes", hint: "Optional") {
                    TextField(
                        "Notes",
                        text: $form.notes,
                        prompt: Text("Certification, gear, or other notes"),
                        axis: .vertical
                    )
                    .textFieldStyle(.roundedBorder)
                    .multilineTextAlignment(.leading)
                    .lineLimit(2...5)
                    .focused($focusedField, equals: .notes)
                    .onChange(of: form.notes) { _, _ in saveState.clearError() }
                }
            }
        }
        .defaultFocus($focusedField, .name)
    }

    private func save() async {
        await saveState.saveAndDismiss(
            input: form.makeValues,
            operation: onSave,
            dismiss: { dismiss() }
        )
    }
}

/// Add/rename sheet for a **Label** (GLOSSARY: Label; SPEC §2.4).
struct LabelEditorSheet: View {
    let label: GoodDiveDomain.Label?
    let onSave: @MainActor @Sendable (LabelEditorValues) async -> EditorDialogSaveOutcome

    @Environment(\.dismiss) private var dismiss
    @State private var form: LabelEditorFormModel
    @State private var saveState = EditorDialogSaveState()
    @State private var didInteractWithName = false
    @FocusState private var focusedField: Field?

    private enum Field: Hashable {
        case name
    }

    init(
        label: GoodDiveDomain.Label?,
        onSave: @escaping @MainActor @Sendable (LabelEditorValues) async -> EditorDialogSaveOutcome
    ) {
        self.label = label
        self.onSave = onSave
        _form = State(initialValue: LabelEditorFormModel(label: label))
    }

    var body: some View {
        @Bindable var form = form
        EditorDialogSheet(
            title: label == nil ? "New label" : "Rename label",
            isSaveDisabled: !form.isValid,
            isSaving: saveState.isSaving,
            errorMessage: saveState.errorMessage,
            onCancel: { dismiss() },
            onSave: {
                Task { await save() }
            }
        ) {
            Section("Label") {
                EditorDialogField(
                    "Name",
                    validationMessage: didInteractWithName ? form.nameValidationMessage : nil
                ) {
                    TextField("Name", text: $form.name, prompt: Text("Required"))
                        .textFieldStyle(.roundedBorder)
                        .multilineTextAlignment(.leading)
                        .focused($focusedField, equals: .name)
                        .onChange(of: form.name) { _, _ in
                            didInteractWithName = true
                            saveState.clearError()
                        }
                }
            }
        }
        .defaultFocus($focusedField, .name)
    }

    private func save() async {
        await saveState.saveAndDismiss(
            input: form.makeValues,
            operation: onSave,
            dismiss: { dismiss() }
        )
    }
}
