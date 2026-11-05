// SPDX-License-Identifier: EPL-1.0
// Quellenregeln: PP 0.90.0 ComdirectPDFExtractor, vollständige Ertragsabrechnungen.
import Foundation
import PortfolioCore

func appendComdirectDividend(_ text: String, context: ImportContext, result: inout ImportPreview) throws {
    guard !text.contains("separaten Steuermitteilung") else { throw PortfolioIOError.invalid("Comdirect-Ertrag benötigt die zugehörige separate Steuermitteilung") }
    guard regexFirst(text, "^Dividendengutschrift$", options: .anchorsMatchLines) != nil else { throw PortfolioIOError.invalid("Diese Comdirect-Ertragsart benötigt eigene Regeln") }
    func compact(_ value: String) -> String { value.replacingOccurrences(of: " ", with: "") }
    let header = try pdfMatch(text, "^p *e *r +[0-9., ]+ +(.+?) +((?:[A-Z0-9] *){6})$", "Wertpapier/WKN")
    let position = try pdfMatch(text, "^S *T *K +([0-9., ]+) +(.+?) +((?:[A-Z0-9] *){12})$", "Stückzahl/ISIN")
    let isin = compact(position[3]), wkn = compact(header[2]), shares = try importNumber(compact(position[1]), locale: "de")
    let securityCurrency = try pdfMatch(text, "^([A-Z]{3}) \(pdfNumber) Dividende pro St.ck", "Wertpapierwährung")[1]
    let net = try pdfMatch(text, "^.*(?:Verrechnung .ber Konto|Gutschrift auf Konto).*Valuta.*Zu Ihren Gunsten.*\\n.*?\\b(\(pdfDay)) ([A-Z]{3}) (\(pdfNumber))$", "Kontogutschrift")
    let date = try importDate(net[1]), code = net[2], amount = try pdfAmount(net[3])
    let grossRow = try pdfMatch(text, "^Bruttobetrag: \(securityCurrency) (\(pdfNumber))$", "Bruttobetrag"), foreignGross = decimalValue(try pdfAmount(grossRow[1]))
    var units: [TransactionUnit] = [], gross = foreignGross
    if code != securityCurrency {
        let rateRow = try pdfMatch(text, "^zum Devisenkurs: \(code)/\(securityCurrency) (\(pdfNumber))(?: \(code) \(pdfNumber))?$", "Devisenkurs")
        let quoted = decimalValue(try importNumber(rateRow[1], locale: "de")); guard quoted > 0 else { throw PortfolioIOError.invalid("Ungültiger Wechselkurs") }
        let rate = rounded(1 / quoted, scale: 10)
        gross = rounded(foreignGross * rate)
        func unit(_ amount: Decimal, _ forex: Decimal) -> TransactionUnit { TransactionUnit(type: "GROSS_VALUE", amount: decimalString(amount), currency: code, forexAmount: decimalString(forex), forexCurrency: securityCurrency, exchangeRate: decimalString(rate)) }
        units.append(unit(gross, foreignGross))
        let taxRow = try pdfMatch(text, "^\(pdfNumber) % Quellensteuer \(securityCurrency) (\(pdfNumber)) -$", "Quellensteuer")
        let explicit = try pdfMatch(text, "^Die nicht erstattungsf.hige Quellensteuer in H.he von \(securityCurrency) (\(pdfNumber))$", "Endgültige Quellensteuer")
        let tax = decimalValue(try pdfAmount(taxRow[1])); guard tax == decimalValue(try pdfAmount(explicit[1])) else { throw PortfolioIOError.invalid("Quellensteuerangaben widersprechen sich") }
        let baseTax = rounded(tax * rate)
        // Die drei Units entsprechen den drei eigenständigen Original-Parserabschnitten:
        // FX-Brutto, Hinzurechnung der Quellensteuer, Abzug nicht erstattungsfähiger Steuer.
        units.append(unit(decimalValue(amount) + baseTax, foreignGross))
        units.append(unit(decimalValue(amount), rounded(decimalValue(amount) / rate)))
        units.append(TransactionUnit(type: "TAX", amount: decimalString(baseTax), currency: code, forexAmount: decimalString(tax), forexCurrency: securityCurrency, exchangeRate: decimalString(rate)))
    } else {
        guard !text.contains("Quellensteuer") else { throw PortfolioIOError.invalid("Quellensteuer benötigt vollständige Zuordnung") }
        for line in text.components(separatedBy: "\n") {
            if let tax = regexFirst(line, "^.*(?:Kapitalertragsteuer|Solidarit.tszuschl\\.|Kirchensteuer) auf [A-Z]{3} \(pdfNumber) ([A-Z]{3}) (\(pdfNumber)) -$") {
                guard tax[1] == code else { throw PortfolioIOError.invalid("Steuer in anderer Währung") }
                units.append(TransactionUnit(type: "TAX", amount: try pdfAmount(tax[2]), currency: code))
            }
        }
    }
    let taxes = units.filter { $0.type == "TAX" }.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
    guard gross - taxes == decimalValue(amount) else { throw PortfolioIOError.invalid("Comdirect-Ertrag nicht vollständig aufgelöst") }
    let security = try importSecurity(&result, context, name: header[1] + " " + position[2], isin: isin, wkn: wkn, currency: securityCurrency)
    try appendImportTransaction(&result, context, type: "DIVIDENDS", date: date, amount: amount, currency: code, shares: shares, securityID: security.id, units: units, note: "Comdirect · vollständige Ertragsabrechnung")
}
