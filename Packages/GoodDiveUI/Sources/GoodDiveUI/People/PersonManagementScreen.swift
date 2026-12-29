import SwiftUI
import GoodDiveDomain

/// Person management surface pushed from Settings (ticket #105).
///
/// Lists the reusable **Person** records and lets the diver create, rename,
/// edit notes for and delete them without editing a Dive. Deletes go through
/// `MetadataService`, which unlinks the Person from every Dive's Teammates,
/// Dive leader and Instructor role and bumps those dives' `logbookRevision`;
/// inline quick-create from a Dive's logbook editor is unchanged.
public struct PersonManagementScreen: View {
    @Environment(\.goodDiveStore) private var store

    public init() {}

    public var body: some View {
        PersonManagementContent(store: store)
    }
}

struct PersonManagementContent: View {
    @State private var model: PersonManagementViewModel
    @State private var editorTarget: PersonEditorTarget?
    @State private var pendingDeletion: Person?

    init(store: any GoodDiveStore) {
        _model = State(initialValue: PersonManagementViewModel(store: store))
    }

    var body: some View {
        LoadStateView(state: model.state) { presentation in
            Form {
                PersonManagementFormSections(
                    presentation: presentation,
                    errorMessages: errorMessages,
                    onNew: { editorTarget = PersonEditorTarget(person: nil) },
                    onEdit: { person in editorTarget = PersonEditorTarget(person: person) },
                    onDelete: { person in pendingDeletion = person }
                )
            }
            #if os(macOS)
                .formStyle(.grouped)
            #endif
        }
        .navigationTitle("People")
        .task {
            await model.reload()
        }
        .sheet(item: $editorTarget) { target in
            PersonEditorSheet(model: model, editing: target.person)
        }
        .confirmationDialog(
            "Delete person?",
            isPresented: Binding(
                get: { pendingDeletion != nil },
                set: { if !$0 { pendingDeletion = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                guard let person = pendingDeletion else { return }
                pendingDeletion = nil
                Task { await model.deletePerson(id: person.id) }
            }
            Button("Cancel", role: .cancel) {
                pendingDeletion = nil
            }
        } message: {
            if let person = pendingDeletion {
                Text(
                    """
                    Delete “\(person.name)”? They are unlinked from every Dive's \
                    Teammates, Dive leader and Instructor roles; the Dives \
                    themselves are kept.
                    """
                )
            }
        }
    }

    private var errorMessages: [String] {
        [model.errorMessage, model.reloadErrorMessage].compactMap { $0 }
    }
}

/// The People sections of the management form, matching the house
/// `EditorDialogField` row style used by Settings.
struct PersonManagementFormSections: View {
    let presentation: PeoplePresentation
    let errorMessages: [String]
    let onNew: () -> Void
    let onEdit: (Person) -> Void
    let onDelete: (Person) -> Void

    var body: some View {
        errorSections
        peopleSection
    }

    private var errorSections: some View {
        ForEach(Array(errorMessages.enumerated()), id: \.offset) { _, message in
            Section {
                EditorDialogErrorBanner(message: message)
            }
        }
    }

    private var peopleSection: some View {
        Section {
            if presentation.isEmpty {
                Text("No people yet.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(presentation.people) { person in
                    PersonManagementRow(
                        person: person,
                        onEdit: { onEdit(person) },
                        onDelete: { onDelete(person) }
                    )
                }
            }

            Button(action: onNew) {
                Label("New person", systemImage: "plus")
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("person-new")
        } header: {
            Text("People")
        } footer: {
            Text("People are reusable records you can add to any dive as a Teammate, Dive leader or Instructor.")
                .foregroundStyle(.secondary)
        }
    }
}

/// The record a Person editor sheet is open for: nil edits a new Person.
private struct PersonEditorTarget: Identifiable {
    let id = UUID()
    let person: Person?
}

/// One Person row in the management list: name and optional notes in the label
/// column, Edit and Delete in the control column — the Settings Dive computer
/// row layout.
struct PersonManagementRow: View {
    let person: Person
    let onEdit: () -> Void
    let onDelete: () -> Void

    var body: some View {
        EditorDialogRow(label: {
            VStack(alignment: .trailing, spacing: 2) {
                Text(person.name)
                if let notes = person.notes {
                    Text(notes)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }) {
            HStack(spacing: 8) {
                Button("Edit", action: onEdit)
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("person-edit-\(person.id.uuidString)")
                Button("Delete", role: .destructive, action: onDelete)
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("person-delete-\(person.id.uuidString)")
            }
        }
    }
}
