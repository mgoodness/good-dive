#if os(macOS)
    import AppKit
    import SwiftUI
    import Testing
    import GoodDiveDomain
    @testable import GoodDiveUI

    @Suite("Person management render")
    @MainActor
    struct PersonManagementRenderTests {
        @Test("The list renders every person's name and notes with edit and delete controls")
        func rendersPeople() async throws {
            let store = InMemoryGoodDiveStore()
            try await store.savePerson(
                Person(createdAt: diveUITestReference, name: "Ada", notes: "Course director")
            )
            try await store.savePerson(
                Person(createdAt: diveUITestReference, name: "Bo")
            )
            let model = PersonManagementViewModel(store: store)
            await model.reload()

            let text = renderedPDFText(
                framed(try sections(model), width: 700, height: 900),
                size: CGSize(width: 700, height: 900)
            )

            for name in [
                "Ada", "Bo", "People", "New person", "Edit", "Delete",
                "People are reusable records you can add to any dive as a Teammate, Dive leader or Instructor.",
            ] {
                #expect(text.contains(name), "missing text: \(name)")
            }
            #expect(text.contains("Course director"))
            #expect(!text.contains("No people yet."))
        }

        @Test("An empty list explains the empty state and still offers New person")
        func rendersEmptyState() async throws {
            let model = PersonManagementViewModel(store: InMemoryGoodDiveStore())
            await model.reload()

            let text = renderedPDFText(
                framed(try sections(model), width: 700, height: 600),
                size: CGSize(width: 700, height: 600)
            )

            #expect(text.contains("No people yet."))
            #expect(text.contains("New person"))
        }

        private func sections(_ model: PersonManagementViewModel) throws -> some View {
            let presentation = try #require(model.state.content)
            return ManagementFormSections(
                copy: .people,
                records: model.records(in: presentation),
                isEmpty: model.isEmpty(presentation),
                noMatchesMessage: model.noMatchesMessage(presentation),
                errorMessages: [],
                label: { PersonManagementRowLabel(person: $0) },
                filters: EmptyView(),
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
            let model = PersonManagementViewModel(store: InMemoryGoodDiveStore())
            let size = dialogHost(PersonEditorSheet(model: model, editing: nil))

            #expect(size.width >= EditorDialogMetrics.minimumWidth)
            #expect(size.height > 0)
            #expect(size.height < 900)
        }
    }
#endif
