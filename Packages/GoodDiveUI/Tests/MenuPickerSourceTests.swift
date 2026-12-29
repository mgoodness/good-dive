import Testing
@testable import GoodDiveUI

#if os(macOS)
/// Guards the source scan render tests use to pin a `.menu` `Picker`'s
/// identity: a headless test cannot read `.accessibilityIdentifier`, so the
/// modifier is checked in the view source (see `docs/testing/README.md`).
@Suite("Menu picker source")
struct MenuPickerSourceTests {
    @Test("An identifier on a Picker's modifier chain is a picker identifier")
    func findsPickerIdentifier() {
        let source = """
        Picker(
            "Trip",
            selection: $trip
        ) {
            Text("All trips").tag(Optional<UUID>.none)
        }
        .pickerStyle(.menu)
        .accessibilityIdentifier("dive-log-filter-trip")
        Button("Add to Trip") {}
        """
        #expect(GoodDiveUISource.picker(declares: "dive-log-filter-trip", in: source))
    }

    @Test("An identifier on the next control is not that Picker's identifier")
    func ignoresOtherControls() {
        let source = """
        Picker("Trip", selection: $trip) {
            Text("All trips").tag(Optional<UUID>.none)
        }
        .pickerStyle(.menu)
        Button("Add to Trip") {}
            .accessibilityIdentifier("dive-log-add-to-trip")
        """
        #expect(!GoodDiveUISource.picker(declares: "dive-log-add-to-trip", in: source))
        #expect(!GoodDiveUISource.picker(declares: "dive-log-filter-trip", in: source))
    }

    @Test("A picker without the identifier does not declare it")
    func ignoresMissingIdentifier() {
        let source = """
        Picker("Trip", selection: $trip) {
            Text("All trips").tag(Optional<UUID>.none)
        }
        """
        #expect(!GoodDiveUISource.picker(declares: "dive-log-filter-trip", in: source))
    }
}
#endif
