import Testing

#if os(macOS)
    /// Guards the source scan render tests use to pin a `.menu` `Picker`'s
    /// identity: a headless test cannot read `.accessibilityIdentifier`, so the
    /// modifier is checked in the view source (see `docs/testing/README.md`).
    @Suite("Menu picker source")
    struct MenuPickerSourceTests {
        private func tripPickerSource(extra: String = "") -> String {
            """
            Picker(
                "Trip",
                selection: $trip
            ) {
                Text("All trips").tag(Optional<UUID>.none)
            }
            .pickerStyle(.menu)
            \(extra)
            """
        }

        @Test("An identifier on a Picker's modifier chain is a picker identifier")
        func findsPickerIdentifier() {
            let source = tripPickerSource(
                extra: #".accessibilityIdentifier("dive-log-filter-trip")"#
            )
            #expect(GoodDiveUISource.picker(declares: "dive-log-filter-trip", in: source))
        }

        @Test("An identifier on the next control is not that Picker's identifier")
        func ignoresOtherControls() {
            let source = tripPickerSource(
                extra: """
                    Button("Add to Trip") {}
                        .accessibilityIdentifier("dive-log-add-to-trip")
                    """
            )
            #expect(!GoodDiveUISource.picker(declares: "dive-log-add-to-trip", in: source))
            #expect(!GoodDiveUISource.picker(declares: "dive-log-filter-trip", in: source))
        }

        @Test("A commented-out identifier is not a picker identifier")
        func ignoresCommentedIdentifier() {
            let source = tripPickerSource(
                extra: #"// .accessibilityIdentifier("dive-log-filter-trip")"#
            )
            #expect(!GoodDiveUISource.picker(declares: "dive-log-filter-trip", in: source))
        }

        @Test("A label containing brackets does not truncate the declaration")
        func handlesBracketedLabel() {
            let source = """
                Picker("Trip (optional)", selection: $trip) {
                    Text("All trips").tag(Optional<UUID>.none)
                }
                .accessibilityIdentifier("dive-log-filter-trip")
                """
            #expect(GoodDiveUISource.picker(declares: "dive-log-filter-trip", in: source))
        }

        @Test("A picker without the identifier does not declare it")
        func ignoresMissingIdentifier() {
            #expect(
                !GoodDiveUISource.picker(
                    declares: "dive-log-filter-trip",
                    in: tripPickerSource()
                )
            )
        }

        @Test("A shared menu picker's identifier argument is a picker identifier")
        func findsSharedHelperIdentifier() {
            let source = """
                filterPicker(
                    "Trip",
                    allCopy: "All trips",
                    selection: $trip,
                    identifier: "dive-log-filter-trip",
                    onSelect: { _ in }
                ) {
                    Text("All trips").tag(Optional(UUID).none)
                }
                .pickerStyle(.menu)
                """
            #expect(GoodDiveUISource.picker(declares: "dive-log-filter-trip", in: source))
            #expect(!GoodDiveUISource.picker(declares: "dive-log-filter-site", in: source))
        }

        @Test("A view member's picker is found, and only that member's")
        func findsPickerInsideMember() throws {
            #expect(
                try GoodDiveUISource.picker(
                    "DiveLog/DiveLogContentView.swift",
                    in: "tripPicker",
                    declares: "dive-log-filter-trip"
                )
            )
            // The same identifier on the site picker's control is not tripPicker's.
            #expect(
                !(try GoodDiveUISource.picker(
                    "DiveLog/DiveLogContentView.swift",
                    in: "sitePicker",
                    declares: "dive-log-filter-trip"
                ))
            )
        }
    }
#endif
