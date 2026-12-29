#if os(macOS)
    import AppKit
    import SwiftUI
    import Testing
    import GoodDiveDomain
    @testable import GoodDiveUI

    /// Render/accessibility coverage for the Dive-log controls #103 added: the
    /// Trip / Dive leader / Instructor / Operator filter pickers and the
    /// Add-to-Trip multi-select bar. `ImageRenderer` does not rasterise a
    /// `ScrollView`, so the tests render the loaded subviews directly.
    ///
    /// A `.menu` `Picker`'s option text is outside a render test, so the tests
    /// assert the pickers' labels and identifiers and the body `Text` around them
    /// (see `docs/testing/README.md`).
    private let diveLogSource = "DiveLog/DiveLogContentView.swift"

    @Suite("Dive log controls render")
    @MainActor
    struct DiveLogControlsRenderTests {
        private func makeModel(store: InMemoryGoodDiveStore) async throws -> DiveLogViewModel {
            let model = DiveLogViewModel(
                store: store,
                editingService: DiveEditingService(store: store),
                calendar: diveUITestCalendar(),
                locale: diveUITestLocale()
            )
            await model.reload()
            return model
        }

        private func view(_ model: DiveLogViewModel) -> DiveLogContentView {
            DiveLogContentView(model: model, displayUnitSystem: .metric, onOpenDive: { _ in })
        }

        private func text<Content: View>(_ content: Content) -> String {
            renderedPDFText(
                content.frame(width: 1000, height: 800, alignment: .topLeading),
                size: CGSize(width: 1000, height: 800)
            )
        }

        @Test("The loaded log renders its header, the date filter and every filter picker")
        func rendersNewFilterPickers() async throws {
            let store = InMemoryGoodDiveStore()
            try await store.savePerson(Person(createdAt: diveUITestReference, name: "Guide"))
            try await store.saveTrip(Trip(createdAt: diveUITestReference, name: "Baja 2026"))
            try await store.saveOperator(
                Operator(createdAt: diveUITestReference, name: "Cabo Day Boats", type: .diveShop)
            )
            try await store.saveDive(
                diveUITestDive(
                    name: "Row",
                    startDateTime: LocalDateTime(storedWallClock: diveUITestDate(2026, 1, 15, 9, 0))
                )
            )

            let model = try await makeModel(store: store)
            let content = try #require(model.state.content)
            let rendered = text(
                VStack(alignment: .leading) {
                    view(model).header(content)
                    view(model).filterBar(content)
                }
            )

            for expected in [
                "Dive log", "1 dive", "New dive", "Add to Trip", "Date filter",
                "Dive leader", "Instructor", "Trip", "Operator",
            ] {
                #expect(rendered.contains(expected), "missing rendered text: \(expected)")
            }
            for (member, identifier) in [
                ("leaderPicker", "dive-log-filter-leader"),
                ("instructorPicker", "dive-log-filter-instructor"),
                ("tripPicker", "dive-log-filter-trip"),
                ("operatorPicker", "dive-log-filter-operator"),
            ] {
                #expect(
                    try GoodDiveUISource.picker(
                        diveLogSource,
                        in: member,
                        declares: identifier
                    ),
                    "missing picker identifier: \(identifier) in \(member)"
                )
            }
        }

        @Test("Add-to-Trip mode renders its selection bar, Trip picker and Add button")
        func rendersAddToTripSelectionBar() async throws {
            let store = InMemoryGoodDiveStore()
            try await store.saveTrip(Trip(createdAt: diveUITestReference, name: "Baja 2026"))
            let dive = diveUITestDive(
                name: "Row",
                startDateTime: LocalDateTime(storedWallClock: diveUITestDate(2026, 1, 15, 9, 0))
            )
            try await store.saveDive(dive)

            let model = try await makeModel(store: store)
            let content = try #require(model.state.content)
            model.setTripSelectionMode(true)
            model.toggleTripSelection(dive.id)

            let rendered = text(
                VStack(alignment: .leading) {
                    view(model).header(content)
                    view(model).tripBar(content)
                }
            )

            for expected in ["1 selected", "Add to Trip", "Cancel"] {
                #expect(rendered.contains(expected), "missing selection control: \(expected)")
            }
            #expect(
                try GoodDiveUISource.picker(
                    diveLogSource,
                    in: "tripBar",
                    declares: "dive-log-trip-picker"
                ),
                "missing picker identifier: dive-log-trip-picker in tripBar"
            )
        }
    }
#endif
