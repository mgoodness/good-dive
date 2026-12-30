#if os(macOS)
    import AppKit
    import SwiftUI
    import Testing
    import GoodDiveDomain
    @testable import GoodDiveUI

    @Suite("Trip management render")
    @MainActor
    struct TripManagementRenderTests {
        @Test("The list renders every trip's name, dates, operator and location with edit and delete controls")
        func rendersTrips() async throws {
            let store = InMemoryGoodDiveStore()
            try await store.saveOperator(
                Operator(createdAt: diveUITestReference, name: "Sea of Cortez Divers")
            )
            let operatorID = try #require(try await store.allOperators().first?.id)
            try await store.saveTrip(
                Trip(
                    createdAt: diveUITestReference,
                    name: "Baja 2026",
                    startDay: LocalDate(year: 2026, month: 1, day: 15),
                    endDay: LocalDate(year: 2026, month: 1, day: 22),
                    operatorID: operatorID,
                    location: "Sea of Cortez",
                    notes: "Liveaboard week"
                )
            )
            try await store.saveTrip(Trip(createdAt: diveUITestReference, name: "Weekend"))
            let model = TripManagementViewModel(store: store)
            await model.reload()

            let text = renderedPDFText(
                framed(try sections(model), width: 700, height: 900),
                size: CGSize(width: 700, height: 900)
            )

            for expected in [
                "Baja 2026", "Weekend", "2026-01-15 – 2026-01-22",
                "Sea of Cortez Divers", "Sea of Cortez", "Liveaboard week",
                "Trips", "New trip", "Edit", "Delete",
            ] {
                #expect(text.contains(expected), "missing text: \(expected)")
            }
            #expect(!text.contains("No trips yet."))
        }

        @Test("An empty list explains the empty state and still offers New trip")
        func rendersEmptyState() async throws {
            let model = TripManagementViewModel(store: InMemoryGoodDiveStore())
            await model.reload()

            let text = renderedPDFText(
                framed(try sections(model), width: 700, height: 600),
                size: CGSize(width: 700, height: 600)
            )

            #expect(text.contains("No trips yet."))
            #expect(text.contains("New trip"))
        }

        @Test("The editor sheet uses the shared macOS dialog proportions")
        func rendersEditorSheet() {
            let model = TripManagementViewModel(store: InMemoryGoodDiveStore())
            let size = dialogHost(TripEditorSheet(model: model, editing: nil))

            #expect(size.width >= EditorDialogMetrics.minimumWidth)
            #expect(size.height > 0)
            #expect(size.height < 900)
        }

        private func sections(_ model: TripManagementViewModel) throws -> some View {
            let presentation = try #require(model.state.content)
            return ManagementFormSections(
                copy: .trips,
                records: model.records(in: presentation),
                isEmpty: model.isEmpty(presentation),
                noMatchesMessage: model.noMatchesMessage(presentation),
                errorMessages: [],
                label: { trip in
                    TripManagementRowLabel(
                        trip: trip,
                        operatorName: presentation.operatorName(for: trip.operatorID)
                    )
                },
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
    }
#endif
