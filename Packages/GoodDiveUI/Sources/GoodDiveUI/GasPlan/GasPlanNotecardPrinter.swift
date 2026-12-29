import CoreGraphics
import Foundation
import GoodDiveDomain

#if os(macOS)
    import AppKit
#elseif os(iOS)
    import UIKit
#endif

/// Platform printing and PDF export for Avery 5388 notecards, built on the
/// shared `GasPlanNotecardPDFRenderer` page layout.
enum GasPlanNotecardPrinter {
    /// Exports the notecard document as a US Letter PDF (works on macOS, iOS
    /// and in tests). Returns false when there are no cards to export.
    @discardableResult
    static func exportPDF(
        document: GasPlanNotecardDocument,
        to url: URL,
        layout: Avery5388Layout = .standard
    ) throws -> Bool {
        guard let data = GasPlanNotecardPDFRenderer.data(for: document, layout: layout) else {
            return false
        }
        try data.write(to: url, options: .atomic)
        return true
    }

    /// Shows the platform print flow: macOS print panel / PDF, or iOS
    /// AirPrint via `UIPrintInteractionController`.
    @MainActor
    static func printNotecards(
        _ document: GasPlanNotecardDocument,
        layout: Avery5388Layout = .standard
    ) {
        guard document.cardCount > 0 else { return }
        #if os(macOS)
            printMacOS(document, layout: layout)
        #elseif os(iOS)
            printIOS(document, layout: layout)
        #endif
    }

    #if os(macOS)
        @MainActor
        private static func printMacOS(
            _ document: GasPlanNotecardDocument,
            layout: Avery5388Layout
        ) {
            let pageCount = document.pages.count
            guard pageCount > 0 else { return }
            let printView = GasPlanNotecardPrintView(
                pages: document.pages,
                layout: layout,
                frame: CGRect(origin: .zero, size: layout.pageSize)
            )
            let info = NSPrintInfo()
            info.paperSize = layout.pageSize
            info.orientation = .portrait
            info.topMargin = 0
            info.bottomMargin = 0
            info.leftMargin = 0
            info.rightMargin = 0
            info.scalingFactor = layout.scale
            info.isHorizontallyCentered = false
            info.isVerticallyCentered = false
            info.horizontalPagination = .fit
            info.verticalPagination = .fit

            let operation = NSPrintOperation(view: printView, printInfo: info)
            operation.showsPrintPanel = true
            operation.showsProgressPanel = true
            operation.run()
        }
    #elseif os(iOS)
        @MainActor
        private static func printIOS(
            _ document: GasPlanNotecardDocument,
            layout: Avery5388Layout
        ) {
            guard let data = GasPlanNotecardPDFRenderer.data(for: document, layout: layout),
                UIPrintInteractionController.canPrint(data)
            else {
                return
            }
            let controller = UIPrintInteractionController.shared
            let info = UIPrintInfo(dictionary: nil)
            info.outputType = .general
            info.jobName = "Good Dive notecards"
            info.orientation = .portrait
            controller.printInfo = info
            controller.printingItem = data
            controller.present(animated: true, completionHandler: nil)
        }
    #endif
}

#if os(macOS)
    /// Manual-pagination print view: each page is one Avery 5388 US Letter sheet
    /// drawn at 100% scale by the shared CoreGraphics renderer.
    @MainActor
    private final class GasPlanNotecardPrintView: NSView {
        private let pages: [[GasPlanNotecardCard]]
        private let layout: Avery5388Layout
        private var pendingPageNumber = 1

        init(pages: [[GasPlanNotecardCard]], layout: Avery5388Layout, frame: CGRect) {
            self.pages = pages
            self.layout = layout
            super.init(frame: frame)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) {
            fatalError("init(coder:) is not supported")
        }

        override func knowsPageRange(_ range: NSRangePointer) -> Bool {
            range.pointee = NSRange(location: 1, length: pages.count)
            return true
        }

        override func rectForPage(_ page: Int) -> NSRect {
            pendingPageNumber = page
            return NSRect(origin: .zero, size: layout.pageSize)
        }

        override func draw(_ dirtyRect: NSRect) {
            guard let context = NSGraphicsContext.current?.cgContext else { return }
            let index = max(0, min(pendingPageNumber - 1, pages.count - 1))
            context.saveGState()
            context.clip(to: bounds)
            GasPlanNotecardPDFRenderer.drawPage(
                cards: pages[index],
                in: context,
                layout: layout
            )
            context.restoreGState()
        }
    }
#endif
