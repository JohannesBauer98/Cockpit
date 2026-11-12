import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Modern single-trade layouts: PP0.90.0 PostbankPDFExtractor, addBuySellTransaction/addFeesSectionsTransaction.
import Foundation
import PortfolioCore

func appendPostbankModernTrade(_ text: String, context: ImportContext, result: inout ImportPreview) throws {
    guard regexMatches(text, "^Abrechnung: (?:Kauf|Zeichnung) von Wertpapieren$", options: .anchorsMatchLines).count == 1,
          !text.contains("Wertpapier Abrechnung"),
          regexMatches(text, "^Belastung$", options: .anchorsMatchLines).count == 1 else {
        throw PortfolioIOError.invalid("Postbank: genau eine moderne Kaufabrechnung mit Belastung erwartet")
    }
    guard regexFirst(text, "^(?:Ausgabeaufschlag|Preisnachlass)", options: .anchorsMatchLines) == nil else {
        throw PortfolioIOError.invalid("Postbank-Ausgabeaufschlag/Preisnachlass benötigt eigene widerspruchsfreie Bruttozuordnung")
    }
    func one(_ pattern: String, _ name: String) throws -> [String] {
        let rows = regexMatches(text, pattern, options: .anchorsMatchLines)
        guard rows.count == 1 else { throw PortfolioIOError.invalid("Postbank: \(name) nicht eindeutig") }; return rows[0]
    }
    let title = try one("^[0-9]{3} [0-9]+ [0-9]+ (.+) [0-9]+/[0-9]+$", "Wertpapiername")
    let nominal = try one("^WKN ([A-Z0-9]{6}) Nominal (ST|[A-Z]{3}) (\(pdfNumber))$", "Nominalposition")
    let quote = try one("^ISIN ([A-Z]{2}[A-Z0-9]{9}[0-9]) Kurs (?:([A-Z]{3}) (\(pdfNumber))|(\(pdfNumber)) %)$", "ISIN/Kurs")
    let shares: String, securityCurrency: String
    if nominal[2] == "ST" {
        guard !quote[2].isEmpty else { throw PortfolioIOError.invalid("Postbank-Stückposition benötigt einen Währungskurs") }
        shares = try importNumber(nominal[3], locale: "de"); securityCurrency = try importCurrency(quote[2])
    } else {
        guard !quote[4].isEmpty else { throw PortfolioIOError.invalid("Postbank-Währungsnominale benötigt eine Prozentnotierung") }
        shares = decimalString(decimalValue(try importNumber(nominal[3], locale: "de")) / 100)
        securityCurrency = try importCurrency(nominal[2])
    }
    var cashRows = regexMatches(text, "^Buchung auf Kontonummer [0-9 ]+ mit Wertstellung (\(pdfDay)) ([A-Z]{3}) (\(pdfNumber))$", options: .anchorsMatchLines)
    cashRows += regexMatches(text, "^Buchung (,[0-9]{2})\nauf Kontonummer [0-9 ]+ mit Wertstellung (\(pdfDay)) ([A-Z]{3}) ([0-9.]+)$", options: .anchorsMatchLines).map { [$0[0], $0[2], $0[3], $0[4] + $0[1]] }
    guard cashRows.count == 1 else { throw PortfolioIOError.invalid("Postbank-Kontobelastung nicht eindeutig") }; let cash = cashRows[0]
    let currency = try importCurrency(cash[2]), amount = try pdfAmount(cash[3])
    guard securityCurrency == currency else { throw PortfolioIOError.invalid("Moderner Postbank-Kauf mit Fremdwährung benötigt gesonderte FX-Regeln") }
    let execution = regexFirst(text, "^Belegnummer ([0-9]+ / [0-9]+) Schlusstag (\(pdfDay))$", options: .anchorsMatchLines).map { [$0[0], $0[1], $0[2], ""] }
        ?? regexFirst(text, "^Belegnummer ([0-9]+ / [0-9]+) Schlusstag/-zeit MEZ (\(pdfDay)) (?:/ )?([0-9]{2}:[0-9]{2}(?::[0-9]{2})?)$", options: .anchorsMatchLines)
    guard let execution else { throw PortfolioIOError.invalid("Postbank-Ausführungstag/-zeit nicht erkannt") }
    let date = try importDate(execution[2] + (execution[3].isEmpty ? "" : " " + execution[3]))
    let gross = try pdfAmount(one("^Kurswert \(currency) (\(pdfNumber))$", "Kurswert")[1])
    if nominal[2] != "ST" {
        let value = decimalValue(shares) * decimalValue(try importNumber(quote[4], locale: "de"))
        guard rounded(value) == decimalValue(gross) else { throw PortfolioIOError.invalid("Postbank-Prozentnominale stimmt nicht mit Kurswert überein") }
    }
    var units: [TransactionUnit] = []
    let discounts = regexMatches(text, "^Provisions-Rabatt ([A-Z]{3}) -(\(pdfNumber))$", options: .anchorsMatchLines)
    let commissions = regexMatches(text, "^Provision ([A-Z]{3}) (\(pdfNumber))$", options: .anchorsMatchLines)
    guard discounts.count <= 1, commissions.count <= 1, discounts.isEmpty || commissions.count == 1 else { throw PortfolioIOError.invalid("Postbank-Provisionsrabatt ist nicht eindeutig zugeordnet") }
    if let commission = commissions.first {
        guard commission[1] == currency, discounts.first == nil || discounts.first![1] == currency else { throw PortfolioIOError.invalid("Postbank-Provision/Rabatt mit abweichender Währung") }
        let fee = decimalValue(try pdfAmount(commission[2])), discount = try discounts.first.map { decimalValue(try pdfAmount($0[2])) } ?? 0
        guard fee >= discount else { throw PortfolioIOError.invalid("Postbank-Rabatt übersteigt Provision") }
        if fee > discount { units.append(TransactionUnit(type: "FEE", amount: decimalString(fee - discount), currency: currency)) }
    }
    for label in ["XETRA-Kosten", "Fremde Spesen und Auslagen"] {
        let rows = regexMatches(text, "^\(label) ([A-Z]{3}) (\(pdfNumber))$", options: .anchorsMatchLines)
        guard rows.count <= 1 else { throw PortfolioIOError.invalid("Mehrere Postbank-Kostenzeilen benötigen separate Zuordnung") }
        if let row = rows.first {
            guard row[1] == currency else { throw PortfolioIOError.invalid("Postbank-Kosten mit abweichender Währung") }
            let fee = try pdfAmount(row[2]); if fee != "0" { units.append(TransactionUnit(type: "FEE", amount: fee, currency: currency)) }
        }
    }
    let costs = units.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
    guard decimalValue(gross) + costs == decimalValue(amount) else { throw PortfolioIOError.invalid("Moderner Postbank-Kauf: Brutto, Gebühren/Rabatt und Bankbelastung stimmen nicht überein") }
    let security = try importSecurity(&result, context, name: title[1], isin: quote[1], wkn: nominal[1], currency: securityCurrency)
    try appendImportTransaction(&result, context, type: "BUY", date: date, amount: amount, currency: currency, shares: shares, securityID: security.id, units: units, note: "Belegnummer " + execution[1])
}
