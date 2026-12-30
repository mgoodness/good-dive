import SwiftUI
import GoodDiveDomain

/// Create/edit dialog for a reusable Trip record (#108).
///
/// Hosts its content in the shared `EditorDialogSheet`, so Cancel carries
/// `.cancelAction`; edits clear a previous save failure, and a failed save
/// keeps the sheet open with the message inline.
struct TripEditorSheet: View {
    let model: TripManagementViewModel
    let editing: Trip?

    @State private var form: TripFormModel
    @State private var saveState = EditorDialogSaveState()
    @State private var didInteractWithName = false
    @Environment(\.dismiss) private var dismiss

    init(model: TripManagementViewModel, editing: Trip?) {
        self.model = model
        self.editing = editing
        _form = State(initialValue: model.makeForm(editing: editing))
    }

    var body: some View {
        @Bindable var form = form
        EditorDialogSheet(
            title: editing == nil ? "New trip" : "Edit trip",
            isSaveDisabled: !form.isValid,
            isSaving: saveState.isSaving,
            errorMessage: saveState.errorMessage,
            onCancel: { dismiss() },
            onSave: { Task { await save() } }
        ) {
            Section("Trip") {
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

                EditorDialogField("Start date", hint: "Optional") {
                    OptionalDayField(label: "Start date", day: $form.startDay)
                }

                EditorDialogField(
                    "End date",
                    hint: "Optional",
                    validationMessage: form.endDayValidationMessage
                ) {
                    OptionalDayField(label: "End date", day: $form.endDay)
                }

                EditorDialogField("Operator", hint: "Optional") {
                    Picker("Operator", selection: $form.operatorID) {
                        Text("None").tag(Optional<UUID>.none)
                        ForEach(operators) { operatorRecord in
                            Text(operatorRecord.name).tag(Optional(operatorRecord.id))
                        }
                    }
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

    /// Operators arrive name-ordered by `TripsPresentation`; the editor shows
    /// them in that one order rather than re-sorting.
    private var operators: [Operator] {
        model.state.content?.operators ?? []
    }

    private func save() async {
        await saveState.saveAndDismiss(
            input: { form.makeDraft() },
            fallbackMessage: "Could not save trip.",
            operation: { _ in await model.saveTrip(form) },
            errorMessage: { model.errorMessage },
            dismiss: { dismiss() }
        )
    }
}

/// One optional **Local date** day: a toggle sets or clears it, and the picker
/// renders the stored day through a fixed UTC calendar so it never shifts with
/// the device's zone.
struct OptionalDayField: View {
    let label: String
    @Binding var day: LocalDate?

    var body: some View {
        HStack(spacing: 8) {
            Toggle(
                label,
                isOn: Binding(
                    get: { day != nil },
                    set: { isOn in
                        if isOn {
                            day = day ?? LocalDate(storedDate: Date())
                        } else {
                            day = nil
                        }
                    }
                )
            )
            #if os(macOS)
                .toggleStyle(.checkbox)
            #endif
            .labelsHidden()
            .accessibilityLabel(label)

            if let day {
                DatePicker(
                    label,
                    selection: Binding(
                        get: { day.storedDate },
                        set: { self.day = LocalDate(storedDate: $0) }
                    ),
                    displayedComponents: .date
                )
                .environment(\.timeZone, TimeZone(secondsFromGMT: 0)!)
                .labelsHidden()
            } else {
                Text("Not set")
                    .foregroundStyle(.secondary)
            }
        }
    }
}
