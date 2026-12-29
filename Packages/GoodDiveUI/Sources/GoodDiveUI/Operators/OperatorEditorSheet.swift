import SwiftUI
import GoodDiveDomain

/// Create/edit dialog for a reusable Operator record (#107).
///
/// Hosts its content in the shared `EditorDialogSheet`, so Cancel carries
/// `.cancelAction`; edits clear a previous save failure, and a failed save
/// keeps the sheet open with the message inline.
struct OperatorEditorSheet: View {
    let model: OperatorManagementViewModel
    let editing: Operator?

    @State private var form: OperatorFormModel
    @State private var saveState = EditorDialogSaveState()
    @State private var didInteractWithName = false
    @Environment(\.dismiss) private var dismiss

    init(model: OperatorManagementViewModel, editing: Operator?) {
        self.model = model
        self.editing = editing
        _form = State(initialValue: model.makeForm(editing: editing))
    }

    var body: some View {
        @Bindable var form = form
        EditorDialogSheet(
            title: editing == nil ? "New operator" : "Edit operator",
            isSaveDisabled: !form.isValid,
            isSaving: saveState.isSaving,
            errorMessage: saveState.errorMessage,
            onCancel: { dismiss() },
            onSave: { Task { await save() } }
        ) {
            Section("Operator") {
                EditorDialogField(
                    "Name",
                    hint: "Required",
                    validationMessage: didInteractWithName ? form.nameValidationMessage : nil
                ) {
                    TextField("Name", text: $form.name, prompt: Text("Required"))
                        .textFieldStyle(.roundedBorder)
                        .multilineTextAlignment(.leading)
                        .onChange(of: form.name) { _, _ in
                            didInteractWithName = true
                        }
                }

                EditorDialogField("Type", hint: "Optional") {
                    OperatorTypePicker(selection: $form.type)
                }

                EditorDialogField("Location", hint: "Optional") {
                    TextField("Location", text: $form.location, prompt: Text("Optional"))
                        .textFieldStyle(.roundedBorder)
                        .multilineTextAlignment(.leading)
                }

                EditorDialogField("Notes", hint: "Optional") {
                    TextField("Notes", text: $form.notes, prompt: Text("Optional"), axis: .vertical)
                        .lineLimit(3...6)
                        .textFieldStyle(.roundedBorder)
                        .multilineTextAlignment(.leading)
                }
            }
        }
        .onChange(of: form.revision) { _, _ in
            saveState.clearError()
        }
    }

    private func save() async {
        await saveState.saveAndDismiss(
            input: { form.makeDraft() },
            fallbackMessage: "Could not save operator.",
            operation: { _ in await model.saveOperator(form) },
            errorMessage: { model.errorMessage },
            dismiss: { dismiss() }
        )
    }
}

/// Optional Operator type picker: "None" clears it, so an operator whose type
/// is unknown can be saved untyped.
struct OperatorTypePicker: View {
    @Binding var selection: OperatorType?

    var body: some View {
        Picker("Type", selection: $selection) {
            Text("None").tag(OperatorType?.none)
            ForEach(OperatorType.allCases, id: \.self) { type in
                Text(type.displayName).tag(Optional(type))
            }
        }
        .accessibilityIdentifier("operator-type")
    }
}
