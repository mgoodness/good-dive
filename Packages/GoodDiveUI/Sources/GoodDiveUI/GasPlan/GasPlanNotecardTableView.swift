import SwiftUI
import GoodDiveDomain

/// Column geometry for the notecard-layout table shown in-app (same headers
/// and column order as the printed Avery 5388 cards).
struct GasPlanTableColumnMetrics: Sendable {
    let leadingWidths: [CGFloat]
    let turnWidth: CGFloat
    let spacing: CGFloat

    static let standard = GasPlanTableColumnMetrics(
        leadingWidths: [54, 66, 66, 104, 70],
        turnWidth: 72,
        spacing: 4
    )

    var naturalWidth: CGFloat {
        leadingWidths.reduce(0, +)
            + turnWidth * CGFloat(3)
            + spacing * CGFloat(7)
    }

    /// Resolves column widths that fill `availableWidth`, keeping the natural
    /// minimum width for horizontal scrolling on narrow phones.
    func resolvedWidths(availableWidth: CGFloat) -> (widths: [CGFloat], turn: CGFloat, total: CGFloat) {
        let total = max(naturalWidth, availableWidth)
        let extra = total - naturalWidth
        let columnBaseTotal = leadingWidths.reduce(0, +) + turnWidth * CGFloat(3)
        let leading = leadingWidths.map { base in
            base + extra * (base / columnBaseTotal)
        }
        let turn = turnWidth + extra * (turnWidth / columnBaseTotal)
        return (leading, turn, total)
    }

    func rowHeight(rowCount: Int) -> CGFloat {
        Self.headerHeight + Self.dividerHeight + Self.rowHeight * CGFloat(max(rowCount, 1))
    }

    static let headerHeight: CGFloat = 58
    static let rowHeight: CGFloat = 21
    static let dividerHeight: CGFloat = 1
}

/// In-app planning table rendered in the notecard layout: multi-row stacked
/// column headers, grouped `Turn pressure` super-header, centered headers and
/// values, tabular figures, units symbol in the headers (SPEC §5.3, §6.3).
struct GasPlanNotecardTableView: View {
    let presentation: GasPlanTablePresentation

    private let metrics = GasPlanTableColumnMetrics.standard

    var body: some View {
        GeometryReader { proxy in
            let resolved = metrics.resolvedWidths(availableWidth: proxy.size.width)
            ScrollView(.horizontal, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    header(resolved: resolved)
                        .frame(height: GasPlanTableColumnMetrics.headerHeight, alignment: .bottom)
                    Rectangle()
                        .fill(Color.primary)
                        .frame(width: resolved.total, height: GasPlanTableColumnMetrics.dividerHeight)
                    ForEach(Array(presentation.rows.enumerated()), id: \.offset) { index, row in
                        rowView(
                            row,
                            resolved: resolved,
                            isLast: index == presentation.rows.count - 1
                        )
                    }
                }
                .frame(width: resolved.total, alignment: .leading)
            }
        }
        .frame(height: metrics.rowHeight(rowCount: presentation.rows.count))
    }

    private func header(
        resolved: (widths: [CGFloat], turn: CGFloat, total: CGFloat)
    ) -> some View {
        let turnGroupWidth = resolved.turn * 3 + metrics.spacing * 2
        return HStack(alignment: .bottom, spacing: metrics.spacing) {
            ForEach(Array(presentation.leadingColumns.enumerated()), id: \.offset) { index, column in
                stackedHeader(column)
                    .frame(width: resolved.widths[index], alignment: .center)
            }

            VStack(spacing: 3) {
                VStack(spacing: 0) {
                    ForEach(Array(presentation.turnPressureHeader.lines.enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(.system(size: 10, weight: .bold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                }
                .frame(width: turnGroupWidth, alignment: .center)

                Rectangle()
                    .fill(Color.primary.opacity(0.8))
                    .frame(width: turnGroupWidth, height: 0.75)

                HStack(alignment: .bottom, spacing: metrics.spacing) {
                    ForEach(Array(presentation.turnColumns.enumerated()), id: \.offset) { _, column in
                        stackedHeader(column)
                            .frame(width: resolved.turn, alignment: .center)
                    }
                }
            }
            .overlay(alignment: .leading) {
                Rectangle()
                    .fill(Color.primary.opacity(0.8))
                    .frame(width: 1)
            }
        }
        .padding(.bottom, 3)
    }

    private func stackedHeader(_ column: GasPlanHeaderColumn) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(column.lines.enumerated()), id: \.offset) { _, line in
                Text(line)
                    .font(.system(size: 10, weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
        }
        .multilineTextAlignment(.center)
    }

    private func rowView(
        _ row: GasPlanRowPresentation,
        resolved: (widths: [CGFloat], turn: CGFloat, total: CGFloat),
        isLast: Bool
    ) -> some View {
        HStack(spacing: metrics.spacing) {
            ForEach(Array(row.cells.prefix(5).enumerated()), id: \.offset) { index, cell in
                cellView(cell, width: resolved.widths[index])
            }
            HStack(spacing: metrics.spacing) {
                ForEach(Array(row.cells.dropFirst(5).enumerated()), id: \.offset) { _, cell in
                    cellView(cell, width: resolved.turn)
                }
            }
            .overlay(alignment: .leading) {
                Rectangle()
                    .fill(Color.primary.opacity(0.65))
                    .frame(width: 0.75)
            }
        }
        .frame(height: GasPlanTableColumnMetrics.rowHeight)
        .overlay(alignment: .bottom) {
            if !isLast {
                Rectangle()
                    .fill(Color.secondary.opacity(0.25))
                    .frame(height: 0.5)
            }
        }
    }

    private func cellView(_ value: String, width: CGFloat) -> some View {
        Text(value)
            .font(.system(size: 11).monospacedDigit())
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .frame(width: width, alignment: .center)
    }
}

/// Low-emphasis ghost toolbar button style used for `Print notecards…` and
/// the print dialog's Cancel action (SPEC §6.3).
struct GasPlanGhostButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.callout)
            .foregroundStyle(configuration.isPressed ? Color.primary : Color.secondary)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(Color.secondary.opacity(0.35), lineWidth: 1)
            )
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.75 : 1)
    }
}
