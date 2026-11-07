import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Position grammar for nominal amounts and percentage quotes based on BaaderBankPDFExtractor in PP 0.90.0.
import Foundation

func baaderPosition(_ text: String) throws -> (shares: String, name: String, currency: String) {
    if let stock = regexFirst(text, "^STK\\s+(\(pdfNumber))\\s+(.+?)\\s+([A-Z]{3})\\s+\(pdfNumber)(?:\\s+p\\.(?:STK|Ant\\.))?\\s*$", options: .anchorsMatchLines) {
        return (try importNumber(stock[1], locale: "de"), stock[2], try importCurrency(stock[3]))
    }
    let block = try pdfMatch(text, "^Nominale ISIN: [A-Z]{2}[A-Z0-9]{9}[0-9] WKN: [A-Z0-9]{6}[^\\n]*\\n([A-Z]{3})\\s+(\(pdfNumber))\\s+([^\\n]+)\\n([^\\n]+)", "Nominalposition")
    let name: String
    if regexFirst(block[3], "^\(pdfNumber) % \(pdfNumber)(?: %)?\\s*$") != nil { name = block[4].trimmingCharacters(in: .whitespaces) }
    else if let named = regexFirst(block[3], "^(.+?) \(pdfNumber) %\\s*$") { name = named[1] }
    else { throw PortfolioIOError.invalid("Prozentnotierung nicht eindeutig erkannt") }
    return (decimalString(decimalValue(try importNumber(block[2], locale: "de")) / 100), name, try importCurrency(block[1]))
}
