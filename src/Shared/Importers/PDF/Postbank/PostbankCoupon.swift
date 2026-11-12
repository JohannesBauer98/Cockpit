import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Coupon layouts and tax semantics: PP 0.90.0 PostbankPDFExtractor.addDividendeTransaction.
import Foundation
import PortfolioCore

func appendPostbankCoupon(_ text: String, context: ImportContext, result: inout ImportPreview) throws {
    func one(_ pattern: String, _ label: String) throws -> [String] {
        let rows = regexMatches(text, pattern, options: .anchorsMatchLines)
        guard rows.count == 1 else { throw PortfolioIOError.invalid("Postbank-Kupon: \(label) nicht eindeutig") }; return rows[0]
    }
    _ = try one("^Kupongutschrift$", "Einzelabrechnung")
    let position = try one("^Nominal W.hrung WKN ISIN\n(\(pdfNumber)) ([A-Z]{3}) ([A-Z0-9]{6}) ([A-Z]{2}[A-Z0-9]{9}[0-9])\n([^\n]+)$", "Nominalposition")
    let shares = decimalString(decimalValue(try importNumber(position[1], locale: "de")) / 100), securityCurrency = try importCurrency(position[2])
    let payment = try one("^Gutschrift mit Wert (\(pdfDay)) (\(pdfNumber)) ([A-Z]{3})$", "Gutschrift")
    let date = try importDate(payment[1]), amount = try pdfAmount(payment[2]), currency = try importCurrency(payment[3])
    let wire = try one("^Wir .berweisen den Betrag von (\(pdfNumber)) ([A-Z]{3}) auf Ihr Konto .+$", "Überweisung")
    guard try pdfAmount(wire[1]) == amount, wire[2] == currency else { throw PortfolioIOError.invalid("Postbank-Kupon: Überweisung widerspricht Gutschrift") }
    var units: [TransactionUnit] = [], rate: Decimal?
    let gross: String
    if currency == securityCurrency {
        gross = try pdfAmount(one("^Bruttoertrag (\(pdfNumber)) \(currency)$", "Bruttoertrag")[1])
    } else {
        let row = try one("^Bruttoertrag (\(pdfNumber)) \(securityCurrency) (\(pdfNumber)) \(currency)$", "Fremdwährungsbrutto")
        let quoted = decimalValue(try importNumber(one("^Umrechnungskurs \(securityCurrency) zu \(currency) (\(pdfNumber))$", "Umrechnungskurs")[1], locale: "de", precision: 12))
        guard quoted > 0 else { throw PortfolioIOError.invalid("Postbank-Kupon: Wechselkurs muss positiv sein") }
        rate = rounded(1 / quoted, scale: 10); gross = try pdfAmount(row[2])
        let foreign = try pdfAmount(row[1])
        guard rounded(decimalValue(foreign) * rate!) == decimalValue(gross) else { throw PortfolioIOError.invalid("Postbank-Kupon: FX-Brutto stimmt nicht mit ausgewiesenem Kurs überein") }
        units.append(TransactionUnit(type: "GROSS_VALUE", amount: gross, currency: currency, forexAmount: foreign, forexCurrency: securityCurrency, exchangeRate: decimalString(rate!)))
    }
    for label in ["Kapitalertrags?steuer \\(KESt\\)", "Solidarit.tszuschlag auf KESt", "Kirchensteuer auf KESt"] {
        let rows = regexMatches(text, "^\(label) (?:- (\(pdfNumber)) ([A-Z]{3}) )?- (\(pdfNumber)) ([A-Z]{3})$", options: .anchorsMatchLines)
        guard rows.count <= 1 else { throw PortfolioIOError.invalid("Postbank-Kupon: doppelte Steuerzeile benötigt getrennte Zuordnung") }
        if let row = rows.first {
            guard row[4] == currency else { throw PortfolioIOError.invalid("Postbank-Kupon: Steuerwährung passt nicht zum Konto") }
            let tax = try pdfAmount(row[3])
            if !row[1].isEmpty {
                guard let rate, row[2] == securityCurrency, rounded(decimalValue(try pdfAmount(row[1])) * rate) == decimalValue(tax) else { throw PortfolioIOError.invalid("Postbank-Kupon: Fremdwährungssteuer widerspricht Kontosteuer") }
            }
            // PP records only the final account-currency amount, not an extra forex TAX unit.
            if tax != "0" { units.append(TransactionUnit(type: "TAX", amount: tax, currency: currency)) }
        }
    }
    let taxes = units.filter { $0.type == "TAX" }.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
    guard decimalValue(gross) - taxes == decimalValue(amount) else { throw PortfolioIOError.invalid("Postbank-Kupon: Brutto minus Steuern stimmt nicht mit Netto überein") }
    let security = try importSecurity(&result, context, name: position[5], isin: position[4], wkn: position[3], currency: securityCurrency)
    try appendImportTransaction(&result, context, type: "DIVIDENDS", date: date, amount: amount, currency: currency, shares: shares, securityID: security.id, units: units, note: "Postbank · Kupongutschrift")
}
