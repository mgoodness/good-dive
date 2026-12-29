import SwiftUI
import GoodDiveDomain

/// Create/edit dialog for a reusable Person record (ticket #105).
///
/// Hosts its content in the shared `EditorDialogSheet`, so Cancel carries
/// `.cancelAction`; edits clear a previous save failure, and a failed save
/// keeps the sheet open with the message inline.
struct PersonEditorSheet: View {
    let model: PersonManagementViewModel
    let editing: Person?

    @State private var form: PersonFormModel
    @State private var saveState = EditorDialogSaveState()
    @State private var didInteractWithName = false
    @Environment(\.dismiss) private var dismiss

    init(model: PersonManagementViewModel, editing: Person?) {
        self.model = model
        self.editing = editing
        _form = State(initialValue: model.makeForm(editing: editing))
    }

    var body: some View {
        @Bindable var form = form
        EditorDialogSheet(
            title: editing == nil ? "New person" : "Edit person",
            isSaveDisabled: !form.isValid,
            isSaving: saveState.isSaving,
            errorMessage: saveState.errorMessage,
            onCancel: { dismiss() },
            onSave: { Task { await save() } }
        ) {
            Section("Person") {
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
            fallbackMessage: "Could not save person.",
            operation: { _ in await model.savePerson(form) },
            errorMessage: { model.errorMessage },
            dismiss: { dismiss() }
        )
    }
}
