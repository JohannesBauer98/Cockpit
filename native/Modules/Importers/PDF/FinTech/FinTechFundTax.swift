import ImportKit
// SPDX-License-Identifier: EPL-1.0
import Foundation
import PortfolioCore

func appendFinTechAccumulationTax(_ text: String, context: ImportContext, result: inout ImportPreview) throws {
    let body = finTechBody(text)
    let positions = regexMatches(body, "^Nr\\. *[0-9]+ (.+) \\(([A-Z]{2}[A-Z0-9]{9}[0-9])/([A-Z0-9]{6})\\)$", options: .anchorsMatchLines)
    let quantities = regexMatches(body, "^St\\.[: ]+(\(pdfNumber)) Bruttothesaurierung$", options: .anchorsMatchLines)
    let prices = regexMatches(body, "^pro Stück[: ]+(-?\(pdfNumber)) ([A-Z]{3})$", options: .anchorsMatchLines)
    let dates = regexMatches(body, "^Valuta[: ]+(\(pdfDay))(?: |$)", options: .anchorsMatchLines)
    guard positions.count == 1, quantities.count == 1, prices.count == 1, dates.count == 1,
          let gross = try finTechMoney(text, label: "Bruttothesaurierung"),
          let tax = try finTechMoney(text, label: "\\*+ *Einbeh\\. Steuer"),
          let net = try finTechMoney(text, label: "Endbetrag"),
          tax.currency == "EUR", net.currency == "EUR", gross.currency == prices[0][2],
          ["EUR", "USD"].contains(gross.currency), decimalValue(tax.amount) > 0,
          -decimalValue(tax.amount) == decimalValue(net.amount) else {
        throw PortfolioIOError.invalid("Flatex: the accumulation statement needs a reconciled EUR tax debit.")
    }
    let shares = try importNumber(quantities[0][1], locale: "de")
    let price = decimalValue(try importNumber(prices[0][1], locale: "de", precision: 10))
    let quantity = decimalValue(shares)
    guard quantity > 0, quantity <= 10_000_000_000, abs(price) <= 10_000_000_000,
          decimalValue(tax.amount) <= 10_000_000_000,
          rounded(quantity * price) == decimalValue(gross.amount) else {
        throw PortfolioIOError.invalid("Flatex: the accumulation quantity and unit amount contradict its printed non-cash gross.")
    }
    let rates = regexMatches(text, "(?:^| )Devisenkurs[: ]+(\(pdfNumber))$", options: .anchorsMatchLines)
    guard rates.count <= 1, regexMatches(text, "Devisenkurs[: ]").count == rates.count,
          gross.currency != "USD" || rates.count == 1 else {
        throw PortfolioIOError.invalid("Flatex: the accumulation statement has a missing or ambiguous exchange rate.")
    }
    let fx = try rates.first.map { try FinTechFX($0[1]) }
    if gross.currency == "EUR", let fx, fx.quoted != 1 {
        throw PortfolioIOError.invalid("Flatex: an EUR accumulation statement requires an absent or unit exchange rate.")
    }
    let money = "(?:[A-Z]{3} -?[0-9.]+,[0-9]+|-?[0-9.]+,[0-9]+ [A-Z]{3})"
    for line in text.components(separatedBy: "\n") where regexFirst(line, "\(money)$") != nil {
        guard regexFirst(line, "(?:^| )(?:pro Stück|Bruttothesaurierung|\\*+ *Einbeh\\. Steuer|Endbetrag|steuerpflichtiger Ertrag)[: ]+\(money)$") != nil else {
            throw PortfolioIOError.invalid("Flatex: unrecognized monetary field on the accumulation statement.")
        }
    }
    guard let reference = try finTechNote(text) else {
        throw PortfolioIOError.invalid("Flatex: the accumulation statement needs a transaction reference.")
    }
    let security = try importSecurity(&result, context, name: positions[0][1], isin: positions[0][2],
                                      wkn: positions[0][3], currency: gross.currency)
    guard ["EUR", "USD"].contains(security.currency) else {
        throw PortfolioIOError.invalid("Flatex: the existing accumulation security currency needs separate evidence.")
    }
    var units: [TransactionUnit] = []
    if security.currency == "USD", gross.currency == "USD", let fx {
        units = [TransactionUnit(type: "GROSS_VALUE", amount: tax.amount, currency: "EUR",
                                 forexAmount: try fx.dollars(tax.amount), forexCurrency: "USD", exchangeRate: fx.inverse)]
    }
    let printedMagnitude = regexMatches(body, "Bruttothesaurierung[: ]+(-?\(pdfNumber)) ([A-Z]{3})$", options: .anchorsMatchLines)
    guard printedMagnitude.count == 1 else { throw PortfolioIOError.invalid("Flatex: ambiguous accumulation gross description.") }
    let noteAmount = printedMagnitude[0][1].replacingOccurrences(of: "-", with: "")
    let note = reference + " | Bruttothesaurierung " + noteAmount + " " + gross.currency
    try appendImportTransaction(&result, context, type: "TAXES", date: try importDate(dates[0][1]),
                                amount: tax.amount, currency: "EUR", shares: shares, securityID: security.id, units: units, note: note)
    if decimalValue(gross.amount) < 0 {
        result.warnings.append("The Flatex statement prints a non-cash accumulation gross of " + gross.amount + " " + gross.currency
                               + ". Its cash tax debit is " + tax.amount + " EUR.")
    }
}

func appendFinTechAdvanceTax(_ text: String, context: ImportContext, result: inout ImportPreview) throws {
    let positions = regexMatches(text, "^(.+) ([A-Z]{2}[A-Z0-9]{9}[0-9])/([A-Z0-9]{6})$", options: .anchorsMatchLines)
    let quantities = regexMatches(text, "^Gesamtbestand (\(pdfNumber)) St\\. zum (\(pdfDay))$", options: .anchorsMatchLines)
    let dates = regexMatches(text, "(?:^| )Buchungsdatum (\(pdfDay))$", options: .anchorsMatchLines)
    let tax = try finTechMoney(text, label: "\\*+ *Einbeh\\. Steuer")
    let components = try ["Kapitalertragsteuer", "Solidaritätszuschlag", "Kirchensteuer"].map {
        guard let component = try finTechMoney(text, label: $0) else {
            throw PortfolioIOError.invalid("Flatex: the advance tax statement is missing a tax component.")
        }
        return component
    }
    guard positions.count == 1, quantities.count == 1, dates.count == 1, let tax, tax.currency == "EUR",
          decimalValue(tax.amount) >= 0, decimalValue(tax.amount) <= 10_000_000_000,
          components.allSatisfy({ $0.currency == "EUR" && decimalValue($0.amount) >= 0 }),
          components.reduce(Decimal.zero, { $0 + decimalValue($1.amount) }) == decimalValue(tax.amount),
          let note = try finTechNote(text) else {
        throw PortfolioIOError.invalid("Flatex: the advance tax needs a dated EUR amount and a consistent tax breakdown.")
    }
    let shares = try importNumber(quantities[0][1], locale: "de")
    guard decimalValue(shares) > 0, decimalValue(shares) <= 10_000_000_000 else {
        throw PortfolioIOError.invalid("Flatex: the advance tax quantity is outside the supported range.")
    }
    let money = "(?:[A-Z]{3} -?[0-9.]+,[0-9]+|-?[0-9.]+,[0-9]+ [A-Z]{3})"
    let labels = "nach Teilfreistellung|grundlage|\\*+ *Einbeh\\. Steuer|Kapitalertragsteuer|Solidaritätszuschlag|Kirchensteuer"
    for line in text.components(separatedBy: "\n") where regexFirst(line, "\(money)$") != nil {
        guard regexFirst(line, "(?:^| )(?:\(labels))[: ]+\(money)$") != nil else {
            throw PortfolioIOError.invalid("Flatex: unrecognized monetary field on the advance tax statement.")
        }
    }
    let date = try importDate(dates[0][1])
    _ = try importDate(quantities[0][2])
    if decimalValue(tax.amount) == 0 {
        let reason = "The Flatex advance tax statement reports zero withheld tax. No booking or new security is needed."
        result.skippedItems = [ImportSkippedItem(reason: reason, date: date, amount: "0", currency: "EUR",
                                                shares: shares, isin: positions[0][2])]
        result.warnings.append(reason)
        return
    }
    let security = try importSecurity(&result, context, name: positions[0][1], isin: positions[0][2],
                                      wkn: positions[0][3], currency: "EUR")
    try appendImportTransaction(&result, context, type: "TAXES", date: date,
                                amount: tax.amount, currency: "EUR", shares: shares, securityID: security.id, note: note)
}
