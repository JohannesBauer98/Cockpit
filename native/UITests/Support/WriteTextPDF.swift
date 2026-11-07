@testable import VermoegenApp
import CoreGraphics
import CoreText
import Foundation
import PortfolioCore
import PortfolioIO
import PortfolioMarketData
import PortfolioPersistence

func writeTextPDF(_ text: String, to url: URL) throws {
  var mediaBox = CGRect(x: 0, y: 0, width: 1400, height: 900)
  guard let consumer = CGDataConsumer(url: url as CFURL),
    let context = CGContext(consumer: consumer, mediaBox: &mediaBox, nil)
  else { throw CheckFailure(description: "Could not create the PDF test fixture") }
  let font = CTFontCreateWithName("Menlo" as CFString, 10, nil)
  let fontKey = NSAttributedString.Key(kCTFontAttributeName as String)
  let lines = text.components(separatedBy: .newlines)
  for start in stride(from: 0, to: lines.count, by: 28) {
    context.beginPDFPage(nil)
    for (offset, line) in lines[start..<min(start + 28, lines.count)].enumerated() {
      context.textPosition = CGPoint(x: 30, y: 840 - offset * 15)
      CTLineDraw(
        CTLineCreateWithAttributedString(
          NSAttributedString(string: line, attributes: [fontKey: font])),
        context)
    }
    context.endPDFPage()
  }
  context.closePDF()
}
