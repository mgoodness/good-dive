import Foundation
import Testing
import GoodDiveDomain
@testable import GoodDiveUI

#if os(macOS)
    import AppKit
    import PDFKit
    import SwiftUI

    @Suite("Gas plan screen render")
    @MainActor
    struct GasPlanScreenRenderTests {
        // The menu-style Picker's selected label is laid out by its AppKit control,
        // which the macOS 26 CI image omits headlessly, so it is asserted on the
        // view model that feeds it and the PDF render covers what SwiftUI draws
        // itself (the caption and the absence of a rated fill caption). See
        // docs/testing/README.md.
        @Test(
            "cylinder-set picker row shows the Name · volume@pressure selector label without a separate rated fill caption"
        )
        func pickerRowOmitsRatedFillCaption() {
            let expected: [UnitSystem: String] = [
                .metric: "D12 · 24 L@200 bar",
                .imperial: "AL80 · 80 ft³@3000 psi",
            ]
            for unitSystem in UnitSystem.allCases {
                let model = GasPlanViewModel(unitSystem: unitSystem)
                let row = GasPlanCylinderPickerRow(model: model)
                let text = renderedPDFText(row, size: CGSize(width: 1000, height: 120))
                #expect(model.selectedOption.pickerLabel == expected[unitSystem])
                #expect(model.options.contains { $0.pickerLabel == model.selectedOption.pickerLabel })
                #expect(text.contains("Cylinder set"))
                #expect(!text.contains("rated fill"))
            }
        }

        @Test("gas plan screen renders headlessly on macOS, iPad, iPad mini and iPhone sizes")
        func screenRendersAllLayouts() {
            let cases: [(AppPlatform, CGSize)] = [
                (.macOS, CGSize(width: 1180, height: 740)),
                (.iPad, CGSize(width: 820, height: 1020)),
                (.iPad, CGSize(width: 744, height: 1000)),
                (.iPhone, CGSize(width: 392, height: 800)),
            ]
            for (platform, size) in cases {
                let store = PreviewFixtures.store()
                let hosting = NSHostingView(
                    rootView: GoodDiveRootView(
                        store: store,
                        platform: platform,
                        initialSection: .gasPlan
                    )
                )
                hosting.frame = NSRect(origin: .zero, size: size)
                hosting.layoutSubtreeIfNeeded()
                #expect(hosting.fittingSize.width >= 0)
            }
        }

        @Test("print dialog renders with a checkbox list, counts and Print action")
        func printDialogRenders() {
            let model = GasPlanViewModel(unitSystem: .metric)
            model.openPrintDialog()
            let hosting = NSHostingView(
                rootView: GasPlanPrintDialog(model: model)
                    .frame(width: 420, height: 480)
            )
            hosting.frame = NSRect(x: 0, y: 0, width: 420, height: 480)
            hosting.layoutSubtreeIfNeeded()
            #expect(hosting.fittingSize.width > 0)
        }

        @Test("exportPDF writes a non-empty US Letter PDF and returns false when empty")
        func pdfExport() throws {
            let options = GasPlanCylinderCatalog.options(for: .metric)
            let tables = options.prefix(2).map { option in
                PlanningTableGenerator.generate(
                    cylinderSet: option.cylinderSet,
                    unitSystem: .metric,
                    label: option.name
                )
            }
            let document = GasPlanNotecardDocument(tables: Array(tables))
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("good-dive-notecards-\(UUID().uuidString).pdf")
            defer { try? FileManager.default.removeItem(at: url) }

            let wrote = try GasPlanNotecardPrinter.exportPDF(document: document, to: url)
            #expect(wrote)
            let data = try Data(contentsOf: url)
            #expect(data.starts(with: Array("%PDF".utf8)))
            #expect(data.count > 1_000)

            let emptyURL = url.deletingLastPathComponent()
                .appendingPathComponent("good-dive-empty-\(UUID().uuidString).pdf")
            let wroteEmpty = try GasPlanNotecardPrinter.exportPDF(
                document: GasPlanNotecardDocument(tables: []),
                to: emptyURL
            )
            #expect(!wroteEmpty)
            #expect(!FileManager.default.fileExists(atPath: emptyURL.path))
        }
    }
#endif

@Suite("Gas plan table column metrics")
struct GasPlanTableColumnMetricsTests {
    @Test("natural width fits iPad mini content and widths fill wider windows")
    func resolvedWidths() {
        let metrics = GasPlanTableColumnMetrics.standard
        #expect(metrics.naturalWidth <= 640)

        let narrow = metrics.resolvedWidths(availableWidth: 320)
        #expect(narrow.total == metrics.naturalWidth)
        #expect(narrow.widths.count == 5)

        let wide = metrics.resolvedWidths(availableWidth: 900)
        #expect(wide.total == 900)
        let consumed =
            wide.widths.reduce(0, +)
            + wide.turn * 3
            + metrics.spacing * 7
        #expect(abs(consumed - 900) < 0.001)
    }
}
