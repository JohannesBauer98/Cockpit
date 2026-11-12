import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Subscriptions with a separate subscription right based on BaaderBankPDFExtractor in PP 0.90.0.
import Foundation
import PortfolioCore

func appendBaaderSubscription(_ text: String, context: ImportContext, result: inout ImportPreview) throws {
    let target = regexMatches(text, "^Nominale ISIN: ([A-Z]{2}[A-Z0-9]{9}[0-9]) WKN: ([A-Z0-9]{6}) Bezugspreis\\s*\\nSTK (\(pdfNumber)) (.+?) ([A-Z]{3}) (\(pdfNumber)) p\\.STK\\s*\\n([^\\n]+)", options: .anchorsMatchLines)
    guard target.count == 1 else { throw PortfolioIOError.invalid("Zeichnung benötigt genau ein Bezugspapier") }
    let row = target[0], shares = try importNumber(row[3], locale: "de"), currency = try importCurrency(row[5])
    let gross = try pdfAmount(pdfMatch(text, "^Bruttobetrag \(currency) (\(pdfNumber))$", "Zeichnungsbetrag")[1])
    let net = try pdfMatch(text, "^Zu Lasten Konto .* Valuta: (\(pdfDay)) ([A-Z]{3}) (\(pdfNumber))$", "Kontobelastung")
    guard net[2] == currency, try pdfAmount(net[3]) == gross,
          rounded(decimalValue(shares) * decimalValue(try importNumber(row[6], locale: "de"))) == decimalValue(gross) else { throw PortfolioIOError.invalid("Bezugspreis/Stückzahl und Kontobelastung widersprechen sich") }
    let security = try importSecurity(&result, context, name: row[4] + " " + row[7], isin: row[1], wkn: row[2], currency: currency)
    try appendImportTransaction(&result, context, type: "BUY", date: importDate(net[1]), amount: gross, currency: currency, shares: shares, securityID: security.id, note: "Baader Bank · Zeichnung")
}
