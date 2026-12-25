#if os(macOS)
import AppKit
import SwiftUI
import Testing
import GoodDiveDomain
@testable import GoodDiveUI

@Suite("Dive profile chart render")
@MainActor
struct DiveProfileChartRenderTests {
    private func profile() -> DiveProfilePresentation {
        let samples: [DiveSample] = [
            diveUITestSample(0, depthMetres: 0, pressure: 200),
            diveUITestSample(20, depthMetres: 10, pressure: 190),
            diveUITestSample(40, depthMetres: 15, pressure: 180),
            diveUITestSample(60, depthMetres: 10, pressure: 175),
            diveUITestSample(80, depthMetres: 0, pressure: 170),
            diveUITestSample(100, depthMetres: 0, pressure: 165),
        ]
        return DiveProfilePresentation.build(samples: samples, storedGaps: [])
    }

    @Test("Depth and pressure charts draw labelled axes in the display unit system")
    func axesRenderMetricAndImperial() {
        let presentation = profile()
        let size = CGSize(width: 600, height: 460)

        let metricText = renderedPDFText(
            DiveProfileChartView(presentation: presentation, unitSystem: .metric)
                .frame(width: size.width, height: size.height),
            size: size
        )
        #expect(metricText.contains("0 m"))
        #expect(metricText.contains("5 m"))
        #expect(metricText.contains("10 m"))
        #expect(metricText.contains("15 m"))
        #expect(metricText.contains("0:00"))
        #expect(metricText.contains("0:20"))
        #expect(metricText.contains("0:40"))
        #expect(metricText.contains("1:00"))
        #expect(metricText.contains("1:20"))
        #expect(metricText.contains("175 bar"))
        #expect(metricText.contains("200 bar"))
        #expect(metricText.contains(DiveProfileChartView.pointerHint))

        let imperialText = renderedPDFText(
            DiveProfileChartView(presentation: presentation, unitSystem: .imperial)
                .frame(width: size.width, height: size.height),
            size: size
        )
        #expect(imperialText.contains("0 ft"))
        #expect(imperialText.contains("20 ft"))
        #expect(imperialText.contains("40 ft"))
        #expect(!imperialText.contains("15 m"))
        #expect(imperialText.contains(" psi"))
    }

    @Test("Chart axes and labels fit iPad mini and narrow widths")
    func axesRenderAtSmallWidths() {
        let presentation = profile()
        for width in [744.0, 320.0] {
            let size = CGSize(width: width, height: 460)
            let chart = DiveProfileChartView(presentation: presentation, unitSystem: .metric)
            let text = renderedPDFText(chart.frame(width: width, height: 460), size: size)
            #expect(text.contains("0 m"))
            #expect(text.contains("15 m"))
            #expect(text.contains("0:00"))

            let hosting = NSHostingView(
                rootView: chart.frame(width: width, height: 460)
            )
            hosting.frame = NSRect(x: 0, y: 0, width: width, height: 460)
            hosting.layoutSubtreeIfNeeded()
            #expect(hosting.fittingSize.width >= 0)
        }
    }

    @Test("Empty profile stays on the empty-state message and a dive without pressure still shows depth axes")
    func emptyAndNoPressureStates() {
        let empty = DiveProfilePresentation.build(samples: [], storedGaps: [])
        let emptyText = renderedPDFText(
            DiveProfileChartView(presentation: empty, unitSystem: .metric)
                .frame(width: 600, height: 300),
            size: CGSize(width: 600, height: 300)
        )
        #expect(emptyText.contains("No profile samples"))

        let samples: [DiveSample] = [
            diveUITestSample(0, depthMetres: 0),
            diveUITestSample(20, depthMetres: 10),
            diveUITestSample(40, depthMetres: 0),
        ]
        let profile = DiveProfilePresentation.build(samples: samples, storedGaps: [])
        let text = renderedPDFText(
            DiveProfileChartView(presentation: profile, unitSystem: .metric)
                .frame(width: 600, height: 300),
            size: CGSize(width: 600, height: 300)
        )
        #expect(text.contains("0 m"))
        #expect(text.contains("10 m"))
        #expect(text.contains("No gas supply pressure readings"))
        #expect(!text.contains("Gas supply pressure profile"))
    }
}
#endif
