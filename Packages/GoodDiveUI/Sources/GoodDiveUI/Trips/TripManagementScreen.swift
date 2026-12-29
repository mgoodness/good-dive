import SwiftUI
import GoodDiveDomain

/// Trip management surface pushed from Settings (#108).
///
/// Lists the reusable **Trip** records with their dates, **Operator**, location
/// and notes, and lets the diver create, edit and delete them without editing a
/// Dive. Deleting a Trip unlinks its dives rather than deleting them.
public struct TripManagementScreen: View {
    @Environment(\.goodDiveStore) private var store

    public init() {}

    public var body: some View {
        TripManagementContent(store: store)
    }
}

struct TripManagementContent: View {
    @State private var model: TripManagementViewModel
    @State private var editorTarget: TripEditorTarget?
    @State private var pendingDeletion: Trip?

    init(store: any GoodDiveStore) {
        _model = State(initialValue: TripManagementViewModel(store: store))
    }

    var body: some View {
        LoadStateView(state: model.state) { presentation in
            Form {
                TripManagementFormSections(
                    presentation: presentation,
                    errorMessages: errorMessages,
                    onNew: { editorTarget = TripEditorTarget(trip: nil) },
                    onEdit: { trip in editorTarget = TripEditorTarget(trip: trip) },
                    onDelete: { trip in pendingDeletion = trip }
                )
            }
            #if os(macOS)
            .formStyle(.grouped)
            #endif
        }
        .navigationTitle("Trips")
        .task {
            await model.reload()
        }
        .sheet(item: $editorTarget) { target in
            TripEditorSheet(model: model, editing: target.trip)
        }
        .confirmationDialog(
            "Delete trip?",
            isPresented: Binding(
                get: { pendingDeletion != nil },
                set: { if !$0 { pendingDeletion = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                guard let trip = pendingDeletion else { return }
                pendingDeletion = nil
                Task { await model.deleteTrip(id: trip.id) }
            }
            Button("Cancel", role: .cancel) {
                pendingDeletion = nil
            }
        } message: {
            if let trip = pendingDeletion {
                Text("Delete “\(trip.name)”? Its dives are kept and unlinked.")
            }
        }
    }

    private var errorMessages: [String] {
        [model.errorMessage, model.reloadErrorMessage].compactMap { $0 }
    }
}

/// The Trip sections of the management form, matching the house
/// `EditorDialogField` row style used by Settings.
struct TripManagementFormSections: View {
    let presentation: TripsPresentation
    let errorMessages: [String]
    let onNew: () -> Void
    let onEdit: (Trip) -> Void
    let onDelete: (Trip) -> Void

    var body: some View {
        errorSections
        tripsSection
    }

    private var errorSections: some View {
        ForEach(Array(errorMessages.enumerated()), id: \.offset) { _, message in
            Section {
                EditorDialogErrorBanner(message: message)
            }
        }
    }

    private var tripsSection: some View {
        Section {
            if presentation.isEmpty {
                Text("No trips yet.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(presentation.trips) { trip in
                    TripManagementRow(
                        trip: trip,
                        operatorName: presentation.operatorName(for: trip.operatorID),
                        onEdit: { onEdit(trip) },
                        onDelete: { onDelete(trip) }
                    )
                }
            }

            Button(action: onNew) {
                Label("New trip", systemImage: "plus")
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("trips-new")
        } header: {
            Text("Trips")
        } footer: {
            Text("Group dives by the trip that ran or hosted them.")
                .foregroundStyle(.secondary)
        }
    }
}

/// The record a Trip editor sheet is open for: nil creates a new one.
private struct TripEditorTarget: Identifiable {
    let id = UUID()
    let trip: Trip?
}

/// One Trip row in the management list: name, optional date range, operator
/// and location in the label column, Edit and Delete in the control column.
struct TripManagementRow: View {
    let trip: Trip
    let operatorName: String?
    let onEdit: () -> Void
    let onDelete: () -> Void

    var body: some View {
        EditorDialogRow(label: {
            VStack(alignment: .trailing, spacing: 2) {
                Text(trip.name)
                if let days = trip.dayRangeText {
                    Text(days)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if let operatorName {
                    Text(operatorName)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if let location = trip.location {
                    Text(location)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let notes = trip.notes {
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
                    .accessibilityIdentifier("trip-edit-\(trip.id.uuidString)")
                Button("Delete", role: .destructive, action: onDelete)
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("trip-delete-\(trip.id.uuidString)")
            }
        }
    }
}

extension Trip {
    /// Human-readable stored date range: both days, one open end, or nil.
    var dayRangeText: String? {
        switch (startDay, endDay) {
        case let (start?, end?):
            return "\(start.dateText) – \(end.dateText)"
        case let (start?, nil):
            return "From \(start.dateText)"
        case let (nil, end?):
            return "Until \(end.dateText)"
        case (nil, nil):
            return nil
        }
    }
}
