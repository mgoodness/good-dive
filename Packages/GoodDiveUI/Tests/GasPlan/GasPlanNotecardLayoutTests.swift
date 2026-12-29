import CoreGraphics
import Testing
import GoodDiveDomain
@testable import GoodDiveUI

@Suite("Avery 5388 notecard layout and document")
struct GasPlanNotecardLayoutTests {
    @Test("US Letter portrait sheet has 1 inch vertical and 1.75 inch horizontal margins")
    func pageGeometry() {
        let layout = Avery5388Layout.standard

        #expect(layout.pageSize == CGSize(width: 612, height: 792))
        #expect(layout.cardSize == CGSize(width: 360, height: 216))
        #expect(layout.cardsPerSheet == 3)
        #expect(layout.topMargin == 72)
        #expect(layout.bottomMargin == 72)
        #expect(layout.leftMargin == 126)
        #expect(layout.rightMargin == 126)
        #expect(layout.scale == 1)

        // 10% scale? No: 100% scale means one inch is 72 points.
        #expect(layout.pageSize.width / 72 == 8.5)
        #expect(layout.pageSize.height / 72 == 11)
        #expect(layout.cardSize.width / 72 == 5)
        #expect(layout.cardSize.height / 72 == 3)
    }

    @Test("three 5x3 inch cards stack at 1, 4 and 7 inches from the top")
    func cardSlots() {
        let layout = Avery5388Layout.standard
        let slots = layout.cardSlots

        #expect(slots.count == 3)
        #expect(
            slots == [
                CGRect(x: 126, y: 72, width: 360, height: 216),
                CGRect(x: 126, y: 288, width: 360, height: 216),
                CGRect(x: 126, y: 504, width: 360, height: 216),
            ])
        #expect(layout.cardRect(forSlot: 0) == slots[0])
        #expect(layout.cardRect(forSlot: 2) == slots[2])
        #expect(layout.cardRect(forSlot: 3) == nil)
        #expect(layout.cardRect(forSlot: -1) == nil)

        let page = CGRect(origin: .zero, size: layout.pageSize)
        for slot in slots {
            #expect(page.contains(slot))
            // Centered: equal left and right gap, equal side gutter margins.
            #expect(slot.minX == layout.leftMargin)
            #expect(layout.pageSize.width - slot.maxX == layout.rightMargin)
        }
        // Bottom of the last card leaves the 1 inch bottom margin (no footer).
        #expect(layout.pageSize.height - slots[2].maxY == layout.bottomMargin)
    }

    @Test("sheet count rounds up three cards per sheet")
    func sheetCounts() {
        let layout = Avery5388Layout.standard
        #expect(layout.sheetCount(forCardCount: 0) == 0)
        #expect(layout.sheetCount(forCardCount: 1) == 1)
        #expect(layout.sheetCount(forCardCount: 3) == 1)
        #expect(layout.sheetCount(forCardCount: 4) == 2)
        #expect(layout.sheetCount(forCardCount: 6) == 2)
        #expect(layout.sheetCount(forCardCount: 7) == 3)

        #expect(layout.pageCardIndices(forCardCount: 0).isEmpty)
        #expect(layout.pageCardIndices(forCardCount: 1) == [[0]])
        #expect(layout.pageCardIndices(forCardCount: 4) == [[0, 1, 2], [3]])
        #expect(layout.pageCardIndices(forCardCount: 7) == [[0, 1, 2], [3, 4, 5], [6]])
    }

    @Test("document paginates one full cylinder-set table per card and keeps catalog order")
    func documentPagination() {
        let options = GasPlanCylinderCatalog.options(for: .metric)
        let first = options.first { $0.preset == .twelveLitre && $0.count == .doubles }!
        let second = options.first { $0.preset == .fifteenLitre && $0.count == .single }!
        let third = options.first { $0.preset == .al80 && $0.count == .single }!
        let fourth = options.first { $0.preset == .hp100 && $0.count == .single }!

        let tables = [first, second, third, fourth].map { option in
            PlanningTableGenerator.generate(
                cylinderSet: option.cylinderSet,
                unitSystem: .metric,
                label: option.name
            )
        }
        let document = GasPlanNotecardDocument(tables: tables)

        #expect(document.cardCount == 4)
        #expect(document.sheetCount == 2)
        #expect(document.pages.map(\.count) == [3, 1])
        #expect(
            document.cards.map(\.presentation.title) == [
                "D12 (24 L) · rated fill 200 bar",
                "15 L · rated fill 200 bar",
                "AL80 (11.1 L) · rated fill 207 bar",
                "HP100 (12.9 L) · rated fill 237 bar",
            ])
        #expect(document.cards.allSatisfy { $0.presentation.rows.count == 13 })
        #expect(GasPlanNotecardDocument(tables: []).cardCount == 0)
        #expect(GasPlanNotecardDocument(tables: []).sheetCount == 0)
        #expect(GasPlanNotecardDocument(tables: []).pages.isEmpty)
    }
}
