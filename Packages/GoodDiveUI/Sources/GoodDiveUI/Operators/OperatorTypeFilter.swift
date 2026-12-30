import SwiftUI
import GoodDiveDomain

/// The Operator type filter above the list, in "all types" reset form.
struct OperatorTypeFilter: View {
    let selected: OperatorType?
    let onSelect: (OperatorType?) -> Void

    var body: some View {
        FilterMenuPicker(
            title: "Type",
            allCopy: "All types",
            selection: selected,
            identifier: "operators-filter-type",
            onSelect: onSelect
        ) {
            ForEach(OperatorType.allCases, id: \.self) { type in
                Text(type.displayName).tag(Optional(type))
            }
        }
    }
}
