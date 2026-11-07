import ImportKit
// SPDX-License-Identifier: EPL-1.0
// PP0.90.0 TradeRepublicPDFExtractor.addAdvanceTaxTransaction, charged variants only.
import Foundation
import PortfolioCore

func appendTradeRepublicAdvanceTax(_ text: String, context: ImportContext, result: inout ImportPreview) throws {
    let positions = regexMatches(text, "^(.+) ([0-9.,]+) (?:Stk\\.|St.ck)\\n(?:(.+)\\n)?(?:ISIN: )?([A-Z]{2}[A-Z0-9]{9}[0-9])$", options: .anchorsMatchLines)
    guard positions.count == 1 else { throw PortfolioIOError.invalid("Trade Republic: Vorabpauschale benötigt genau ein Wertpapier") }
    let position = positions[0]
    guard try pdfISIN(text) == position[4] else { throw PortfolioIOError.invalid("Trade Republic: Vorabpauschale enthält widersprüchliche Wertpapierkennung") }
    let bookings = regexMatches(text, "^\\S+ (\(pdfDay)) (-[0-9.,]+) ([A-Z]{3})$", options: .anchorsMatchLines)
    guard bookings.count == 1 else { throw trError("Die Vorabpauschale weist keine eindeutige Kontobelastung aus. Prüfe im Kontoauszug, ob und in welcher Höhe Steuer abgebucht wurde.") }
    let booking = bookings[0], currency = try importCurrency(booking[3])
    func amount(_ raw: String) throws -> Decimal {
        let locale = regexFirst(raw, "^-?[0-9]+\\.[0-9]{2}$") != nil ? "en" : "de"
        return abs(decimalValue(try importNumber(raw, locale: locale, precision: 2)))
    }
    let net = try amount(booking[2])
    let taxes = regexMatches(text, "^(Kapitalertrags?steuer|Solidarit.tszuschlag|Kirchensteuer) (-[0-9.,]+) ([A-Z]{3})$", options: .anchorsMatchLines)
    guard net > 0, !taxes.isEmpty, Set(taxes.map { $0[1] }).count == taxes.count,
          taxes.allSatisfy({ $0[3] == currency }), try taxes.reduce(Decimal.zero, { $0 + (try amount($1[2])) }) == net else { throw PortfolioIOError.invalid("Trade Republic: Vorabpauschalensteuer stimmt nicht mit Belastung überein") }
    let totals = regexMatches(text, "^(?:GESAMT )?(-[0-9.,]+) ([A-Z]{3})$", options: .anchorsMatchLines)
    guard totals.count == 1, totals[0][2] == currency, try amount(totals[0][1]) == net else { throw PortfolioIOError.invalid("Trade Republic: Vorabpauschalensumme fehlt oder widerspricht Belastung") }
    let name = [position[1], position[3]].filter { !$0.isEmpty }.joined(separator: " ")
    let security = try importSecurity(&result, context, name: name, isin: position[4], currency: context.baseCurrency)
    let note = regexFirst(text, "^Steuerpflichtige (Vorabpauschale [0-9.,]+ [A-Z]{3})$", options: .anchorsMatchLines)?[1]
    try appendImportTransaction(&result, context, type: "TAXES", date: try importDate(booking[1]), amount: decimalString(net), currency: currency, shares: try importNumber(position[2], locale: "de"), securityID: security.id, note: note)
}
