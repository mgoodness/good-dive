import SwiftUI

/// One menu-style filter picker: a title, an "all" reset option, the option list
/// and the accessibility identifier the render tests pin.
///
/// The dive log's filters and the Operator type filter all present this shape,
/// so they share it rather than each repeating the `Binding(get:set:)` and
/// `.pickerStyle(.menu)` idiom.
struct FilterMenuPicker<Value: Hashable, Options: View>: View {
    let title: String
    let allCopy: String
    let selection: Value?
    let identifier: String
    let onSelect: (Value?) -> Void
    let options: () -> Options

    init(
        title: String,
        allCopy: String,
        selection: Value?,
        identifier: String,
        onSelect: @escaping (Value?) -> Void,
        @ViewBuilder options: @escaping () -> Options
    ) {
        self.title = title
        self.allCopy = allCopy
        self.selection = selection
        self.identifier = identifier
        self.onSelect = onSelect
        self.options = options
    }

    var body: some View {
        Picker(
            title,
            selection: Binding(
                get: { selection },
                set: { onSelect($0) }
            )
        ) {
            Text(allCopy).tag(Optional<Value>.none)
            options()
        }
        .pickerStyle(.menu)
        .accessibilityIdentifier(identifier)
    }
}
