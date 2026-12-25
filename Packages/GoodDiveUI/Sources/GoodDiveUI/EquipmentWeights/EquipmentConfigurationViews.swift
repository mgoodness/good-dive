import SwiftUI
import GoodDiveDomain

struct EquipmentConfigurationSection: View {
    let model: EquipmentWeightsViewModel
    let presentation: EquipmentWeightsPresentation

    @State private var editorTarget: ConfigurationEditorTarget?
    @State private var pendingDeletion: EquipmentConfiguration?

    var body: some View {
        EquipmentCard(title: "Equipment configurations") {
            if presentation.configurations.isEmpty {
                Text("No equipment configurations yet. Create one to attach weight checks and recommendations.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(presentation.configurations) { configuration in
                    HStack(alignment: .top, spacing: 8) {
                        Button {
                            model.selectConfiguration(configuration.id)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(configuration.name)
                                    .font(.callout.weight(.semibold))
                                Text(EquipmentWeightsDisplay.configurationSummary(configuration))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        if presentation.selectedConfigurationID == configuration.id {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(Color.accentColor)
                                .accessibilityLabel("Selected")
                        }
                        Button("Edit") {
                            editorTarget = ConfigurationEditorTarget(configuration: configuration)
                        }
                        .buttonStyle(.bordered)
                        Button(role: .destructive) {
                            pendingDeletion = configuration
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Delete \(configuration.name)")
                    }
                    Divider()
                }
            }

            Button {
                editorTarget = ConfigurationEditorTarget(configuration: nil)
            } label: {
                Label("New configuration", systemImage: "plus")
            }
            .buttonStyle(.bordered)
        }
        .sheet(item: $editorTarget) { target in
            EquipmentConfigurationEditorSheet(
                model: model,
                editing: target.configuration
            )
        }
        .confirmationDialog(
            "Delete configuration?",
            isPresented: Binding(
                get: { pendingDeletion != nil },
                set: { if !$0 { pendingDeletion = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                guard let configuration = pendingDeletion else { return }
                pendingDeletion = nil
                Task { await model.deleteConfiguration(id: configuration.id) }
            }
            Button("Cancel", role: .cancel) {
                pendingDeletion = nil
            }
        } message: {
            if let configuration = pendingDeletion {
                Text("Delete “\(configuration.name)”? Weight checks are kept.")
            }
        }
    }
}

private struct ConfigurationEditorTarget: Identifiable {
    let id = UUID()
    let configuration: EquipmentConfiguration?
}

struct EquipmentConfigurationEditorSheet: View {
    /// Sensible macOS dialog width for the multi-section configuration editor.
    static let dialogMinimumWidth: CGFloat = 500
    /// Content-sized height cap so long expanded forms scroll on smaller windows.
    static let dialogMaximumHeight: CGFloat = 620

    let model: EquipmentWeightsViewModel
    let editing: EquipmentConfiguration?

    @State private var form: EquipmentConfigurationFormModel
    @State private var newAccessoryName: String = ""
    @State private var newAccessoryCategory: AccessoryCategory = .other
    @State private var saveState = EditorDialogSaveState()
    @State private var didInteractWithName = false
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focusedField: Field?

    private enum Field: Hashable {
        case name
        case cylinderName
        case waterCapacity
        case ratedPressure
        case wetsuitThickness
        case undergarmentName
        case undergarmentThickness
        case rigName
        case wingName
        case harnessName
        case accessoryName
    }

    init(model: EquipmentWeightsViewModel, editing: EquipmentConfiguration?) {
        self.model = model
        self.editing = editing
        _form = State(initialValue: model.makeConfigurationForm(editing: editing))
    }

    var body: some View {
        @Bindable var form = form
        EditorDialogSheet(
            title: editing == nil ? "New configuration" : "Edit configuration",
            saveTitle: "Save",
            isSaveDisabled: !form.isValid,
            isSaving: saveState.isSaving,
            errorMessage: saveState.errorMessage,
            minimumWidth: Self.dialogMinimumWidth,
            maximumHeight: Self.dialogMaximumHeight,
            onCancel: { dismiss() },
            onSave: { Task { await save() } }
        ) {
            Section("Configuration") {
                EditorDialogField(
                    "Name",
                    hint: "Required",
                    validationMessage: didInteractWithName ? form.nameValidationMessage : nil
                ) {
                    TextField("Name", text: $form.name, prompt: Text("Required"))
                        .textFieldStyle(.roundedBorder)
                        .multilineTextAlignment(.leading)
                        .focused($focusedField, equals: .name)
                }
            }

            Section("Cylinder set") {
                Toggle("Include cylinder set", isOn: $form.includesCylinderSet)
                    .accessibilityLabel("Include cylinder set")
                if form.includesCylinderSet {
                    EditorDialogField("Preset") {
                        Picker(
                            "Preset",
                            selection: Binding(
                                get: { form.cylinderPreset },
                                set: { form.applyCylinderPreset($0) }
                            )
                        ) {
                            ForEach(
                                CylinderPresetCatalog.presetOrder + [.custom],
                                id: \.self
                            ) { preset in
                                Text(CylinderPresetCatalog.presetTitle(preset))
                                    .tag(preset)
                            }
                        }
                        .pickerStyle(.menu)
                    }
                    EditorDialogField(
                        "Cylinder name",
                        validationMessage: form.cylinderNameValidationMessage
                    ) {
                        TextField(
                            "Cylinder name",
                            text: $form.cylinderName,
                            prompt: Text("Required")
                        )
                        .textFieldStyle(.roundedBorder)
                        .multilineTextAlignment(.leading)
                        .focused($focusedField, equals: .cylinderName)
                    }
                    EditorDialogField("Count") {
                        Picker("Count", selection: $form.cylinderCount) {
                            Text("Single").tag(CylinderCount.single)
                            Text("Doubles").tag(CylinderCount.doubles)
                        }
                        .pickerStyle(.menu)
                    }
                    EditorDialogField(
                        "Water capacity",
                        validationMessage: form.waterCapacityValidationMessage
                    ) {
                        HStack(spacing: 6) {
                            TextField(
                                "Water capacity",
                                text: $form.waterCapacityText,
                                prompt: Text("12")
                            )
                            .textFieldStyle(.roundedBorder)
                            .multilineTextAlignment(.leading)
                            .focused($focusedField, equals: .waterCapacity)
                            Text(form.waterCapacityUnitSymbol)
                                .foregroundStyle(.secondary)
                                .accessibilityHidden(true)
                        }
                    }
                    EditorDialogField(
                        "Rated pressure",
                        validationMessage: form.ratedPressureValidationMessage
                    ) {
                        HStack(spacing: 6) {
                            TextField(
                                "Rated pressure",
                                text: $form.ratedPressureText,
                                prompt: Text("200")
                            )
                            .textFieldStyle(.roundedBorder)
                            .multilineTextAlignment(.leading)
                            .focused($focusedField, equals: .ratedPressure)
                            Text(form.pressureUnitSymbol)
                                .foregroundStyle(.secondary)
                                .accessibilityHidden(true)
                        }
                    }
                    EditorDialogField("Valve connection") {
                        Picker("Valve connection", selection: $form.valveConnection) {
                            Text("DIN").tag(ValveConnection.din)
                            Text("Yoke").tag(ValveConnection.yoke)
                        }
                        .pickerStyle(.menu)
                    }
                    Toggle("Isolation manifold", isOn: $form.hasIsolationManifold)
                        .accessibilityLabel("Isolation manifold")
                }
            }

            Section("Exposure suit") {
                Toggle("Include exposure suit", isOn: $form.includesExposureSuit)
                    .accessibilityLabel("Include exposure suit")
                if form.includesExposureSuit {
                    EditorDialogField("Kind") {
                        Picker("Kind", selection: $form.suitKind) {
                            Text("Wetsuit").tag(ExposureSuitKind.wetsuit)
                            Text("Drysuit").tag(ExposureSuitKind.drysuit)
                        }
                        .pickerStyle(.menu)
                    }
                    if form.suitKind == .wetsuit {
                        EditorDialogField(
                            "Thickness",
                            validationMessage: form.wetsuitThicknessValidationMessage
                        ) {
                            HStack(spacing: 6) {
                                TextField(
                                    "Thickness",
                                    text: $form.wetsuitThicknessText,
                                    prompt: Text("7")
                                )
                                .textFieldStyle(.roundedBorder)
                                .multilineTextAlignment(.leading)
                                .focused($focusedField, equals: .wetsuitThickness)
                                Text("mm")
                                    .foregroundStyle(.secondary)
                                    .accessibilityHidden(true)
                            }
                        }
                    } else {
                        EditorDialogField("Undergarment name", hint: "Optional") {
                            TextField("Undergarment name", text: $form.undergarmentName)
                                .textFieldStyle(.roundedBorder)
                                .multilineTextAlignment(.leading)
                                .focused($focusedField, equals: .undergarmentName)
                        }
                        EditorDialogField(
                            "Undergarment thickness",
                            hint: "Optional",
                            validationMessage: form.undergarmentThicknessValidationMessage
                        ) {
                            HStack(spacing: 6) {
                                TextField(
                                    "Undergarment thickness",
                                    text: $form.undergarmentThicknessText
                                )
                                .textFieldStyle(.roundedBorder)
                                .multilineTextAlignment(.leading)
                                .focused($focusedField, equals: .undergarmentThickness)
                                Text("mm")
                                    .foregroundStyle(.secondary)
                                    .accessibilityHidden(true)
                            }
                        }
                    }
                }
            }

            Section("Rig") {
                Toggle("Include rig", isOn: $form.includesRig)
                    .accessibilityLabel("Include rig")
                if form.includesRig {
                    EditorDialogField("Rig name", hint: "Optional") {
                        TextField("Rig name", text: $form.rigName)
                            .textFieldStyle(.roundedBorder)
                            .multilineTextAlignment(.leading)
                            .focused($focusedField, equals: .rigName)
                    }
                    EditorDialogField("Backplate") {
                        Picker("Backplate", selection: $form.backplateMaterial) {
                            Text("None").tag(BackplateMaterial?.none)
                            ForEach(BackplateMaterial.allCases, id: \.self) { material in
                                Text(backplateTitle(material)).tag(Optional(material))
                            }
                        }
                        .pickerStyle(.menu)
                    }
                    EditorDialogField("Wing", hint: "Optional") {
                        TextField("Wing", text: $form.wingName)
                            .textFieldStyle(.roundedBorder)
                            .multilineTextAlignment(.leading)
                            .focused($focusedField, equals: .wingName)
                    }
                    EditorDialogField("Harness", hint: "Optional") {
                        TextField("Harness", text: $form.harnessName)
                            .textFieldStyle(.roundedBorder)
                            .multilineTextAlignment(.leading)
                            .focused($focusedField, equals: .harnessName)
                    }
                }
            }

            Section("Accessories") {
                ForEach(form.accessories) { accessory in
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(accessory.name)
                            Text(accessoryCategoryTitle(accessory.category))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 8)
                        Button(role: .destructive) {
                            form.removeAccessory(id: accessory.id)
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.bordered)
                        .accessibilityLabel("Remove \(accessory.name)")
                    }
                }
                EditorDialogField("Category") {
                    Picker("Category", selection: $newAccessoryCategory) {
                        ForEach(AccessoryCategory.allCases, id: \.self) { category in
                            Text(accessoryCategoryTitle(category)).tag(category)
                        }
                    }
                    .pickerStyle(.menu)
                }
                EditorDialogField("Accessory name") {
                    HStack(spacing: 8) {
                        TextField(
                            "Accessory name",
                            text: $newAccessoryName,
                            prompt: Text("Name")
                        )
                        .textFieldStyle(.roundedBorder)
                        .multilineTextAlignment(.leading)
                        .focused($focusedField, equals: .accessoryName)
                        Button {
                            form.addAccessory(
                                name: newAccessoryName,
                                category: newAccessoryCategory
                            )
                            newAccessoryName = ""
                        } label: {
                            Label("Add", systemImage: "plus")
                        }
                        .buttonStyle(.bordered)
                        .disabled(
                            newAccessoryName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        )
                        .accessibilityLabel("Add accessory")
                    }
                }
            }
        }
        .defaultFocus($focusedField, .name)
        .onChange(of: form.name) { _, _ in
            didInteractWithName = true
        }
        .onChange(of: form.revision) { _, _ in
            saveState.clearError()
        }
    }

    private func save() async {
        await saveState.saveAndDismiss(
            input: { form },
            fallbackMessage: "Could not save configuration.",
            operation: { form in
                do {
                    _ = try await model.saveConfiguration(form)
                    return true
                } catch {
                    return false
                }
            },
            errorMessage: { model.errorMessage },
            dismiss: { dismiss() }
        )
    }

    private func backplateTitle(_ material: BackplateMaterial) -> String {
        switch material {
        case .stainlessSteel: return "Stainless steel"
        case .aluminium: return "Aluminium"
        }
    }

    private func accessoryCategoryTitle(_ category: AccessoryCategory) -> String {
        switch category {
        case .canisterLight: return "Canister light"
        case .camera: return "Camera"
        case .other: return "Other"
        }
    }
}
