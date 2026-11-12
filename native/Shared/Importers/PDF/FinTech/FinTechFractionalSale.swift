import ImportKit
// SPDX-License-Identifier: EPL-1.0
import Foundation
import PortfolioCore

func appendFinTechFractionalSale(_ text: String, context: ImportContext, result: inout ImportPreview) throws {
    let headings = regexMatches(text, "^Spitzenregulierung in ([A-Z]{2}[A-Z0-9]{9}[0-9])$", options: .anchorsMatchLines)
    let positions = regexMatches(text, "^([A-Z0-9]{6}) ([A-Z]{2}[A-Z0-9]{9}[0-9]) (.+) (\(pdfNumber))$", options: .anchorsMatchLines)
    let dates = regexMatches(text, "^.+, (\(pdfDay))$", options: .anchorsMatchLines)
    let credits = regexMatches(text, "^Verrechnung über Ihr Konto: [0-9]+ Gutschrift (\(pdfNumber)) ([A-Z]{3})$", options: .anchorsMatchLines)
    let references = regexMatches(text, "^Transaktions-Nr\\. ([0-9]+)$", options: .anchorsMatchLines)
    guard headings.count == 1, positions.count == 1, dates.count == 1, credits.count == 1, references.count == 1,
          headings[0][1] == positions[0][2], credits[0][2] == "EUR",
          let gross = try finTechMoney(text, label: "Spitzenregulierung"),
          let tax = try finTechMoney(text, label: "Steuerbetrag\\*\\*"),
          let taxable = try finTechMoney(text, label: "Steuerpfl\\. Ertrag"),
          gross.currency == "EUR", tax.currency == "EUR", taxable.currency == "EUR" else {
        throw PortfolioIOError.invalid("Flatex: the fractional disposal needs one dated position, EUR credit and complete tax fields.")
    }
    let amount = try importNumber(credits[0][1], locale: "de", precision: 2)
    let shares = try importNumber(positions[0][4], locale: "de")
    guard decimalValue(amount) > 0, decimalValue(amount) <= 10_000_000_000,
          decimalValue(shares) > 0, decimalValue(shares) < 1,
          decimalValue(tax.amount) >= 0, decimalValue(taxable.amount) >= 0,
          decimalValue(gross.amount) - decimalValue(tax.amount) == decimalValue(amount) else {
        throw PortfolioIOError.invalid("Flatex: the fractional quantity, gross, tax and cash credit do not reconcile.")
    }
    let components = try ["Kapitalertragsteuer", "Solidaritätszuschlag", "Kirchensteuer"].compactMap {
        try finTechMoney(text, label: $0, required: false)
    }
    guard components.isEmpty || components.count == 3
        && components.allSatisfy({ $0.currency == "EUR" && decimalValue($0.amount) >= 0 })
        && components.reduce(Decimal.zero, { $0 + decimalValue($1.amount) }) == decimalValue(tax.amount) else {
        throw PortfolioIOError.invalid("Flatex: the fractional disposal tax breakdown contradicts its tax total.")
    }
    let labels = "Spitzenregulierung|Steuerpfl\\. Ertrag|Steuerbetrag\\*\\*|Kapitalertragsteuer|Solidaritätszuschlag|Kirchensteuer|Verrechnung über Ihr Konto: [0-9]+ Gutschrift"
    for line in text.components(separatedBy: "\n") where regexFirst(line, "-?\(pdfNumber) [A-Z]{3}$") != nil {
        guard regexFirst(line, "^(?:\(labels)) -?\(pdfNumber) EUR$") != nil else {
            throw PortfolioIOError.invalid("Flatex: unrecognized monetary field on the fractional disposal.")
        }
    }
    let security = try importSecurity(&result, context, name: positions[0][3], isin: positions[0][2],
                                      wkn: positions[0][1], currency: "EUR")
    guard security.currency == "EUR" else {
        throw PortfolioIOError.invalid("Flatex: the existing fractional disposal security needs explicit currency conversion evidence.")
    }
    let note = "Spitzenregulierung in " + headings[0][1] + " | Transaktions-Nr. " + references[0][1]
    let units = [TransactionUnit(type: "TAX", amount: tax.amount, currency: "EUR")]
    try appendImportTransaction(&result, context, type: "SELL", date: try importDate(dates[0][1]), amount: amount,
                                currency: "EUR", shares: shares, securityID: security.id, units: units, note: note)
}
