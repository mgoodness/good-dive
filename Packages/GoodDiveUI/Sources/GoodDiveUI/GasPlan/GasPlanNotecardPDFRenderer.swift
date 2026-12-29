import CoreGraphics
import CoreText
import Foundation
import GoodDiveDomain

/// Shared CoreGraphics/CoreText renderer for Avery 5388 notecard sheets.
///
/// Used by both platform printing back ends (macOS print/PDF export and iOS
/// AirPrint), so the printed page layout is identical and testable without
/// showing a print panel.
enum GasPlanNotecardPDFRenderer {
    /// Renders all selected cards into a US Letter portrait PDF, three cards
    /// per sheet. Returns nil when there are no cards.
    static func data(
        for document: GasPlanNotecardDocument,
        layout: Avery5388Layout = .standard
    ) -> Data? {
        let pages = document.pages
        guard !pages.isEmpty else { return nil }

        guard let pdfData = CFDataCreateMutable(nil, 0),
            let consumer = CGDataConsumer(data: pdfData)
        else {
            return nil
        }
        var mediaBox = CGRect(origin: .zero, size: layout.pageSize)
        guard let context = CGContext(consumer: consumer, mediaBox: &mediaBox, nil) else {
            return nil
        }

        for cards in pages {
            context.beginPDFPage(nil)
            drawPage(cards: cards, in: context, layout: layout)
            context.endPDFPage()
        }
        context.closePDF()
        return pdfData as Data
    }

    /// Draws one sheet of cards into a bottom-left-origin CoreGraphics context
    /// (PDF context or bitmap context).
    static func drawPage(
        cards: [GasPlanNotecardCard],
        in context: CGContext,
        layout: Avery5388Layout = .standard
    ) {
        context.saveGState()
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(origin: .zero, size: layout.pageSize))
        context.restoreGState()

        for (slot, card) in cards.prefix(layout.cardsPerSheet).enumerated() {
            guard let topLeft = layout.cardRect(forSlot: slot) else { continue }
            let cardRect = CGRect(
                x: topLeft.minX,
                y: layout.pageSize.height - topLeft.maxY,
                width: topLeft.width,
                height: topLeft.height
            )
            drawCard(card, in: cardRect, layout: layout, context: context)
        }
    }

    // MARK: Card drawing

    private static let ink = CGColor(gray: 0.08, alpha: 1)
    private static let bodyRule = CGColor(gray: 0.72, alpha: 1)

    private static func drawCard(
        _ card: GasPlanNotecardCard,
        in cardRect: CGRect,
        layout: Avery5388Layout,
        context: CGContext
    ) {
        context.saveGState()
        context.clip(to: cardRect)
        context.translateBy(x: cardRect.minX, y: cardRect.maxY)
        context.scaleBy(x: 1, y: -1)
        drawCardContent(card.presentation, cardSize: layout.cardSize, context: context)
        context.restoreGState()
    }

    private static func drawCardContent(
        _ presentation: GasPlanTablePresentation,
        cardSize: CGSize,
        context: CGContext
    ) {
        let paddingTop: CGFloat = 0.10 * 72
        let paddingHorizontal: CGFloat = 0.12 * 72
        let paddingBottom: CGFloat = 0.08 * 72
        let content = CGRect(
            x: paddingHorizontal,
            y: paddingTop,
            width: cardSize.width - 2 * paddingHorizontal,
            height: cardSize.height - paddingTop - paddingBottom
        )

        // Card header: name + rated fill on the left, plan basis on the right.
        let headerHeight: CGFloat = 14
        let halfWidth = content.width * 0.5
        drawText(
            presentation.title,
            font: font(size: 9.5, bold: true),
            color: ink,
            in: CGRect(x: content.minX, y: content.minY, width: halfWidth, height: headerHeight),
            alignment: .left,
            context: context
        )
        drawText(
            presentation.meta,
            font: font(size: 6.6, bold: false),
            color: ink,
            in: CGRect(
                x: content.midX,
                y: content.minY,
                width: halfWidth,
                height: headerHeight
            ),
            alignment: .right,
            context: context
        )
        let ruleY = content.minY + headerHeight
        strokeLine(
            from: CGPoint(x: content.minX, y: ruleY),
            to: CGPoint(x: content.maxX, y: ruleY),
            width: 1.5,
            color: ink,
            context: context
        )

        let tableTop = ruleY + 2.5
        let tableBottom = content.maxY
        let headerBlockHeight: CGFloat = 34
        let fractions: [CGFloat] = [0.13, 0.11, 0.11, 0.16, 0.12, 0.37 / 3, 0.37 / 3, 0.37 / 3]
        let columnWidths = fractions.map { content.width * $0 }
        var columnRects: [CGRect] = []
        var x = content.minX
        for (index, width) in columnWidths.enumerated() {
            let cellWidth =
                index == columnWidths.count - 1
                ? content.maxX - x
                : width
            columnRects.append(
                CGRect(x: x, y: tableTop, width: cellWidth, height: headerBlockHeight)
            )
            x += cellWidth
        }

        drawHeader(
            presentation: presentation,
            columns: columnRects,
            tableTop: tableTop,
            headerHeight: headerBlockHeight,
            context: context
        )
        strokeLine(
            from: CGPoint(x: columnRects[5].minX, y: tableTop),
            to: CGPoint(x: columnRects[5].minX, y: tableBottom),
            width: 0.8,
            color: ink,
            context: context
        )

        let bodyTop = tableTop + headerBlockHeight
        let rows = presentation.rows
        guard !rows.isEmpty else { return }
        let rowHeight = (tableBottom - bodyTop) / CGFloat(rows.count)
        let bodyFont = font(size: 7.2, bold: false)
        for (rowIndex, row) in rows.enumerated() {
            let rowRect = CGRect(
                x: content.minX,
                y: bodyTop + CGFloat(rowIndex) * rowHeight,
                width: content.width,
                height: rowHeight
            )
            for (columnIndex, value) in row.cells.enumerated() where columnIndex < columnRects.count {
                let cellRect = CGRect(
                    x: columnRects[columnIndex].minX,
                    y: rowRect.minY,
                    width: columnRects[columnIndex].width,
                    height: rowHeight
                )
                drawText(
                    value,
                    font: bodyFont,
                    color: ink,
                    in: cellRect,
                    alignment: .center,
                    context: context
                )
            }
            if rowIndex < rows.count - 1 {
                strokeLine(
                    from: CGPoint(x: content.minX, y: rowRect.maxY),
                    to: CGPoint(x: content.maxX, y: rowRect.maxY),
                    width: 0.5,
                    color: bodyRule,
                    context: context
                )
            }
        }
    }

    private static func drawHeader(
        presentation: GasPlanTablePresentation,
        columns: [CGRect],
        tableTop: CGFloat,
        headerHeight: CGFloat,
        context: CGContext
    ) {
        guard columns.count == 8 else { return }
        let headerFont = font(size: 6.4, bold: true)
        let lineHeight: CGFloat = 6.6

        // Leading five columns: multi-row stacked headers, bottom-aligned.
        for (columnIndex, column) in presentation.leadingColumns.enumerated() {
            let rect = columns[columnIndex]
            let stackHeight = CGFloat(column.lines.count) * lineHeight
            let startY = tableTop + headerHeight - stackHeight
            for (lineIndex, line) in column.lines.enumerated() {
                let lineRect = CGRect(
                    x: rect.minX,
                    y: startY + CGFloat(lineIndex) * lineHeight,
                    width: rect.width,
                    height: lineHeight
                )
                drawText(
                    line,
                    font: headerFont,
                    color: ink,
                    in: lineRect,
                    alignment: .center,
                    context: context
                )
            }
        }

        // Grouped Turn pressure super-header spanning the three turn columns.
        let turnStartX = columns[5].minX
        let turnWidth = columns[7].maxX - turnStartX
        let superHeight: CGFloat = 16
        let superLines = presentation.turnPressureHeader.lines
        let superStackHeight = CGFloat(superLines.count) * lineHeight
        let superStartY = tableTop + (superHeight - superStackHeight) / 2
        for (lineIndex, line) in superLines.enumerated() {
            let lineRect = CGRect(
                x: turnStartX,
                y: superStartY + CGFloat(lineIndex) * lineHeight,
                width: turnWidth,
                height: lineHeight
            )
            drawText(
                line,
                font: headerFont,
                color: ink,
                in: lineRect,
                alignment: .center,
                context: context
            )
        }
        strokeLine(
            from: CGPoint(x: turnStartX, y: tableTop + superHeight),
            to: CGPoint(x: turnStartX + turnWidth, y: tableTop + superHeight),
            width: 0.6,
            color: ink,
            context: context
        )

        // Turn pressure sub-columns (All usable / ½ usable / ⅓ usable).
        let subTop = tableTop + superHeight
        let subHeight = headerHeight - superHeight
        let subStackHeight = 2 * lineHeight
        let subStartY = subTop + (subHeight - subStackHeight) / 2
        for (turnIndex, column) in presentation.turnColumns.enumerated() {
            let rect = columns[5 + turnIndex]
            for (lineIndex, line) in column.lines.enumerated() {
                let lineRect = CGRect(
                    x: rect.minX,
                    y: subStartY + CGFloat(lineIndex) * lineHeight,
                    width: rect.width,
                    height: lineHeight
                )
                drawText(
                    line,
                    font: headerFont,
                    color: ink,
                    in: lineRect,
                    alignment: .center,
                    context: context
                )
            }
        }

        // Header bottom rule.
        strokeLine(
            from: CGPoint(x: columns[0].minX, y: tableTop + headerHeight),
            to: CGPoint(x: columns[7].maxX, y: tableTop + headerHeight),
            width: 0.9,
            color: ink,
            context: context
        )
    }

    // MARK: Primitives (local top-left flipped card coordinates)

    private enum TextAlignment {
        case left
        case center
        case right
    }

    private static func font(size: CGFloat, bold: Bool) -> CTFont {
        let name = bold ? "HelveticaNeue-Bold" : "HelveticaNeue"
        return CTFontCreateWithName(name as CFString, size, nil)
    }

    private static func drawText(
        _ text: String,
        font: CTFont,
        color: CGColor,
        in rect: CGRect,
        alignment: TextAlignment,
        context: CGContext
    ) {
        guard !text.isEmpty else { return }
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): color,
        ]
        let attributed = NSAttributedString(string: text, attributes: attributes)
        let line = CTLineCreateWithAttributedString(attributed)
        var ascent: CGFloat = 0
        var descent: CGFloat = 0
        var leading: CGFloat = 0
        let width = CGFloat(CTLineGetTypographicBounds(line, &ascent, &descent, &leading))
        let x: CGFloat
        switch alignment {
        case .left:
            x = rect.minX
        case .center:
            x = rect.midX - width / 2
        case .right:
            x = rect.maxX - width
        }
        // The context is flipped to top-left coordinates; flip the text matrix
        // so glyphs render upright from a baseline in top-left space.
        let baseline = rect.midY + (ascent - descent) / 2
        context.saveGState()
        context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        context.textPosition = CGPoint(x: x, y: baseline)
        CTLineDraw(line, context)
        context.restoreGState()
    }

    private static func strokeLine(
        from start: CGPoint,
        to end: CGPoint,
        width: CGFloat,
        color: CGColor,
        context: CGContext
    ) {
        context.saveGState()
        context.setStrokeColor(color)
        context.setLineWidth(width)
        context.move(to: start)
        context.addLine(to: end)
        context.strokePath()
        context.restoreGState()
    }
}
