#if os(macOS)
import AppKit
import SwiftUI
import Testing
import GoodDiveDomain
@testable import GoodDiveUI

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
            framed(sections(model), width: 700, height: 900),
            size: CGSize(width: 700, height: 900)
        )

        for expected in [
            "Aqua Shop", "Coral Queen", "Dive shop", "Liveaboard",
            "Operators", "New operator", "Edit", "Delete", "All types",
        ] {
            #expect(text.contains(expected), "missing text: \(expected)")
        }
        #expect(text.contains("Monterey, CA"))
        #expect(!text.contains("No operators yet."))
    }

    @Test("An operator row without a type renders only its name and controls")
    func rendersUntypedOperatorRow() {
        let operatorRecord = Operator(createdAt: diveUITestReference, name: "Unknown Operator")
        let row = OperatorManagementRow(
            operatorRecord: operatorRecord,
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
            framed(sections(model), width: 700, height: 600),
            size: CGSize(width: 700, height: 600)
        )

        #expect(text.contains("No operators yet."))
        #expect(text.contains("New operator"))
    }

    @Test("A type filter with no matches says so and keeps the way back to all types")
    func rendersNoMatches() async throws {
        let store = InMemoryGoodDiveStore()
        try await store.saveOperator(
            Operator(createdAt: diveUITestReference, name: "Aqua Shop", type: .diveShop)
        )
        let model = OperatorManagementViewModel(store: store)
        await model.reload()
        await model.setTypeFilter(.resort)

        let text = renderedPDFText(
            framed(sections(model), width: 700, height: 600),
            size: CGSize(width: 700, height: 600)
        )

        #expect(text.contains("No operators of this type."))
        #expect(text.contains(OperatorType.resort.displayName))
        #expect(!text.contains("Aqua Shop"))
    }

    private func sections(_ model: OperatorManagementViewModel) -> some View {
        OperatorManagementFormSections(
            presentation: model.state.content ?? OperatorsPresentation(),
            errorMessages: [],
            onNew: {},
            onEdit: { _ in },
            onDelete: { _ in },
            onTypeFilter: { _ in }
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
