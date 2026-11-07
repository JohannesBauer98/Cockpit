import ImportKit
// SPDX-License-Identifier: EPL-1.0
import Foundation
import PortfolioCore

/// Flatex lists trade settlements again on its cash statement. Reconcile them without booking
/// them a second time: the individual securities documents carry the necessary position details.
func appendFinTechCashStatement(_ text: String, context: ImportContext, result: inout ImportPreview) throws {
    let lines = text.components(separatedBy: "\n")
    let money = "(-?(?:[0-9]{1,3}(?:\\.[0-9]{3})+|[0-9]+),[0-9]{2})([+-])"
    let page = "^Kontoauszug Nr\\.?: ([0-9]+/[0-9]{4}) Seite ([0-9]+) von ([0-9]+)$"
    let pages = lines.filter { $0.hasPrefix("Kontoauszug Nr") }
    let headers = pages.compactMap { regexFirst($0, page) }
    let statement = headers.first?[1] ?? ""
    let year = String(statement.suffix(4))
    let currencies = lines.filter { $0.hasPrefix("Kontow") }
    guard !headers.isEmpty, headers.count == pages.count,
          headers.enumerated().allSatisfy({ $0.element[1] == statement && Int($0.element[2]) == $0.offset + 1 && Int($0.element[3]) == headers.count }),
          currencies == ["Kontowährung: EUR"] || currencies == ["Kontow�hrung: EUR"] else {
        throw PortfolioIOError.invalid("Flatex: expected one complete EUR account statement.")
    }
    let opening = lines.filter { $0.hasPrefix("Alter Saldo") }
    let closing = lines.filter { $0.hasPrefix("Neuer Saldo") }
    guard opening.count == 1, closing.count == 1,
          let start = regexFirst(opening[0], "^Alter Saldo vom (\(pdfDay)) in EUR \(money)$"),
          let end = regexFirst(closing[0], "^Neuer Saldo (\(pdfDay)) Nr\\. ([0-9]+/[0-9]{4}) W.hrung EUR \(money)$"),
          end[2] == statement, let first = lines.firstIndex(of: opening[0]),
          let last = lines.firstIndex(of: closing[0]), first < last else {
        throw PortfolioIOError.invalid("Flatex: opening or closing balance is missing or ambiguous.")
    }
    func signed(_ value: String, _ sign: String) throws -> Decimal {
        guard !value.hasPrefix("-") || sign == "-" else {
            throw PortfolioIOError.invalid("Flatex: conflicting signs on a cash amount.")
        }
        let magnitude = abs(decimalValue(try importNumber(value, locale: "de", precision: 2)))
        return sign == "-" ? -magnitude : magnitude
    }
    let openingDate = try importDate(start[1]), closingDate = try importDate(end[1])
    guard openingDate < closingDate else { throw PortfolioIOError.invalid("Flatex: invalid statement period.") }
    var balance = try signed(start[2], start[3])
    typealias Booking = (type: String, date: String, amount: String, note: String)
    var cash: [Booking] = [], interest: [Booking] = [], taxes: [Booking] = []
    var skips: [ImportSkippedItem] = [], securitiesRows = 0
    for (index, line) in lines.enumerated() where index != first && index != last {
        let isDated = regexFirst(line, "^[0-9]{2}\\.[0-9]{2}\\.") != nil
        let hasSignedAmount = regexFirst(line, "\(money)$") != nil
        guard isDated || hasSignedAmount else { continue }
        guard first < index, index < last,
              let row = regexFirst(line, "^([0-9]{2}\\.[0-9]{2}\\.) ([0-9]{2}\\.[0-9]{2}\\.) (.+?) \(money)$") else {
            throw PortfolioIOError.invalid("Flatex: unrecognized or misplaced cash statement row.")
        }
        let booking = try importDate(row[1] + year), valueDate = try importDate(row[2] + year)
        guard booking >= openingDate, booking <= closingDate else {
            throw PortfolioIOError.invalid("Flatex: booking date is outside the statement period.")
        }
        let value = try signed(row[4], row[5]), amount = decimalString(abs(value)), label = row[3]
        balance += value
        if regexFirst(label, "^(?:Ausführung ORDER (?:Kauf|Verkauf) [A-Z0-9]+|Gebühren Ordernummer [0-9]+ Transnr|Erträgnisausschüttung [A-Z0-9]+|Ablauf der Optionsfrist +[A-Z0-9]+|Opt\\.-Recht - vorz\\. KO +[A-Z0-9]+ \\(mit)$") != nil {
            securitiesRows += 1
        } else if regexFirst(label, "^(?:Überweisung|CASH / [0-9]+/[0-9]+|EINZAHLUNG .+|/REC/[^ ]+|Prämie .+)$") != nil, value != 0 {
            cash.append((value < 0 ? "REMOVAL" : "DEPOSIT", valueDate, amount,
                         label.hasPrefix("Prämie ") ? "Prämie" : label))
        } else if regexFirst(label, "^Zinsabschluss \(pdfDay) - \(pdfDay)$") != nil {
            if value == 0 {
                skips.append(ImportSkippedItem(reason: "Flatex: zero interest does not create a booking.",
                                               date: valueDate, amount: "0", currency: "EUR", shares: "0"))
            } else {
                interest.append((value < 0 ? "INTEREST_CHARGE" : "INTEREST", valueDate, amount, label))
            }
        } else if regexFirst(label, "^Steuertopfoptimierung [0-9]{4}$") != nil, value != 0 {
            taxes.append((value < 0 ? "TAXES" : "TAX_REFUND", valueDate, amount, label))
        } else {
            throw PortfolioIOError.invalid("Flatex: unrecognized cash statement booking type.")
        }
    }
    guard balance == (try signed(end[3], end[4])) else {
        throw PortfolioIOError.invalid("Flatex: opening balance, statement rows and closing balance do not reconcile.")
    }
    guard !cash.isEmpty || !interest.isEmpty || !taxes.isEmpty || !skips.isEmpty else {
        throw PortfolioIOError.invalid("Flatex: no supported cash bookings in the statement.")
    }
    for (type, date, amount, note) in cash + interest + taxes {
        try appendImportTransaction(&result, context, type: type, date: date, amount: amount, currency: "EUR", note: note)
    }
    if securitiesRows > 0 { result.warnings.append("Flatex: use the separate securities documents for trade, income and related fee rows on this statement.") }
    if !skips.isEmpty {
        result.skippedItems = skips
        result.warnings.append("Flatex: zero interest does not create a booking.")
    }
}
