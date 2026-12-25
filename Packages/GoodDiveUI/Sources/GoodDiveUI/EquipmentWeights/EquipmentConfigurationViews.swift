import SwiftUI
import GoodDiveDomain

struct EquipmentConfigurationSection: View {
    let model: EquipmentWeightsViewModel

    @State private var editorTarget: ConfigurationEditorTarget?
    @State private var pendingDeletion: EquipmentConfiguration?

    var body: some View {
        EquipmentCard(title: "Equipment configurations") {
            if model.configurations.isEmpty {
                Text("No equipment configurations yet. Create one to attach weight checks and recommendations.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(model.configurations) { configuration in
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

                        if model.selectedConfigurationID == configuration.id {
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

private struct EquipmentConfigurationEditorSheet: View {
    let model: EquipmentWeightsViewModel
    let editing: EquipmentConfiguration?

    @State private var form: EquipmentConfigurationFormModel
    @State private var newAccessoryName: String = ""
    @State private var newAccessoryCategory: AccessoryCategory = .other
    @State private var isSaving = false
    @Environment(\.dismiss) private var dismiss

    init(model: EquipmentWeightsViewModel, editing: EquipmentConfiguration?) {
        self.model = model
        self.editing = editing
        _form = State(initialValue: model.makeConfigurationForm(editing: editing))
    }

    var body: some View {
        @Bindable var form = form
        NavigationStack {
            Form {
                Section("Configuration") {
                    TextField("Name", text: $form.name)
                }

                Section("Cylinder set") {
                    Toggle("Include cylinder set", isOn: $form.includesCylinderSet)
                    if form.includesCylinderSet {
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
                                Text(EquipmentWeightsDisplay.cylinderPresetTitle(preset))
                                    .tag(preset)
                            }
                        }
                        TextField("Cylinder name", text: $form.cylinderName)
                        Picker("Count", selection: $form.cylinderCount) {
                            Text("Single").tag(CylinderCount.single)
                            Text("Doubles").tag(CylinderCount.doubles)
                        }
                        HStack {
                            TextField("Water capacity", text: $form.waterCapacityText)
                            Text(form.volumeUnitSymbol)
                                .foregroundStyle(.secondary)
                        }
                        HStack {
                            TextField("Rated pressure", text: $form.ratedPressureText)
                            Text(form.pressureUnitSymbol)
                                .foregroundStyle(.secondary)
                        }
                        Picker("Valve connection", selection: $form.valveConnection) {
                            Text("DIN").tag(ValveConnection.din)
                            Text("Yoke").tag(ValveConnection.yoke)
                        }
                        Toggle("Isolation manifold", isOn: $form.hasIsolationManifold)
                    }
                }

                Section("Exposure suit") {
                    Toggle("Include exposure suit", isOn: $form.includesExposureSuit)
                    if form.includesExposureSuit {
                        Picker("Kind", selection: $form.suitKind) {
                            Text("Wetsuit").tag(ExposureSuitKind.wetsuit)
                            Text("Drysuit").tag(ExposureSuitKind.drysuit)
                        }
                        if form.suitKind == .wetsuit {
                            HStack {
                                TextField("Thickness", text: $form.wetsuitThicknessText)
                                Text("mm")
                                    .foregroundStyle(.secondary)
                            }
                        } else {
                            TextField("Undergarment name", text: $form.undergarmentName)
                            HStack {
                                TextField("Undergarment thickness", text: $form.undergarmentThicknessText)
                                Text("mm")
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                Section("Rig") {
                    Toggle("Include rig", isOn: $form.includesRig)
                    if form.includesRig {
                        TextField("Rig name", text: $form.rigName)
                        Picker("Backplate", selection: $form.backplateMaterial) {
                            Text("None").tag(BackplateMaterial?.none)
                            ForEach(BackplateMaterial.allCases, id: \.self) { material in
                                Text(backplateTitle(material)).tag(Optional(material))
                            }
                        }
                        TextField("Wing", text: $form.wingName)
                        TextField("Harness", text: $form.harnessName)
                    }
                }

                Section("Accessories") {
                    ForEach(form.accessories) { accessory in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(accessory.name)
                                Text(accessoryCategoryTitle(accessory.category))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button(role: .destructive) {
                                form.removeAccessory(id: accessory.id)
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Remove \(accessory.name)")
                        }
                    }
                    Picker("Category", selection: $newAccessoryCategory) {
                        ForEach(AccessoryCategory.allCases, id: \.self) { category in
                            Text(accessoryCategoryTitle(category)).tag(category)
                        }
                    }
                    HStack {
                        TextField("Accessory name", text: $newAccessoryName)
                        Button("Add") {
                            form.addAccessory(
                                name: newAccessoryName,
                                category: newAccessoryCategory
                            )
                            newAccessoryName = ""
                        }
                        .disabled(
                            newAccessoryName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        )
                    }
                }

                if !form.validationIssues.isEmpty {
                    Section("Validation") {
                        ForEach(form.validationIssues, id: \.self) { issue in
                            Text(issue.message)
                                .font(.callout)
                                .foregroundStyle(.red)
                        }
                    }
                }

                if let errorMessage = model.errorMessage {
                    Section {
                        Text(errorMessage)
                            .font(.callout)
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle(editing == nil ? "New configuration" : "Edit configuration")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        Task { await save() }
                    }
                    .disabled(!form.isValid || isSaving)
                }
            }
        }
    }

    private func save() async {
        isSaving = true
        defer { isSaving = false }
        do {
            _ = try await model.saveConfiguration(form)
            dismiss()
        } catch {
            // model.errorMessage surfaces the failure inside the sheet.
        }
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
