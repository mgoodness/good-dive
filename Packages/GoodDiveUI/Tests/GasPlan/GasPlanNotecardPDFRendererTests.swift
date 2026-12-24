import CoreGraphics
import Foundation
import Testing
import GoodDiveDomain
@testable import GoodDiveUI

@Suite("Gas plan notecard PDF renderer")
struct GasPlanNotecardPDFRendererTests {
    private func tables(_ count: Int, unitSystem: UnitSystem = .metric) -> [PlanningTable] {
        let options = GasPlanCylinderCatalog.options(for: unitSystem)
        return options.prefix(count).map { option in
            PlanningTableGenerator.generate(
                cylinderSet: option.cylinderSet,
                unitSystem: unitSystem,
                label: option.name
            )
        }
    }

    @Test("an empty selection renders no PDF data")
    func emptyDocument() {
        let document = GasPlanNotecardDocument(tables: [])
        #expect(GasPlanNotecardPDFRenderer.data(for: document) == nil)
    }

    @Test("four selected cylinder sets render two US Letter portrait pages")
    func fourCardsTwoPages() throws {
        let document = GasPlanNotecardDocument(tables: tables(4))
        let data = try #require(GasPlanNotecardPDFRenderer.data(for: document))

        #expect(data.starts(with: Array("%PDF".utf8)))
        let provider = try #require(CGDataProvider(data: data as CFData))
        let pdf = try #require(CGPDFDocument(provider))
        #expect(pdf.numberOfPages == 2)

        for index in 1...2 {
            let page = try #require(pdf.page(at: index))
            #expect(page.getBoxRect(.mediaBox) == CGRect(x: 0, y: 0, width: 612, height: 792))
            #expect(page.rotationAngle == 0)
        }
    }

    @Test("one card renders one page and draws ink only inside a card slot, leaving margins blank")
    func singleCardPageAndInkBounds() throws {
        let document = GasPlanNotecardDocument(tables: tables(1))
        let data = try #require(GasPlanNotecardPDFRenderer.data(for: document))
        let provider = try #require(CGDataProvider(data: data as CFData))
        let pdf = try #require(CGPDFDocument(provider))
        #expect(pdf.numberOfPages == 1)

        let layout = Avery5388Layout.standard
        let width = Int(layout.pageSize.width)
        let height = Int(layout.pageSize.height)
        let bytesPerRow = width * 4
        var pixels = [UInt8](repeating: 255, count: bytesPerRow * height)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let context = try #require(
            CGContext(
                data: &pixels,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: bytesPerRow,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        )
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        GasPlanNotecardPDFRenderer.drawPage(cards: document.cards, in: context, layout: layout)

        var darkCount = 0
        var minX = width
        var maxX = -1
        var minY = height
        var maxY = -1
        for y in 0..<height {
            for x in 0..<width {
                let offset = y * bytesPerRow + x * 4
                let red = Int(pixels[offset])
                let green = Int(pixels[offset + 1])
                let blue = Int(pixels[offset + 2])
                if red < 220 || green < 220 || blue < 220 {
                    darkCount += 1
                    minX = min(minX, x)
                    maxX = max(maxX, x)
                    minY = min(minY, y)
                    maxY = max(maxY, y)
                }
            }
        }

        #expect(darkCount > 500)
        // Ink stays horizontally within the 1.75" left/right margins' card column.
        #expect(minX >= 126)
        #expect(maxX <= 486)
        // One card occupies the first slot at the top (or the bottom in a
        // flipped bitmap); either way it never spills into the 1" page margins.
        let inTopSlot = minY >= 72 && maxY <= 288
        let inBottomSlot = minY >= 504 && maxY <= 720
        #expect(inTopSlot || inBottomSlot)
    }
}
