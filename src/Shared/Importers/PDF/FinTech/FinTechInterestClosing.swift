import ImportKit
// SPDX-License-Identifier: EPL-1.0
import Foundation
import PortfolioCore

func appendFinTechInterestClosing(_ text: String, context: ImportContext, result: inout ImportPreview) throws {
    let periods = regexMatches(text, "^Rechnungsabschluss: (\(pdfDay)) - (\(pdfDay))$", options: .anchorsMatchLines)
    let openings = regexMatches(text, "^Saldo vor Rechnungsabschluss (?:zum|nFm) (\(pdfDay)): (\(pdfNumber)) EUR$", options: .anchorsMatchLines)
    let closings = regexMatches(text, "^Saldo nach Rechnungsabschluss zum (\(pdfDay)): (\(pdfNumber)) EUR$", options: .anchorsMatchLines)
    let rows = regexMatches(text, "^(\(pdfDay)) - (\(pdfDay)) (\(pdfNumber)) (\(pdfNumber)) % (\(pdfNumber)) EUR$", options: .anchorsMatchLines)
    guard periods.count == 1, openings.count == 1, closings.count == 1, rows.count == 1,
          regexMatches(text, "^Kontowährung: EUR$", options: .anchorsMatchLines).count == 1,
          regexMatches(text, "^Kontonummer: [0-9]+$", options: .anchorsMatchLines).count == 1,
          let interest = try finTechMoney(text, label: "Summe Zinsen"), interest.currency == "EUR",
          let tax = try finTechMoney(text, label: "Einbehaltene Steuer"), tax.currency == "EUR",
          let settlement = try finTechMoney(text, label: "Rechnungsabschluss"), settlement.currency == "EUR",
          periods[0][2] == openings[0][1], openings[0][1] == closings[0][1],
          rows[0][1] == periods[0][1], rows[0][2] == periods[0][2] else {
        throw PortfolioIOError.invalid("Flatex: the interest closing needs one complete EUR period and reconciled balances.")
    }
    let opening = decimalValue(try importNumber(openings[0][2], locale: "de", precision: 2))
    let closing = decimalValue(try importNumber(closings[0][2], locale: "de", precision: 2))
    let rowInterest = decimalValue(try importNumber(rows[0][5], locale: "de", precision: 2))
    let basis = decimalValue(try importNumber(rows[0][3], locale: "de", precision: 2))
    let rate = decimalValue(try importNumber(rows[0][4], locale: "de", precision: 10))
    let start = try importDate(periods[0][1]), end = try importDate(periods[0][2])
    guard start <= end, basis < 0, abs(basis) <= 10_000_000_000, rate > 0, rate <= 1_000_000,
          decimalValue(interest.amount) < 0, decimalValue(tax.amount) == 0,
          abs(opening) <= 10_000_000_000, abs(closing) <= 10_000_000_000,
          rowInterest == decimalValue(interest.amount), interest.amount == settlement.amount,
          opening + decimalValue(settlement.amount) == closing else {
        throw PortfolioIOError.invalid("Flatex: the interest closing rows, tax, settlement and balance movement do not reconcile.")
    }
    let money = "(?:[A-Z]{3} -?[0-9.]+,[0-9]+|-?\(pdfNumber) [A-Z]{3})"
    let labels = "Summe Zinsen|Einbehaltene Steuer|Rechnungsabschluss|Saldo vor Rechnungsabschluss (?:zum|nFm) \(pdfDay)|Saldo nach Rechnungsabschluss zum \(pdfDay)"
    for line in text.components(separatedBy: "\n") where regexFirst(line, "\(money)$") != nil {
        guard line == rows[0][0] || regexFirst(line, "^(?:\(labels)): \(pdfNumber) EUR$") != nil else {
            throw PortfolioIOError.invalid("Flatex: unrecognized monetary field on the interest closing.")
        }
    }
    try appendImportTransaction(&result, context, type: "INTEREST_CHARGE", date: end,
                                amount: absolute(interest.amount), currency: "EUR")
}
