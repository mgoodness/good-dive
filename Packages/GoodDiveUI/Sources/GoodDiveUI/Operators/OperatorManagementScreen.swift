import SwiftUI
import GoodDiveDomain

/// Operator management surface pushed from Settings (#107).
///
/// Lists the reusable **Operator** records with their **Operator type**, and
/// lets the diver create, edit and delete them without editing a Dive. The
/// list filters by type. Deletes remove only the Operator record; Trip and
/// Dive references arrive in later tickets (#108, #109).
public struct OperatorManagementScreen: View {
    @Environment(\.goodDiveStore) private var store

    public init() {}

    public var body: some View {
        OperatorManagementContent(store: store)
    }
}

struct OperatorManagementContent: View {
    @State private var model: OperatorManagementViewModel
    @State private var editorTarget: OperatorEditorTarget?
    @State private var pendingDeletion: Operator?

    init(store: any GoodDiveStore) {
        _model = State(initialValue: OperatorManagementViewModel(store: store))
    }

    var body: some View {
        LoadStateView(state: model.state) { presentation in
            Form {
                OperatorManagementFormSections(
                    presentation: presentation,
                    errorMessages: errorMessages,
                    onNew: { editorTarget = OperatorEditorTarget(diveOperator: nil) },
                    onEdit: { diveOperator in
                        editorTarget = OperatorEditorTarget(diveOperator: diveOperator)
                    },
                    onDelete: { diveOperator in pendingDeletion = diveOperator },
                    onTypeFilter: { type in Task { await model.setTypeFilter(type) } }
                )
            }
            #if os(macOS)
            .formStyle(.grouped)
            #endif
        }
        .navigationTitle("Operators")
        .task {
            await model.reload()
        }
        .sheet(item: $editorTarget) { target in
            OperatorEditorSheet(model: model, editing: target.diveOperator)
        }
        .confirmationDialog(
            "Delete operator?",
            isPresented: Binding(
                get: { pendingDeletion != nil },
                set: { if !$0 { pendingDeletion = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                guard let diveOperator = pendingDeletion else { return }
                pendingDeletion = nil
                Task { await model.deleteOperator(id: diveOperator.id) }
            }
            Button("Cancel", role: .cancel) {
                pendingDeletion = nil
            }
        } message: {
            if let diveOperator = pendingDeletion {
                Text("Delete “\(diveOperator.name)”? Dives and trips are kept.")
            }
        }
    }

    private var errorMessages: [String] {
        [model.errorMessage, model.reloadErrorMessage].compactMap { $0 }
    }
}

/// The Operator sections of the management form, matching the house
/// `EditorDialogField` row style used by Settings.
struct OperatorManagementFormSections: View {
    let presentation: OperatorsPresentation
    let errorMessages: [String]
    let onNew: () -> Void
    let onEdit: (Operator) -> Void
    let onDelete: (Operator) -> Void
    let onTypeFilter: (OperatorType?) -> Void

    var body: some View {
        errorSections
        operatorsSection
    }

    private var errorSections: some View {
        ForEach(Array(errorMessages.enumerated()), id: \.offset) { _, message in
            Section {
                EditorDialogErrorBanner(message: message)
            }
        }
    }

    private var operatorsSection: some View {
        Section {
            Picker(
                "Type",
                selection: Binding(
                    get: { presentation.typeFilter },
                    set: { onTypeFilter($0) }
                )
            ) {
                Text("All types").tag(OperatorType?.none)
                ForEach(OperatorType.allCases, id: \.self) { type in
                    Text(type.displayName).tag(Optional(type))
                }
            }
            .accessibilityIdentifier("operators-filter-type")

            if presentation.isEmpty {
                Text("No operators yet.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else if presentation.hasNoMatches {
                Text("No operators of this type.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(presentation.operators) { diveOperator in
                    OperatorManagementRow(
                        diveOperator: diveOperator,
                        onEdit: { onEdit(diveOperator) },
                        onDelete: { onDelete(diveOperator) }
                    )
                }
            }

            Button(action: onNew) {
                Label("New operator", systemImage: "plus")
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("operators-new")
        } header: {
            Text("Operators")
        } footer: {
            Text("Dive shops, resorts and liveaboards you can attach to dives and trips.")
                .foregroundStyle(.secondary)
        }
    }
}

/// The record an Operator editor sheet is open for: nil creates a new one.
private struct OperatorEditorTarget: Identifiable {
    let id = UUID()
    let diveOperator: Operator?
}

/// One Operator row in the management list: name, optional type and optional
/// location in the label column, Edit and Delete in the control column - the
/// Settings Dive computer row layout. An untyped operator simply omits the
/// type line.
struct OperatorManagementRow: View {
    let diveOperator: Operator
    let onEdit: () -> Void
    let onDelete: () -> Void

    var body: some View {
        EditorDialogRow(label: {
            VStack(alignment: .trailing, spacing: 2) {
                Text(diveOperator.name)
                if let type = diveOperator.type {
                    Text(type.displayName)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if let location = diveOperator.location {
                    Text(location)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }) {
            HStack(spacing: 8) {
                Button("Edit", action: onEdit)
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("operator-edit-\(diveOperator.id.uuidString)")
                Button("Delete", role: .destructive, action: onDelete)
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("operator-delete-\(diveOperator.id.uuidString)")
            }
        }
    }
}
