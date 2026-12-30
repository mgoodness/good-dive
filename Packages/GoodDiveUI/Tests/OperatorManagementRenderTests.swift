#if os(macOS)
    import AppKit
    import SwiftUI
    import Testing
    import GoodDiveDomain
    @testable import GoodDiveUI

    private let operatorManagementSource = "Operators/OperatorManagementScreen.swift"

    @Suite("Operator management render")
    @MainActor
    struct OperatorManagementRenderTests {
        @Test("The list renders every operator's name and type with edit and delete controls")
        func rendersOperators() async throws {
            let store = InMemoryGoodDiveStore()
            try await store.saveOperator(
                Operator(
                    createdAt: diveUITestReference,
                    name: "Aqua Shop",
                    type: .diveShop,
                    location: "Monterey, CA"
                )
            )
            try await store.saveOperator(
                Operator(createdAt: diveUITestReference, name: "Coral Queen", type: .liveaboard)
            )
            let model = OperatorManagementViewModel(store: store)
            await model.reload()

            let text = renderedPDFText(
                framed(try sections(model), width: 700, height: 900),
                size: CGSize(width: 700, height: 900)
            )

            for expected in [
                "Aqua Shop", "Coral Queen", "Dive shop", "Liveaboard",
                "Operators", "New operator", "Edit", "Delete", "Type",
            ] {
                #expect(text.contains(expected), "missing text: \(expected)")
            }
            #expect(text.contains("Monterey, CA"))
            #expect(!text.contains("No operators yet."))
            // The type filter's options are menu content, drawn only while the menu
            // is open; the picker is pinned by its label above and its identifier
            // here, and every Operator type by OperatorFormTests.offersEveryType.
            #expect(
                try typeFilterCarriesItsIdentifier(),
                "missing picker identifier: operators-filter-type"
            )
        }

        @Test("An operator row without a type renders only its name and controls")
        func rendersUntypedOperatorRow() {
            let operatorRecord = Operator(createdAt: diveUITestReference, name: "Unknown Operator")
            let row = ManagementRecordRow(
                label: OperatorManagementRowLabel(operatorRecord: operatorRecord),
                identifierPrefix: "operator",
                recordID: operatorRecord.id,
                onEdit: {},
                onDelete: {}
            )

            let text = renderedPDFText(
                framed(row, width: 600, height: 120),
                size: CGSize(width: 600, height: 120)
            )

            #expect(text.contains("Unknown Operator"))
            #expect(text.contains("Edit"))
            #expect(!text.contains(OperatorType.diveShop.displayName))
        }

        @Test("An empty list explains the empty state and still offers New operator")
        func rendersEmptyState() async throws {
            let model = OperatorManagementViewModel(store: InMemoryGoodDiveStore())
            await model.reload()

            let text = renderedPDFText(
                framed(try sections(model), width: 700, height: 600),
                size: CGSize(width: 700, height: 600)
            )

            #expect(text.contains("No operators yet."))
            #expect(text.contains("New operator"))
        }

        @Test("A type filter with no matches says so and hides the filtered operators")
        func rendersNoMatches() async throws {
            let store = InMemoryGoodDiveStore()
            try await store.saveOperator(
                Operator(createdAt: diveUITestReference, name: "Aqua Shop", type: .diveShop)
            )
            let model = OperatorManagementViewModel(store: store)
            await model.reload()
            await model.setTypeFilter(.resort)

            let text = renderedPDFText(
                framed(try sections(model), width: 700, height: 600),
                size: CGSize(width: 700, height: 600)
            )

            #expect(text.contains("No operators of this type."))
            #expect(text.contains("Type"))
            #expect(!text.contains("Aqua Shop"))
            #expect(
                try typeFilterCarriesItsIdentifier(),
                "missing picker identifier: operators-filter-type"
            )
        }

        /// The type filter is declared in `OperatorTypeFilter`; a headless render
        /// cannot read its `accessibilityIdentifier` (see `docs/testing/README.md`).
        private func typeFilterCarriesItsIdentifier() throws -> Bool {
            try GoodDiveUISource.picker(
                declares: "operators-filter-type",
                in: GoodDiveUISource.text(operatorManagementSource)
            )
        }

        private func sections(_ model: OperatorManagementViewModel) throws -> some View {
            let presentation = try #require(model.state.content)
            return ManagementFormSections(
                copy: .operators,
                records: model.records(in: presentation),
                isEmpty: model.isEmpty(presentation),
                noMatchesMessage: model.noMatchesMessage(presentation),
                errorMessages: [],
                label: { OperatorManagementRowLabel(operatorRecord: $0) },
                filters: OperatorTypeFilter(selected: presentation.typeFilter, onSelect: { _ in }),
                onNew: {},
                onEdit: { _ in },
                onDelete: { _ in }
            )
        }

        private func framed<Content: View>(
            _ content: Content,
            width: CGFloat,
            height: CGFloat
        ) -> some View {
            VStack(alignment: .leading, spacing: 0) {
                content
            }
            .frame(width: width, height: height, alignment: .topLeading)
        }

        @Test("The editor sheet uses the shared macOS dialog proportions")
        func rendersEditorSheet() {
            let model = OperatorManagementViewModel(store: InMemoryGoodDiveStore())
            let size = dialogHost(OperatorEditorSheet(model: model, editing: nil))

            #expect(size.width >= EditorDialogMetrics.minimumWidth)
            #expect(size.height > 0)
            #expect(size.height < 900)
        }
    }
#endif
