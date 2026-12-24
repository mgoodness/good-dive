import SwiftUI
import GoodDiveDomain

/// Depth profile and gas-supply pressure chart with Pressure gaps drawn as breaks
/// and reasoned in a list; readings are never interpolated across a gap.
struct DiveProfileChartView: View {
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
                    DiveDepthProfileCanvas(presentation: presentation)
                        .frame(height: 140)
                        .accessibilityLabel("Depth profile over time")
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
                    DivePressureProfileCanvas(presentation: presentation)
                        .frame(height: 100)
                        .accessibilityLabel("Gas supply pressure profile; gaps are never interpolated")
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

private struct DiveDepthProfileCanvas: View {
    let presentation: DiveProfilePresentation

    var body: some View {
        Canvas { context, size in
            let points = presentation.depthPoints
            guard let firstTime = points.first?.timeMilliseconds,
                  let lastTime = points.last?.timeMilliseconds
            else {
                return
            }
            let span = max(Double(lastTime - firstTime), 1)
            let maxDepth = max(
                Double(points.map { $0.depth.millimetres }.max() ?? 1),
                1
            )
            let topInset: CGFloat = 8
            let bottomInset: CGFloat = 8
            let usableHeight = max(size.height - topInset - bottomInset, 1)

            func mapPoint(_ sample: ProfileDepthPoint) -> CGPoint {
                let x = CGFloat(Double(sample.timeMilliseconds - firstTime) / span) * size.width
                let y = topInset
                    + CGFloat(Double(sample.depth.millimetres) / maxDepth) * usableHeight
                return CGPoint(x: x, y: y)
            }

            // Surface line.
            var surface = Path()
            surface.move(to: CGPoint(x: 0, y: topInset))
            surface.addLine(to: CGPoint(x: size.width, y: topInset))
            context.stroke(
                surface,
                with: .color(Color.secondary.opacity(0.25)),
                style: StrokeStyle(lineWidth: 1, dash: [3, 3])
            )

            guard points.count > 1 else {
                if let only = points.first {
                    let center = mapPoint(only)
                    let rect = CGRect(x: center.x - 2.5, y: center.y - 2.5, width: 5, height: 5)
                    context.fill(Path(ellipseIn: rect), with: .color(.blue))
                }
                return
            }

            var fill = Path()
            fill.move(to: CGPoint(x: 0, y: topInset))
            for sample in points {
                fill.addLine(to: mapPoint(sample))
            }
            fill.addLine(to: CGPoint(x: size.width, y: topInset))
            fill.closeSubpath()
            context.fill(fill, with: .color(Color.blue.opacity(0.12)))

            var line = Path()
            line.move(to: mapPoint(points[0]))
            for sample in points.dropFirst() {
                line.addLine(to: mapPoint(sample))
            }
            context.stroke(line, with: .color(.blue), lineWidth: 2)
        }
    }
}

private struct DivePressureProfileCanvas: View {
    let presentation: DiveProfilePresentation

    var body: some View {
        Canvas { context, size in
            let allPoints = presentation.pressure.segments.flatMap { $0 }
            let times = presentation.depthPoints.map(\.timeMilliseconds)
            let minTime = times.first ?? allPoints.first?.timeMilliseconds ?? 0
            let maxTime = times.last ?? allPoints.last?.timeMilliseconds ?? 1
            let timeSpan = max(Double(maxTime - minTime), 1)
            let pressures = allPoints.map { Double($0.pressure.millibars) }
            let minPressure = pressures.min() ?? 0
            let maxPressure = pressures.max() ?? 1
            let pressureSpan = max(maxPressure - minPressure, 1)
            let topInset: CGFloat = 8
            let bottomInset: CGFloat = 8
            let usableHeight = max(size.height - topInset - bottomInset, 1)

            func x(_ time: Int64) -> CGFloat {
                let ratio = Double(time - minTime) / timeSpan
                return CGFloat(min(max(ratio, 0), 1)) * size.width
            }

            func y(_ pressure: Pressure) -> CGFloat {
                let value = Double(pressure.millibars)
                let ratio = (value - minPressure) / pressureSpan
                return topInset + CGFloat(1 - ratio) * usableHeight
            }

            // Shade Pressure gaps so the break is visible as well as unreported.
            for gap in presentation.pressure.gaps {
                let startX = x(gap.startMilliseconds ?? minTime)
                let endX = x(gap.endMilliseconds ?? maxTime)
                let left = min(startX, endX)
                let width = max(abs(endX - startX), 3)
                let rect = CGRect(x: left, y: 0, width: width, height: size.height)
                context.fill(Path(rect), with: .color(Color.orange.opacity(0.18)))
            }

            // Draw each contiguous segment separately: no path ever bridges a gap.
            for segment in presentation.pressure.segments {
                guard !segment.isEmpty else { continue }
                if segment.count == 1 {
                    let point = segment[0]
                    let center = CGPoint(
                        x: x(point.timeMilliseconds),
                        y: y(point.pressure)
                    )
                    let rect = CGRect(x: center.x - 2.5, y: center.y - 2.5, width: 5, height: 5)
                    context.fill(Path(ellipseIn: rect), with: .color(.blue))
                    continue
                }
                var path = Path()
                let first = segment[0]
                path.move(to: CGPoint(x: x(first.timeMilliseconds), y: y(first.pressure)))
                for point in segment.dropFirst() {
                    path.addLine(to: CGPoint(x: x(point.timeMilliseconds), y: y(point.pressure)))
                }
                context.stroke(path, with: .color(.blue), lineWidth: 2)
            }
        }
    }
}
