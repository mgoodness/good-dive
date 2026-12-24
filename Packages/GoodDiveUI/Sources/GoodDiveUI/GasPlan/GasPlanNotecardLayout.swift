import CoreGraphics
import Foundation
import GoodDiveDomain

/// Avery 5388 notecard sheet geometry (SPEC §5.3).
///
/// US Letter portrait 8.5" × 11", three 5" × 3" cards stacked at 1" / 4" / 7"
/// from the top, 1" top/bottom margins and 1.75" left/right margins, 100%
/// scale. Coordinates use a top-left origin in points (72 pt per inch).
struct Avery5388Layout: Sendable {
    static let pointsPerInch: CGFloat = 72

    let pageSize: CGSize
    let cardSize: CGSize
    let cardsPerSheet: Int
    let topMargin: CGFloat
    let bottomMargin: CGFloat
    let leftMargin: CGFloat
    let rightMargin: CGFloat
    let scale: CGFloat

    static let standard = Avery5388Layout(
        pageSize: CGSize(
            width: 8.5 * pointsPerInch,
            height: 11 * pointsPerInch
        ),
        cardSize: CGSize(
            width: 5 * pointsPerInch,
            height: 3 * pointsPerInch
        ),
        cardsPerSheet: 3,
        topMargin: 1 * pointsPerInch,
        bottomMargin: 1 * pointsPerInch,
        leftMargin: 1.75 * pointsPerInch,
        rightMargin: 1.75 * pointsPerInch,
        scale: 1
    )

    /// Card slot rectangles in top-left coordinates, top to bottom.
    var cardSlots: [CGRect] {
        (0..<cardsPerSheet).compactMap { cardRect(forSlot: $0) }
    }

    func cardRect(forSlot slot: Int) -> CGRect? {
        guard slot >= 0, slot < cardsPerSheet else { return nil }
        return CGRect(
            x: leftMargin,
            y: topMargin + CGFloat(slot) * cardSize.height,
            width: cardSize.width,
            height: cardSize.height
        )
    }

    func sheetCount(forCardCount count: Int) -> Int {
        guard count > 0 else { return 0 }
        return (count + cardsPerSheet - 1) / cardsPerSheet
    }

    func pageCardIndices(forCardCount count: Int) -> [[Int]] {
        guard count > 0 else { return [] }
        return stride(from: 0, to: count, by: cardsPerSheet).map { start in
            Array(start..<min(start + cardsPerSheet, count))
        }
    }
}

/// One printed notecard: a full cylinder-set planning table.
struct GasPlanNotecardCard: Hashable, Sendable {
    let table: PlanningTable
    let presentation: GasPlanTablePresentation

    init(table: PlanningTable) {
        self.table = table
        self.presentation = GasPlanTablePresentation(table: table)
    }
}

/// Paginated print document: one full cylinder-set table per card, three
/// cards per US Letter sheet.
struct GasPlanNotecardDocument: Hashable, Sendable {
    let cards: [GasPlanNotecardCard]

    init(tables: [PlanningTable]) {
        self.cards = tables.map(GasPlanNotecardCard.init(table:))
    }

    init(cards: [GasPlanNotecardCard]) {
        self.cards = cards
    }

    var cardCount: Int {
        cards.count
    }

    var sheetCount: Int {
        Avery5388Layout.standard.sheetCount(forCardCount: cards.count)
    }

    var pages: [[GasPlanNotecardCard]] {
        Avery5388Layout.standard
            .pageCardIndices(forCardCount: cards.count)
            .map { indices in indices.map { cards[$0] } }
    }
}
