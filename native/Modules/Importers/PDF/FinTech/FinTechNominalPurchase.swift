import ImportKit
// SPDX-License-Identifier: EPL-1.0
import Foundation
import PortfolioCore

func appendFinTechNominalPurchase(_ text: String, context: ImportContext, result: inout ImportPreview) throws {
    let body = finTechBody(text)
    let positions = regexMatches(body, "^Nr\\. *[0-9]+/[0-9]+ Kauf (.+) \\(([A-Z]{2}[A-Z0-9]{9}[0-9])/([A-Z0-9]{6})\\)$", options: .anchorsMatchLines)
    let executions = regexMatches(body, "^Ausgef.hrt[: ]+(\(pdfNumber)) (EUR|USD) Kurswert[: ]+\(pdfNumber) EUR$", options: .anchorsMatchLines)
    let prices = regexMatches(body, "^Kurs[: ]+(\(pdfNumber)) % Provision[: ]+\(pdfNumber) EUR$", options: .anchorsMatchLines)
    let rates = regexMatches(text, "^Devisenkurs[: ]+(\(pdfNumber))(?: |$)", options: .anchorsMatchLines)
    let factors = regexMatches(body, "^Faktor[: ]+(\(pdfNumber))(?: |$)", options: .anchorsMatchLines)
    let interestRows = regexMatches(text, "(?:^| )Zinsbetrag[: ]+(\(pdfNumber)) EUR$", options: .anchorsMatchLines)
    let dates = regexMatches(body, "(?:Handelstag|Schlusstag) (\(pdfDay))")
    let times = regexMatches(body, "Ausf.hrungszeit ([0-9]{2}:[0-9]{2})")
    guard regexMatches(text, "^Wertpapierabrechnung Kauf$", options: .anchorsMatchLines).count == 1,
          positions.count == 1, executions.count == 1, prices.count == 1, rates.count == 1,
          regexMatches(text, "Devisenkurs[: ]").count == 1, factors.count == 1, interestRows.count == 1, dates.count == 1, times.count <= 1,
          let market = try finTechMoney(text, label: "Kurswert"), market.currency == "EUR",
          let interest = try finTechMoney(text, label: "Zinsbetrag"), interest.currency == "EUR",
          let tax = try finTechMoney(text, label: "\\*+ *Einbeh\\. (?:Steuer|KESt)"), tax.currency == "EUR",
          let net = try finTechMoney(text, label: "Endbetrag"), net.currency == "EUR",
          let note = try finTechNote(text) else {
        throw PortfolioIOError.invalid("Flatex: the nominal purchase needs one dated percentage execution, unit factor, EUR interest and cash settlement.")
    }
    let nominal = decimalValue(try importNumber(executions[0][1], locale: "de"))
    let price = decimalValue(try importNumber(prices[0][1], locale: "de", precision: 10))
    let factor = decimalValue(try importNumber(factors[0][1], locale: "de", precision: 10))
    let fx = try FinTechFX(rates[0][1])
    guard nominal > 0, nominal <= 10_000_000_000, price > 0, price <= 1_000_000, factor == 1,
          decimalValue(interest.amount) >= 0, decimalValue(interest.amount) <= 10_000_000_000,
          decimalValue(tax.amount) <= 0, decimalValue(net.amount) < 0,
          executions[0][2] != "EUR" || fx.quoted == 1 else {
        throw PortfolioIOError.invalid("Flatex: the nominal purchase has an unsupported factor, quantity, rate, tax or settlement direction.")
    }
    let quotedGross = rounded(nominal / 100 * price)
    let convertedGross = executions[0][2] == "USD" ? try fx.euro(decimalString(quotedGross)) : decimalString(quotedGross)
    guard decimalValue(convertedGross) == decimalValue(market.amount) else {
        throw PortfolioIOError.invalid("Flatex: the nominal, percentage price and currency conversion contradict the printed market value.")
    }
    if let gain = try finTechMoney(body, label: "Gewinn/Verlust", required: false) {
        guard gain.currency == "EUR", decimalValue(gain.amount) == 0 else {
            throw PortfolioIOError.invalid("Flatex: the nominal purchase has an unexplained realized gain or loss.")
        }
    }
    let taxParts = try ["Kapitalertragsteuer", "Solidaritätszuschlag", "Kirchensteuer"].compactMap {
        try finTechMoney(text, label: $0, required: false)
    }
    let reportOnly = taxParts.isEmpty && decimalValue(tax.amount) == 0
        && text.contains("Details dazu finden Sie im Steuerreport")
    guard reportOnly || taxParts.count == 3
        && taxParts.allSatisfy({ $0.currency == "EUR" && decimalValue($0.amount) <= 0 })
        && taxParts.reduce(Decimal.zero, { $0 + decimalValue($1.amount) }) == decimalValue(tax.amount) else {
        throw PortfolioIOError.invalid("Flatex: the nominal purchase tax breakdown does not reconcile with its tax total.")
    }
    let refund = try finTechPurchaseRefund(text, body: body)
    var units = try finTechUnits(body, currency: "EUR", fx: nil, omitsForeignFee: false, refund: refund)
    let gross = decimalValue(market.amount) + decimalValue(interest.amount)
    let amount = gross + units.reduce(Decimal.zero, { $0 + decimalValue($1.amount) })
    guard amount > 0, amount <= 10_000_000_000,
          -amount - decimalValue(refund ?? "0") == decimalValue(net.amount) else {
        throw PortfolioIOError.invalid("Flatex: market value, accrued interest, fees and refund do not reconcile with the nominal purchase debit.")
    }
    let money = "(?:[A-Z]{3} -?[0-9.]+,[0-9]+|-?\(pdfNumber) [A-Z]{3})"
    let labels = "Kurswert|Zinsbetrag|Provision|Eigene Spesen|\\* *Fremde Spesen|\\*+ *Einbeh\\. (?:Steuer|KESt)|Gewinn/Verlust|Bemessungsgrundlage|grundlage|Endbetrag"
    for line in body.components(separatedBy: "\n") where regexFirst(line, "\(money)$") != nil {
        guard regexFirst(line, "(?:^| )(?:\(labels))[: ]+\(money)$") != nil else {
            throw PortfolioIOError.invalid("Flatex: unrecognized monetary field on the nominal purchase. " + line)
        }
    }
    let security = try importSecurity(&result, context, name: positions[0][1], isin: positions[0][2],
                                      wkn: positions[0][3], currency: executions[0][2])
    guard security.currency == "EUR" || security.currency == executions[0][2] else {
        throw PortfolioIOError.invalid("Flatex: the existing bond currency needs separate conversion evidence.")
    }
    if security.currency == "USD" {
        units.insert(TransactionUnit(type: "GROSS_VALUE", amount: decimalString(gross), currency: "EUR",
                                     forexAmount: try fx.dollars(decimalString(gross)), forexCurrency: "USD", exchangeRate: fx.inverse), at: 0)
    }
    let shares = decimalString(nominal / 100)
    let date = try importDate(dates[0][1] + (times.first.map { " " + $0[1] } ?? ""))
    try appendImportTransaction(&result, context, type: "BUY", date: date, amount: decimalString(amount), currency: "EUR",
                                shares: shares, securityID: security.id, units: units,
                                note: note + " | Zinsbetrag " + interestRows[0][1] + " EUR")
    if let refund {
        let refundUnits = security.currency == "USD"
            ? [TransactionUnit(type: "GROSS_VALUE", amount: absolute(refund), currency: "EUR",
                               forexAmount: try fx.dollars(absolute(refund)), forexCurrency: "USD", exchangeRate: fx.inverse)] : []
        try appendImportTransaction(&result, context, type: "TAX_REFUND", date: date, amount: absolute(refund), currency: "EUR",
                                    shares: shares, securityID: security.id, units: refundUnits, note: note)
        result.atomicBookingGroups = [result.transactions.map(\.id)]
    }
}
