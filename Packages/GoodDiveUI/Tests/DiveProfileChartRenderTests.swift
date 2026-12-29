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
                #expect(abs(hosting.fittingSize.width - width) < 1)
                #expect(abs(hosting.fittingSize.height - 460) < 1)

                let layout = ProfileChartLayout.standard.resized(to: CGSize(width: width, height: 460))
                #expect(layout.plotRect.minX >= 0)
                #expect(layout.plotRect.minY >= 0)
                #expect(layout.plotRect.maxX <= width)
                #expect(layout.plotRect.maxY <= 460)
                #expect(layout.plotRect.width > 0)
                #expect(layout.plotRect.height > 0)
            }

            // iPad mini portrait keeps four time intervals; a narrow width drops to
            // three, so its time ticks are sparser while depth ticks stay present.
            #expect(ProfileChartLayout.maxTimeTickIntervals(forWidth: 744) == 4)
            #expect(ProfileChartLayout.maxTimeTickIntervals(forWidth: 320) == 3)
            let wideText = renderedPDFText(
                DiveProfileChartView(presentation: presentation, unitSystem: .metric)
                    .frame(width: 744, height: 460),
                size: CGSize(width: 744, height: 460)
            )
            #expect(wideText.contains("0:20"))
            #expect(wideText.contains("1:20"))

            let narrowText = renderedPDFText(
                DiveProfileChartView(presentation: presentation, unitSystem: .metric)
                    .frame(width: 320, height: 460),
                size: CGSize(width: 320, height: 460)
            )
            #expect(narrowText.contains("0:30"))
            #expect(narrowText.contains("1:00"))
            #expect(!narrowText.contains("0:20"))
            #expect(!narrowText.contains("1:20"))
            #expect(narrowText.contains("0 m"))
            #expect(narrowText.contains("15 m"))
        }

        @Test("Chart exposes accessible axis labels and VoiceOver pointer readout text")
        func accessibilityLabelsAndReadout() throws {
            let presentation = profile()
            #expect(DiveProfileChartView.depthChartAccessibilityLabel == "Depth profile over time")
            #expect(
                DiveProfileChartView.pressureChartAccessibilityLabel
                    == "Gas supply pressure profile; gaps are never interpolated"
            )
            #expect(DiveProfileChartView.pointerReadoutAccessibilityLabel == "Depth under pointer")

            let depthLabels = presentation.depthAxisTicks(unitSystem: .metric).map(\.label)
            let timeLabels = presentation.timeAxisTicks().map(\.label)
            let pressureLabels = presentation.pressureAxisTicks(unitSystem: .metric).map(\.label)
            #expect(depthLabels == ["0 m", "5 m", "10 m", "15 m"])
            #expect(timeLabels == ["0:00", "0:20", "0:40", "1:00", "1:20"])
            #expect(
                pressureLabels
                    == ["175 bar", "180 bar", "185 bar", "190 bar", "195 bar", "200 bar"]
            )

            let text = renderedPDFText(
                DiveProfileChartView(presentation: presentation, unitSystem: .metric)
                    .frame(width: 600, height: 460),
                size: CGSize(width: 600, height: 460)
            )
            for label in depthLabels + timeLabels + pressureLabels {
                #expect(text.contains(label))
            }

            let readout = try #require(presentation.readout(atElapsedMilliseconds: 20_000))
            #expect(readout.accessibleText(in: .metric) == "Time 0:20, Depth 10 m, Pressure 190 bar")
            #expect(
                readout.accessibleText(in: .imperial) == "Time 0:20, Depth 33 ft, Pressure 2756 psi"
            )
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
            #expect(!text.contains("Gas supply pressure"))
            #expect(!text.contains("Pressure gaps"))
        }
    }
#endif
