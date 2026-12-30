import SwiftUI
import GoodDiveDomain

/// Operator management surface pushed from Settings (#107).
///
/// Lists the reusable **Operator** records with their **Operator type**, and
/// lets the diver create, edit and delete them without editing a Dive. The
/// list filters by type. Deletes clear every Trip that referenced the
/// Operator and every Dive override that pointed at it, deleting no Dive or
/// Trip and bumping only the dives whose override changed.
public struct OperatorManagementScreen: View {
    @Environment(\.goodDiveStore) private var store

    public init() {}

    public var body: some View {
        ManagementSurface(
            store: store,
            makeModel: { OperatorManagementViewModel(store: $0) },
            copy: .operators,
            label: { _, operatorRecord in OperatorManagementRowLabel(operatorRecord: operatorRecord) },
            filters: { model, presentation in
                OperatorTypeFilter(
                    selected: presentation.typeFilter,
                    onSelect: { type in
                        Task { await model.setTypeFilter(type) }
                    }
                )
            },
            editor: { model, operatorRecord in OperatorEditorSheet(model: model, editing: operatorRecord) }
        )
    }
}

extension ManagementSurfaceCopy {
    static let operators = ManagementSurfaceCopy(
        title: "Operators",
        emptyMessage: "No operators yet.",
        newItemTitle: "New operator",
        newItemIdentifier: "operators-new",
        footer: "Dive shops, resorts and liveaboards you can attach to dives and trips.",
        deleteTitle: "Delete operator?",
        identifierPrefix: "operator",
        deleteMessage: { name in "Delete “\(name)”? Dives and trips are kept." }
    )
}

/// The Operator type filter above the list, in "all types" reset form.
struct OperatorTypeFilter: View {
    let selected: OperatorType?
    let onSelect: (OperatorType?) -> Void

    var body: some View {
        Picker(
            "Type",
            selection: Binding(
                get: { selected },
                set: { onSelect($0) }
            )
        ) {
            Text("All types").tag(OperatorType?.none)
            ForEach(OperatorType.allCases, id: \.self) { type in
                Text(type.displayName).tag(Optional(type))
            }
        }
        .accessibilityIdentifier("operators-filter-type")
    }
}

/// One Operator row's label: name, optional type and optional location. An
/// untyped operator simply omits the type line.
struct OperatorManagementRowLabel: View {
    let operatorRecord: Operator

    var body: some View {
        VStack(alignment: .trailing, spacing: 2) {
            Text(operatorRecord.name)
            if let type = operatorRecord.type {
                Text(type.displayName)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let location = operatorRecord.location {
                Text(location)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

extension OperatorManagementViewModel: ManagementSurfaceModel {
    func records(in presentation: OperatorsPresentation) -> [Operator] {
        presentation.operators
    }

    func isEmpty(_ presentation: OperatorsPresentation) -> Bool {
        presentation.isEmpty
    }

    func noMatchesMessage(_ presentation: OperatorsPresentation) -> String? {
        presentation.hasNoMatches ? "No operators of this type." : nil
    }

    func delete(_ record: Operator) async {
        await deleteOperator(id: record.id)
    }
}
