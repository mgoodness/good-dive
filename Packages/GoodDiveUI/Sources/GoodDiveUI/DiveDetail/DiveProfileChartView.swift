import SwiftUI
import GoodDiveDomain

/// Depth profile and gas-supply pressure chart with labelled axes, Pressure
/// gaps drawn as breaks and reasoned in a list, and a pointer readout on the
/// depth profile; readings are never interpolated across a gap.
struct DiveProfileChartView: View {
    static let pointerHint = "Hover or drag to read depth"
    static let depthChartAccessibilityLabel = "Depth profile over time"
    static let pressureChartAccessibilityLabel =
        "Gas supply pressure profile; gaps are never interpolated"
    static let pointerReadoutAccessibilityLabel = "Depth under pointer"

    let presentation: DiveProfilePresentation
    let unitSystem: UnitSystem

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !presentation.hasDepthData && presentation.pressure.isEmpty {
                Text("No profile samples")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                if presentation.hasDepthData {
                    HStack {
                        Text("Depth")
                            .font(.caption.weight(.semibold))
                        Spacer()
                        if let maxDepth = presentation.maxDepth {
                            Text("Max \(DiveDisplayFormat.depth(maxDepth, in: unitSystem))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    DiveDepthProfileChart(
                        presentation: presentation,
                        unitSystem: unitSystem
                    )
                }

                if !presentation.pressure.isEmpty {
                    HStack {
                        Text("Gas supply pressure")
                            .font(.caption.weight(.semibold))
                        Spacer()
                        if presentation.pressure.hasPressureData {
                            Text("\(presentation.pressure.pressurePointCount) readings")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    DivePressureProfileChart(
                        presentation: presentation,
                        unitSystem: unitSystem
                    )
                } else if presentation.hasDepthData {
                    Text("No gas supply pressure readings")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if !presentation.pressure.gaps.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Pressure gaps")
                            .font(.caption.weight(.semibold))
                        ForEach(presentation.pressure.gaps) { gap in
                            HStack(spacing: 6) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .font(.caption2)
                                    .foregroundStyle(.orange)
                                Text(gap.reasonText)
                                    .font(.caption.weight(.semibold))
                                if let range = rangeText(for: gap) {
                                    Text(range)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private func rangeText(for gap: PressureGapSpan) -> String? {
        if let start = gap.startMilliseconds, let end = gap.endMilliseconds {
            let startText = DiveDisplayFormat.duration(seconds: Int(max(0, start) / 1_000))
            let endText = DiveDisplayFormat.duration(seconds: Int(max(0, end) / 1_000))
            return "\(startText) – \(endText)"
        }
        if gap.endSampleIndex >= gap.startSampleIndex {
            return "Samples \(gap.startSampleIndex + 1)–\(gap.endSampleIndex + 1)"
        }
        return nil
    }
}

// MARK: - Chart layout

private struct ProfileChartLayout {
    let size: CGSize
    let leadingGutter: CGFloat
    let trailingInset: CGFloat
    let topInset: CGFloat
    let bottomInset: CGFloat
    let timeAxisHeight: CGFloat

    static let standard = ProfileChartLayout(
        size: .zero,
        leadingGutter: 56,
        trailingInset: 24,
        topInset: 8,
        bottomInset: 2,
        timeAxisHeight: 16
    )

    func resized(to size: CGSize) -> ProfileChartLayout {
        ProfileChartLayout(
            size: size,
            leadingGutter: leadingGutter,
            trailingInset: trailingInset,
            topInset: topInset,
            bottomInset: bottomInset,
            timeAxisHeight: timeAxisHeight
        )
    }

    var plotRect: CGRect {
        CGRect(
            x: leadingGutter,
            y: topInset,
            width: Swift.max(size.width - leadingGutter - trailingInset, 1),
            height: Swift.max(size.height - topInset - bottomInset - timeAxisHeight, 1)
        )
    }

    func x(elapsedMilliseconds: Int64, durationMilliseconds: Int64) -> CGFloat {
        let rect = plotRect
        guard durationMilliseconds > 0 else { return rect.minX }
        let ratio = Double(elapsedMilliseconds) / Double(durationMilliseconds)
        return rect.minX + CGFloat(min(max(ratio, 0), 1)) * rect.width
    }

    func y(depth: Depth, maxDepth: Depth) -> CGFloat {
        let rect = plotRect
        guard maxDepth.millimetres > 0 else { return rect.minY }
        let ratio = Double(depth.millimetres) / Double(maxDepth.millimetres)
        return rect.minY + CGFloat(min(max(ratio, 0), 1)) * rect.height
    }

    func y(pressure: Pressure, range: ClosedRange<Int64>?) -> CGFloat {
        let rect = plotRect
        guard let range, range.upperBound > range.lowerBound else {
            return rect.midY
        }
        let low = Double(range.lowerBound)
        let high = Double(range.upperBound)
        let ratio = (Double(pressure.millibars) - low) / (high - low)
        return rect.minY + CGFloat(1 - min(max(ratio, 0), 1)) * rect.height
    }
}

// MARK: - Depth chart

private struct DiveDepthProfileChart: View {
    let presentation: DiveProfilePresentation
    let unitSystem: UnitSystem
    @State private var pointerElapsedMilliseconds: Int64?

    private var readout: ProfileReadout? {
        guard let elapsed = pointerElapsedMilliseconds else { return nil }
        return presentation.readout(atElapsedMilliseconds: elapsed)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            GeometryReader { proxy in
                let layout = ProfileChartLayout.standard.resized(to: proxy.size)
                let domain = presentation.chartDomain
                let maxIntervals = proxy.size.width < 420 ? 3 : 4
                let timeTicks = presentation.timeAxisTicks(maxIntervals: maxIntervals)
                let depthTicks = presentation.depthAxisTicks(unitSystem: unitSystem)
                ZStack(alignment: .topLeading) {
                    DiveDepthProfileCanvas(
                        presentation: presentation,
                        layout: layout,
                        depthTicks: depthTicks,
                        readout: readout
                    )
                    .frame(width: proxy.size.width, height: proxy.size.height)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(DiveProfileChartView.depthChartAccessibilityLabel)
                    .accessibilityValue(accessibilityValue)
                    .accessibilityAdjustableAction { direction in
                        adjustPointer(direction: direction, domain: domain)
                    }
                    .accessibilityIdentifier("depth-profile-plot")

                    ForEach(depthTicks) { tick in
                        Text(tick.label)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .fixedSize()
                            .position(
                                x: layout.leadingGutter / 2 - 2,
                                y: layout.y(
                                    depth: tick.depth,
                                    maxDepth: domain?.maxDepth ?? Depth(millimetres: 0)
                                )
                            )
                            .accessibilityLabel(tick.label)
                    }

                    ForEach(timeTicks) { tick in
                        Text(tick.label)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .fixedSize()
                            .position(
                                x: layout.x(
                                    elapsedMilliseconds: tick.elapsedMilliseconds,
                                    durationMilliseconds: domain?.durationMilliseconds ?? 0
                                ),
                                y: layout.plotRect.maxY + layout.timeAxisHeight / 2
                            )
                            .accessibilityLabel(tick.label)
                    }
                }
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    switch phase {
                    case let .active(location):
                        updatePointer(at: location, layout: layout, domain: domain)
                    case .ended:
                        pointerElapsedMilliseconds = nil
                    }
                }
                .simultaneousGesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            updatePointer(at: value.location, layout: layout, domain: domain)
                        }
                        .onEnded { _ in
                            pointerElapsedMilliseconds = nil
                        }
                )
            }
            .frame(height: 168)

            readoutRow
        }
    }

    private var readoutRow: some View {
        Group {
            if let readout {
                Text(readout.readoutText(in: unitSystem))
                    .font(.caption)
                    .foregroundStyle(.primary)
                    .accessibilityLabel(DiveProfileChartView.pointerReadoutAccessibilityLabel)
                    .accessibilityValue(accessibleReadout(readout))
                    .accessibilityIdentifier("depth-pointer-readout")
            } else {
                Text(DiveProfileChartView.pointerHint)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(height: 16, alignment: .leading)
    }

    private var accessibilityValue: String {
        guard let readout else { return "No time selected" }
        return accessibleReadout(readout)
    }

    private func accessibleReadout(_ readout: ProfileReadout) -> String {
        readout.accessibleText(in: unitSystem)
    }

    private func updatePointer(
        at location: CGPoint,
        layout: ProfileChartLayout,
        domain: ProfileChartDomain?
    ) {
        guard let domain else { return }
        let rect = layout.plotRect
        guard rect.width > 0 else { return }
        let fraction = Double((location.x - rect.minX) / rect.width)
        pointerElapsedMilliseconds = domain.elapsedMilliseconds(atFraction: fraction)
    }

    private func adjustPointer(
        direction: AccessibilityAdjustmentDirection,
        domain: ProfileChartDomain?
    ) {
        guard let domain else { return }
        let step = Swift.max(domain.durationMilliseconds / 20, 1)
        let current = pointerElapsedMilliseconds ?? 0
        switch direction {
        case .increment:
            pointerElapsedMilliseconds = min(current + step, domain.durationMilliseconds)
        case .decrement:
            pointerElapsedMilliseconds = max(current - step, 0)
        @unknown default:
            break
        }
    }
}

private struct DiveDepthProfileCanvas: View {
    let presentation: DiveProfilePresentation
    let layout: ProfileChartLayout
    let depthTicks: [ProfileDepthTick]
    let readout: ProfileReadout?

    var body: some View {
        Canvas { context, _ in
            guard let domain = presentation.chartDomain else { return }
            let rect = layout.plotRect

            for tick in depthTicks {
                let y = layout.y(depth: tick.depth, maxDepth: domain.maxDepth)
                var grid = Path()
                grid.move(to: CGPoint(x: rect.minX, y: y))
                grid.addLine(to: CGPoint(x: rect.maxX, y: y))
                context.stroke(
                    grid,
                    with: .color(Color.secondary.opacity(0.12)),
                    lineWidth: 1
                )
            }

            let surfaceY = layout.y(
                depth: Depth(millimetres: 0),
                maxDepth: domain.maxDepth
            )
            var axes = Path()
            axes.move(to: CGPoint(x: rect.minX, y: rect.minY))
            axes.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
            axes.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            context.stroke(
                axes,
                with: .color(Color.secondary.opacity(0.25)),
                lineWidth: 1
            )

            var surface = Path()
            surface.move(to: CGPoint(x: rect.minX, y: surfaceY))
            surface.addLine(to: CGPoint(x: rect.maxX, y: surfaceY))
            context.stroke(
                surface,
                with: .color(Color.secondary.opacity(0.35)),
                style: StrokeStyle(lineWidth: 1, dash: [3, 3])
            )

            let points = presentation.depthPoints
            guard !points.isEmpty else { return }

            func mapPoint(_ sample: ProfileDepthPoint) -> CGPoint {
                let elapsed = sample.timeMilliseconds - domain.startMilliseconds
                return CGPoint(
                    x: layout.x(
                        elapsedMilliseconds: elapsed,
                        durationMilliseconds: domain.durationMilliseconds
                    ),
                    y: layout.y(depth: sample.depth, maxDepth: domain.maxDepth)
                )
            }

            if points.count == 1, let only = points.first {
                let center = mapPoint(only)
                let dot = CGRect(x: center.x - 2.5, y: center.y - 2.5, width: 5, height: 5)
                context.fill(Path(ellipseIn: dot), with: .color(.blue))
                return
            }

            var fill = Path()
            fill.move(to: CGPoint(x: rect.minX, y: surfaceY))
            for sample in points {
                fill.addLine(to: mapPoint(sample))
            }
            fill.addLine(to: CGPoint(x: rect.maxX, y: surfaceY))
            fill.closeSubpath()
            context.fill(fill, with: .color(Color.blue.opacity(0.12)))

            var line = Path()
            line.move(to: mapPoint(points[0]))
            for sample in points.dropFirst() {
                line.addLine(to: mapPoint(sample))
            }
            context.stroke(line, with: .color(.blue), lineWidth: 2)

            if let readout {
                let x = layout.x(
                    elapsedMilliseconds: readout.elapsedMilliseconds,
                    durationMilliseconds: domain.durationMilliseconds
                )
                var crosshair = Path()
                crosshair.move(to: CGPoint(x: x, y: rect.minY))
                crosshair.addLine(to: CGPoint(x: x, y: rect.maxY))
                context.stroke(
                    crosshair,
                    with: .color(Color.secondary.opacity(0.7)),
                    lineWidth: 1
                )
                let y = layout.y(depth: readout.depth, maxDepth: domain.maxDepth)
                let dotRect = CGRect(x: x - 3.5, y: y - 3.5, width: 7, height: 7)
                context.fill(Path(ellipseIn: dotRect), with: .color(.blue))
            }
        }
    }
}

// MARK: - Pressure chart

private struct DivePressureProfileChart: View {
    let presentation: DiveProfilePresentation
    let unitSystem: UnitSystem

    var body: some View {
        GeometryReader { proxy in
            let layout = ProfileChartLayout.standard.resized(to: proxy.size)
            let domain = presentation.chartDomain
            let maxIntervals = proxy.size.width < 420 ? 3 : 4
            let timeTicks = presentation.timeAxisTicks(maxIntervals: maxIntervals)
            let pressureTicks = presentation.pressureAxisTicks(unitSystem: unitSystem)
            let range = presentation.pressure.pressureRange
            ZStack(alignment: .topLeading) {
                DivePressureProfileCanvas(
                    presentation: presentation,
                    layout: layout
                )
                .frame(width: proxy.size.width, height: proxy.size.height)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(DiveProfileChartView.pressureChartAccessibilityLabel)
                .accessibilityIdentifier("pressure-profile-plot")

                ForEach(pressureTicks) { tick in
                    Text(tick.label)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .fixedSize()
                        .position(
                            x: layout.leadingGutter / 2 - 2,
                            y: layout.y(pressure: tick.pressure, range: range)
                        )
                        .accessibilityLabel(tick.label)
                }

                ForEach(timeTicks) { tick in
                    Text(tick.label)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .fixedSize()
                        .position(
                            x: layout.x(
                                elapsedMilliseconds: tick.elapsedMilliseconds,
                                durationMilliseconds: domain?.durationMilliseconds ?? 0
                            ),
                            y: layout.plotRect.maxY + layout.timeAxisHeight / 2
                        )
                        .accessibilityLabel(tick.label)
                }
            }
        }
        .frame(height: 132)
    }
}

private struct DivePressureProfileCanvas: View {
    let presentation: DiveProfilePresentation
    let layout: ProfileChartLayout

    var body: some View {
        Canvas { context, _ in
            guard let domain = presentation.chartDomain else { return }
            let rect = layout.plotRect
            let range = presentation.pressure.pressureRange

            var axes = Path()
            axes.move(to: CGPoint(x: rect.minX, y: rect.minY))
            axes.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
            axes.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            context.stroke(
                axes,
                with: .color(Color.secondary.opacity(0.25)),
                lineWidth: 1
            )

            func x(_ timeMilliseconds: Int64) -> CGFloat {
                layout.x(
                    elapsedMilliseconds: timeMilliseconds - domain.startMilliseconds,
                    durationMilliseconds: domain.durationMilliseconds
                )
            }

            // Shade Pressure gaps so the break is visible as well as unreported.
            for gap in presentation.pressure.gaps {
                let startX = x(gap.startMilliseconds ?? domain.startMilliseconds)
                let endX = x(gap.endMilliseconds ?? domain.endMilliseconds)
                let left = min(startX, endX)
                let width = max(abs(endX - startX), 3)
                let gapRect = CGRect(x: left, y: rect.minY, width: width, height: rect.height)
                context.fill(Path(gapRect), with: .color(Color.orange.opacity(0.18)))
            }

            // Draw each contiguous segment separately: no path ever bridges a gap.
            for segment in presentation.pressure.segments {
                guard !segment.isEmpty else { continue }
                if segment.count == 1 {
                    let point = segment[0]
                    let center = CGPoint(
                        x: x(point.timeMilliseconds),
                        y: layout.y(pressure: point.pressure, range: range)
                    )
                    let dot = CGRect(x: center.x - 2.5, y: center.y - 2.5, width: 5, height: 5)
                    context.fill(Path(ellipseIn: dot), with: .color(.blue))
                    continue
                }
                var path = Path()
                let first = segment[0]
                path.move(
                    to: CGPoint(
                        x: x(first.timeMilliseconds),
                        y: layout.y(pressure: first.pressure, range: range)
                    )
                )
                for point in segment.dropFirst() {
                    path.addLine(
                        to: CGPoint(
                            x: x(point.timeMilliseconds),
                            y: layout.y(pressure: point.pressure, range: range)
                        )
                    )
                }
                context.stroke(path, with: .color(.blue), lineWidth: 2)
            }
        }
    }
}
