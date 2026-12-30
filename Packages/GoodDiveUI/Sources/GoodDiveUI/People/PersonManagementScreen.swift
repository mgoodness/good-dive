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
        ManagementSurface(
            store: store,
            makeModel: { PersonManagementViewModel(store: $0) },
            copy: .people,
            label: { _, person in PersonManagementRowLabel(person: person) },
            editor: { model, person in PersonEditorSheet(model: model, editing: person) }
        )
    }
}

extension ManagementSurfaceCopy {
    static let people = ManagementSurfaceCopy(
        title: "People",
        emptyMessage: "No people yet.",
        newItemTitle: "New person",
        newItemIdentifier: "person-new",
        footer: "People are reusable records you can add to any dive as a Teammate, Dive leader or Instructor.",
        deleteTitle: "Delete person?",
        identifierPrefix: "person",
        deleteMessage: { name in
            """
            Delete “\(name)”? They are unlinked from every Dive's Teammates, \
            Dive leader and Instructor roles; the Dives themselves are kept.
            """
        }
    )
}

/// One Person row's label: name and optional notes.
struct PersonManagementRowLabel: View {
    let person: Person

    var body: some View {
        VStack(alignment: .trailing, spacing: 2) {
            Text(person.name)
            if let notes = person.notes {
                Text(notes)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

extension PersonManagementViewModel: ManagementSurfaceModel {
    func records(in presentation: PeoplePresentation) -> [Person] {
        presentation.people
    }

    func isEmpty(_ presentation: PeoplePresentation) -> Bool {
        presentation.isEmpty
    }

    func delete(_ record: Person) async {
        await deletePerson(id: record.id)
    }
}
