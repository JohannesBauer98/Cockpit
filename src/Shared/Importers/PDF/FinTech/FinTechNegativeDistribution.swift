import ImportKit
// SPDX-License-Identifier: EPL-1.0
import Foundation
import PortfolioCore

func appendFinTechNegativeDistribution(_ text: String, context: ImportContext, result: inout ImportPreview) throws {
    let body = finTechBody(text)
    let positions = regexMatches(body, "^Nr\\. *[0-9]+ (.+) \\(([A-Z]{2}[A-Z0-9]{9}[0-9])/([A-Z0-9]{6})\\)$", options: .anchorsMatchLines)
    let quantities = regexMatches(body, "^St\\.[: ]+(\(pdfNumber)) Bruttoausschüttung$", options: .anchorsMatchLines)
    let prices = regexMatches(body, "^pro Stück[: ]+(\(pdfNumber)) USD$", options: .anchorsMatchLines)
    let grosses = regexMatches(text, "(?:^| )Bruttoausschüttung[: ]+(\(pdfNumber)) USD$", options: .anchorsMatchLines)
    let dates = regexMatches(body, "^Valuta[: ]+(\(pdfDay))$", options: .anchorsMatchLines)
    let exDates = regexMatches(body, "^Extag[: ]+(\(pdfDay))(?: |$)", options: .anchorsMatchLines)
    let rates = regexMatches(text, "(?:^| )Devisenkurs[: ]+(\(pdfNumber))(?: |$)", options: .anchorsMatchLines)
    guard positions.count == 1, quantities.count == 1, prices.count == 1, grosses.count == 1,
          dates.count == 1, exDates.count == 1, rates.count == 1, regexMatches(text, "Devisenkurs[: ]").count == 1,
          let tax = try finTechMoney(text, label: "\\*+ *Einbeh\\. Steuer"), tax.currency == "EUR",
          let net = try finTechMoney(text, label: "Endbetrag"), net.currency == "EUR",
          let note = try finTechNote(text),
          text.contains("Einbehaltene Kapitalertragsteuer. Details dazu finden Sie im Steuerreport") else {
        throw PortfolioIOError.invalid("Flatex: the negative distribution needs one identified position, USD gross, explicit rate and EUR tax debit.")
    }
    let shares = try importNumber(quantities[0][1], locale: "de")
    let price = decimalValue(try importNumber(prices[0][1], locale: "de", precision: 10))
    let grossUSD = try importNumber(grosses[0][1], locale: "de", precision: 2)
    let fx = try FinTechFX(rates[0][1])
    let grossEUR = try fx.euro(grossUSD)
    guard decimalValue(shares) > 0, decimalValue(shares) <= 10_000_000_000,
          price > 0, price <= 10_000_000_000, decimalValue(grossUSD) > 0,
          decimalValue(tax.amount) > 0, decimalValue(tax.amount) <= 10_000_000_000,
          decimalValue(net.amount) < 0,
          rounded(decimalValue(shares) * price) == decimalValue(grossUSD),
          decimalValue(grossEUR) - decimalValue(tax.amount) == decimalValue(net.amount) else {
        throw PortfolioIOError.invalid("Flatex: the distribution quantity, gross, tax and negative cash settlement do not reconcile.")
    }
    let money = "(?:[A-Z]{3} -?[0-9.]+,[0-9]+|-?\(pdfNumber) [A-Z]{3})"
    let labels = "pro Stück|Bruttoausschüttung|\\*+ *Einbeh\\. Steuer|Endbetrag|Bemessungsgrundlage|Teilfreistellung|steuerpflichtiger Ertrag|davon ausländische Erträge mit anrechenb\\. QSt|ausländische Erträge mit anrechenb\\. fikt\\. QSt|anrechenbare ausländische Quellensteuer\\*\\*"
    for line in text.components(separatedBy: "\n") where regexFirst(line, "\(money)$") != nil {
        guard regexFirst(line, "(?:^| )(?:\(labels))[: ]+\(money)$") != nil else {
            throw PortfolioIOError.invalid("Flatex: unrecognized monetary field on the negative distribution. " + line)
        }
    }
    let security = try importSecurity(&result, context, name: positions[0][1], isin: positions[0][2],
                                      wkn: positions[0][3], currency: "USD")
    guard ["EUR", "USD"].contains(security.currency) else {
        throw PortfolioIOError.invalid("Flatex: the existing negative distribution security currency needs separate evidence.")
    }
    let dividendUnits = security.currency == "USD"
        ? [TransactionUnit(type: "GROSS_VALUE", amount: grossEUR, currency: "EUR", forexAmount: grossUSD,
                           forexCurrency: "USD", exchangeRate: fx.inverse)] : []
    let taxUnits = security.currency == "USD"
        ? [TransactionUnit(type: "GROSS_VALUE", amount: tax.amount, currency: "EUR", forexAmount: try fx.dollars(tax.amount),
                           forexCurrency: "USD", exchangeRate: fx.inverse)] : []
    let date = try importDate(dates[0][1])
    try appendImportTransaction(&result, context, type: "DIVIDENDS", date: date, amount: grossEUR, currency: "EUR",
                                shares: shares, securityID: security.id, units: dividendUnits, note: note)
    result.transactions[result.transactions.count - 1].exDate = try importDate(exDates[0][1])
    try appendImportTransaction(&result, context, type: "TAXES", date: date, amount: tax.amount, currency: "EUR",
                                shares: shares, securityID: security.id, units: taxUnits,
                                note: note + " | Bruttoausschüttung " + grosses[0][1] + " USD")
    result.atomicBookingGroups = [result.transactions.map(\.id)]
    result.warnings.append("The Flatex distribution and tax debit are imported together. Their net cash movement is " + net.amount + " EUR.")
}
