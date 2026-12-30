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
        ManagementSurface(
            store: store,
            makeModel: { TripManagementViewModel(store: $0) },
            copy: .trips,
            label: { model, trip in
                TripManagementRowLabel(
                    trip: trip,
                    operatorName: model.state.content?.operatorName(for: trip.operatorID)
                )
            },
            editor: { model, trip in TripEditorSheet(model: model, editing: trip) }
        )
    }
}

extension ManagementSurfaceCopy {
    static let trips = ManagementSurfaceCopy(
        title: "Trips",
        emptyMessage: "No trips yet.",
        newItemTitle: "New trip",
        newItemIdentifier: "trips-new",
        footer: "Group dives by the trip that ran or hosted them.",
        deleteTitle: "Delete trip?",
        identifierPrefix: "trip",
        deleteMessage: { name in "Delete “\(name)”? Its dives are kept and unlinked." }
    )
}

/// One Trip row's label: name, optional date range, operator, location and notes.
struct TripManagementRowLabel: View {
    let trip: Trip
    let operatorName: String?

    var body: some View {
        VStack(alignment: .trailing, spacing: 2) {
            Text(trip.name)
            if let days = DiveDisplayFormat.tripDays(startDay: trip.startDay, endDay: trip.endDay) {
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
    }
}

extension TripManagementViewModel: ManagementSurfaceModel {
    func records(in presentation: TripsPresentation) -> [Trip] {
        presentation.trips
    }

    func isEmpty(_ presentation: TripsPresentation) -> Bool {
        presentation.isEmpty
    }

    func delete(_ record: Trip) async {
        await deleteTrip(id: record.id)
    }
}

// No presentation helpers on `Trip`: date ranges render through
// `DiveDisplayFormat.tripDays`, the shared display-formatting home.
