import ImportKit
// SPDX-License-Identifier: EPL-1.0
import Foundation
import PortfolioCore

func appendFinTechStockDividend(_ text: String, context: ImportContext, result: inout ImportPreview) throws {
    let positions = regexMatches(text, "^([A-Z0-9]{6}) ([A-Z]{2}[A-Z0-9]{9}[0-9]) (.+) (\(pdfNumber))$", options: .anchorsMatchLines)
    let ratios = regexMatches(text, "^im Rahmen einer Stockdividende haben wir Ihnen im Verhältnis (\(pdfNumber)) zu\\n(\(pdfNumber)) mit Valuta (\(pdfDay)) in Ihr Depot eingebucht:$", options: .anchorsMatchLines)
    let prices = regexMatches(text, "^Kurs vom (\(pdfDay)) (\(pdfNumber)) EUR/Stc (\(pdfNumber)) EUR$", options: .anchorsMatchLines)
    let credits = regexMatches(text, "^Verrechnung über Ihr Konto: [0-9]+ Gutschrift (\(pdfNumber)) EUR$", options: .anchorsMatchLines)
    guard regexMatches(text, "^Stockdividende$", options: .anchorsMatchLines).count == 1,
          positions.count == 2, positions[0][2] != positions[1][2], ratios.count == 1, prices.count == 1, credits.count == 1,
          let taxable = try finTechMoney(text, label: "Steuerpfl\\. Ertrag"), taxable.currency == "EUR",
          let tax = try finTechMoney(text, label: "Einbeh\\. Steuer\\*\\*"), tax.currency == "EUR",
          let note = try finTechNote(text) else {
        throw PortfolioIOError.invalid("Flatex: the stock dividend needs one allocation, two distinct securities, valuation and cash tax settlement.")
    }
    let oldShares = try importNumber(positions[0][4], locale: "de")
    let newShares = try importNumber(positions[1][4], locale: "de")
    let denominator = decimalValue(try importNumber(ratios[0][1], locale: "de"))
    let numerator = decimalValue(try importNumber(ratios[0][2], locale: "de"))
    let price = decimalValue(try importNumber(prices[0][2], locale: "de", precision: 10))
    let gross = try importNumber(prices[0][3], locale: "de", precision: 2)
    let cash = decimalValue(try importNumber(credits[0][1], locale: "de", precision: 2))
    let date = try importDate(ratios[0][3])
    guard decimalValue(oldShares) > 0, decimalValue(oldShares) <= 10_000_000_000,
          decimalValue(newShares) > 0, decimalValue(newShares) <= 10_000_000_000, denominator > 0, numerator > 0,
          denominator <= 10_000_000_000, numerator <= 10_000_000_000, price > 0, price <= 10_000_000_000,
          decimalValue(gross) > 0, decimalValue(gross) <= 10_000_000_000, decimalValue(tax.amount) <= 10_000_000_000,
          rounded(decimalValue(oldShares) / denominator * numerator, scale: 0, mode: .down) == decimalValue(newShares),
          rounded(decimalValue(newShares) * price) == decimalValue(gross), gross == taxable.amount,
          decimalValue(tax.amount) > 0, cash == -decimalValue(tax.amount),
          try importDate(prices[0][1]) <= date else {
        throw PortfolioIOError.invalid("Flatex: the stock dividend allocation, unit price, valuation or cash tax debit contradicts the statement.")
    }
    let components = try ["Kapitalertragsteuer", "Solidaritätszuschlag", "Kirchensteuer"].compactMap {
        try finTechMoney(text, label: $0, required: false)
    }
    guard components.count == 3, components.allSatisfy({ $0.currency == "EUR" && decimalValue($0.amount) >= 0 }),
          components.reduce(Decimal.zero, { $0 + decimalValue($1.amount) }) == decimalValue(tax.amount) else {
        throw PortfolioIOError.invalid("Flatex: the stock dividend tax debit does not match its complete tax breakdown.")
    }
    let money = "(?:[A-Z]{3} -?[0-9.]+,[0-9]+|-?\(pdfNumber) [A-Z]{3})"
    let labels = "Steuerpfl\\. Ertrag|Einbeh\\. Steuer\\*\\*|Kapitalertragsteuer|Solidaritätszuschlag|Kirchensteuer"
    for line in text.components(separatedBy: "\n") where regexFirst(line, "\(money)$") != nil {
        guard line == prices[0][0] || line == credits[0][0]
            || regexFirst(line, "^(?:\(labels)) \(pdfNumber) EUR$") != nil else {
            throw PortfolioIOError.invalid("Flatex: unrecognized monetary field on the stock dividend.")
        }
    }
    let received = try importSecurity(&result, context, name: positions[1][3], isin: positions[1][2], wkn: positions[1][1], currency: "EUR")
    let original = try importSecurity(&result, context, name: positions[0][3], isin: positions[0][2], wkn: positions[0][1], currency: "EUR")
    guard received.currency == "EUR", original.currency == "EUR", received.id != original.id else {
        throw PortfolioIOError.invalid("Flatex: the stock dividend security identities and existing currencies need separate evidence.")
    }
    try appendImportTransaction(&result, context, type: "BUY", date: date, amount: gross, currency: "EUR",
                                shares: newShares, securityID: received.id, note: note)
    try appendImportTransaction(&result, context, type: "DIVIDENDS", date: date, amount: gross, currency: "EUR",
                                shares: oldShares, securityID: original.id, note: note)
    try appendImportTransaction(&result, context, type: "TAXES", date: date, amount: tax.amount, currency: "EUR",
                                shares: oldShares, securityID: original.id, note: note)
    result.atomicBookingGroups = [result.transactions.map(\.id)]
    result.warnings.append("The Flatex stock dividend is imported as a funded purchase, an equal dividend and its separate tax debit. All four transaction rows are selected together.")
}
