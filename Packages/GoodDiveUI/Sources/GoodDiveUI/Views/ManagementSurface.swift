import SwiftUI
import GoodDiveDomain

/// The copy that distinguishes one management surface from another.
///
/// Person, Operator and Trip management are the same screen — a loaded list of
/// reusable records with New/Edit/Delete, the shared confirmation dialog and
/// inline error banners — so they share `ManagementSurface` and differ only in
/// this copy and each record's row label.
struct ManagementSurfaceCopy: Sendable {
    /// The navigation title and the list section header.
    let title: String
    /// The explanation shown when the store holds no record at all.
    let emptyMessage: String
    /// The inline-create button's drawn label.
    let newItemTitle: String
    /// The inline-create button's accessibility identifier.
    let newItemIdentifier: String
    /// The section footer explaining what the records are for.
    let footer: String
    /// The confirmation dialog's title.
    let deleteTitle: String
    /// Prefix of the row's Edit/Delete accessibility identifiers.
    let identifierPrefix: String
    /// The confirmation dialog's message for a record with this name.
    let deleteMessage: @Sendable (String) -> String
}

/// The loaded list a `ManagementSurface` renders.
@MainActor
protocol ManagementSurfaceModel {
    associatedtype Record: NamedMetadataRecord
    associatedtype Presentation

    /// Loaded presentation; `.initialLoading` until the first load completes.
    var state: LoadState<Presentation> { get }
    /// Last create/update/delete failure, if any.
    var errorMessage: String? { get }
    /// Error from a reload after `.loaded`; the loaded list stays visible.
    var reloadErrorMessage: String? { get }
    /// Reloads the list, keeping any previously loaded records visible.
    func reload() async
    /// The records the list shows, in display order.
    func records(in presentation: Presentation) -> [Record]
    /// True when the store holds no record at all.
    func isEmpty(_ presentation: Presentation) -> Bool
    /// A message for a non-empty list whose filter matched nothing.
    func noMatchesMessage(_ presentation: Presentation) -> String?
    /// Deletes the record and propagates its references.
    func delete(_ record: Record) async
}

extension ManagementSurfaceModel {
    func noMatchesMessage(_ presentation: Presentation) -> String? { nil }
}

/// One management surface for Person, Operator and Trip records (#105, #107,
/// #108): a loaded, name-ordered list of reusable records with New/Edit/Delete,
/// the shared confirmation dialog and inline error banners.
///
/// The three screens previously copied this scaffolding, and had already
/// drifted; one surface parameterised by title, row label and delete copy keeps
/// their behaviour identical.
struct ManagementSurface<Model: ManagementSurfaceModel, RowLabel: View, Filters: View, Editor: View>: View {
    @State private var model: Model
    let copy: ManagementSurfaceCopy
    let label: (Model, Model.Record) -> RowLabel
    let filters: (Model, Model.Presentation) -> Filters
    let editor: (Model, Model.Record?) -> Editor

    @State private var editorTarget: ManagementEditorTarget<Model.Record>?
    @State private var pendingDeletion: Model.Record?

    init(
        store: any GoodDiveStore,
        makeModel: (any GoodDiveStore) -> Model,
        copy: ManagementSurfaceCopy,
        @ViewBuilder label: @escaping (Model, Model.Record) -> RowLabel,
        @ViewBuilder filters: @escaping (Model, Model.Presentation) -> Filters,
        @ViewBuilder editor: @escaping (Model, Model.Record?) -> Editor
    ) {
        _model = State(initialValue: makeModel(store))
        self.copy = copy
        self.label = label
        self.filters = filters
        self.editor = editor
    }

    var body: some View {
        LoadStateView(state: model.state) { presentation in
            Form {
                ManagementFormSections(
                    copy: copy,
                    records: model.records(in: presentation),
                    isEmpty: model.isEmpty(presentation),
                    noMatchesMessage: model.noMatchesMessage(presentation),
                    errorMessages: errorMessages,
                    label: { record in label(model, record) },
                    filters: filters(model, presentation),
                    onNew: { editorTarget = ManagementEditorTarget(record: nil) },
                    onEdit: { record in editorTarget = ManagementEditorTarget(record: record) },
                    onDelete: { record in pendingDeletion = record }
                )
            }
            #if os(macOS)
                .formStyle(.grouped)
            #endif
        }
        .navigationTitle(copy.title)
        .task {
            await model.reload()
        }
        .sheet(item: $editorTarget) { target in
            editor(model, target.record)
        }
        .confirmationDialog(
            copy.deleteTitle,
            isPresented: Binding(
                get: { pendingDeletion != nil },
                set: { if !$0 { pendingDeletion = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                guard let record = pendingDeletion else { return }
                pendingDeletion = nil
                Task { await model.delete(record) }
            }
            Button("Cancel", role: .cancel) {
                pendingDeletion = nil
            }
        } message: {
            if let record = pendingDeletion {
                Text(copy.deleteMessage(record.name))
            }
        }
    }

    private var errorMessages: [String] {
        [model.errorMessage, model.reloadErrorMessage].compactMap { $0 }
    }
}

extension ManagementSurface where Filters == EmptyView {
    init(
        store: any GoodDiveStore,
        makeModel: (any GoodDiveStore) -> Model,
        copy: ManagementSurfaceCopy,
        @ViewBuilder label: @escaping (Model, Model.Record) -> RowLabel,
        @ViewBuilder editor: @escaping (Model, Model.Record?) -> Editor
    ) {
        self.init(
            store: store,
            makeModel: makeModel,
            copy: copy,
            label: label,
            filters: { _, _ in EmptyView() },
            editor: editor
        )
    }
}

/// The sections of a management form, matching the house `EditorDialogField`
/// row style used by Settings.
struct ManagementFormSections<Record: NamedMetadataRecord, RowLabel: View, Filters: View>: View {
    let copy: ManagementSurfaceCopy
    let records: [Record]
    let isEmpty: Bool
    let noMatchesMessage: String?
    let errorMessages: [String]
    let label: (Record) -> RowLabel
    let filters: Filters
    let onNew: () -> Void
    let onEdit: (Record) -> Void
    let onDelete: (Record) -> Void

    var body: some View {
        errorSections
        recordSection
    }

    private var errorSections: some View {
        ForEach(Array(errorMessages.enumerated()), id: \.offset) { _, message in
            Section {
                EditorDialogErrorBanner(message: message)
            }
        }
    }

    private var recordSection: some View {
        Section {
            filters

            if isEmpty {
                Text(copy.emptyMessage)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else if let noMatchesMessage {
                Text(noMatchesMessage)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(records) { record in
                    ManagementRecordRow(
                        label: label(record),
                        identifierPrefix: copy.identifierPrefix,
                        recordID: record.id,
                        onEdit: { onEdit(record) },
                        onDelete: { onDelete(record) }
                    )
                }
            }

            Button(action: onNew) {
                Label(copy.newItemTitle, systemImage: "plus")
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier(copy.newItemIdentifier)
        } header: {
            Text(copy.title)
        } footer: {
            Text(copy.footer)
                .foregroundStyle(.secondary)
        }
    }
}

/// The record an editor sheet is open for: nil creates a new one.
private struct ManagementEditorTarget<Record>: Identifiable {
    let id = UUID()
    let record: Record?
}

/// One record row in a management list: the record's label in the label column,
/// Edit and Delete in the control column — the Settings Dive computer layout.
struct ManagementRecordRow<Label: View>: View {
    let label: Label
    let identifierPrefix: String
    let recordID: UUID
    let onEdit: () -> Void
    let onDelete: () -> Void

    var body: some View {
        EditorDialogRow(label: { label }) {
            HStack(spacing: 8) {
                Button("Edit", action: onEdit)
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("\(identifierPrefix)-edit-\(recordID.uuidString)")
                Button("Delete", role: .destructive, action: onDelete)
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("\(identifierPrefix)-delete-\(recordID.uuidString)")
            }
        }
    }
}
