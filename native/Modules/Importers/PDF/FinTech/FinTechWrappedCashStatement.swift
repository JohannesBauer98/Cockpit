import ImportKit
// SPDX-License-Identifier: EPL-1.0
import Foundation
import PortfolioCore

/// The newer statement places page counters in the footer and wraps some booking amounts.
func appendFinTechWrappedCashStatement(_ text: String, context: ImportContext, result: inout ImportPreview) throws {
    let lines = text.components(separatedBy: "\n")
    let titles = lines.filter { $0.hasPrefix("Kontoauszug Nr") }
    let pages = lines.compactMap { regexFirst($0, "^Seite ([0-9]+) von ([0-9]+)$") }
    let currencies = lines.filter { $0.hasPrefix("Kontow") }
    guard titles.count == 1, let title = regexFirst(titles[0], "^Kontoauszug Nr\\.: ([0-9]+/[0-9]{4})$"),
          !pages.isEmpty, pages.enumerated().allSatisfy({
              Int($0.element[1]) == $0.offset + 1 && Int($0.element[2]) == pages.count
          }), currencies == ["Kontowährung: EUR"],
          lines.filter({ $0.hasPrefix("Kontonummer: ") }).count == 1 else {
        throw PortfolioIOError.invalid("Flatex: the wrapped EUR statement has an incomplete or ambiguous identity or page sequence.")
    }
    let statement = title[1], year = String(statement.suffix(4))
    let money = "([0-9.]+,[0-9]{2})([+-])"
    let starts = lines.indices.filter { lines[$0].hasPrefix("Alter Saldo") }
    let ends = lines.indices.filter { lines[$0].hasPrefix("Neuer Saldo") }
    guard starts.count == 1, ends.count == 1, let first = starts.first, let last = ends.first, first < last,
          let start = regexFirst(lines[first], "^Alter Saldo vom: (\(pdfDay)) in EUR \(money)$"),
          let end = regexFirst(lines[last], "^Neuer Saldo (\(pdfDay)) Nr\\. ([0-9]+/[0-9]{4}) Währung EUR \(money)$"),
          end[2] == statement else {
        throw PortfolioIOError.invalid("Flatex: the wrapped statement is missing an opening or closing balance.")
    }
    func signed(_ amount: String, _ sign: String) throws -> Decimal {
        let value = decimalValue(try importNumber(amount, locale: "de", precision: 2))
        return sign == "-" ? -value : value
    }
    let openingDate = try importDate(start[1]), closingDate = try importDate(end[1])
    guard openingDate < closingDate else { throw PortfolioIOError.invalid("Flatex: invalid statement period.") }
    var balance = try signed(start[2], start[3])
    typealias Booking = (type: String, date: String, amount: String, note: String)
    var cash: [Booking] = [], wrappedCash: [Booking] = [], interest: [Booking] = []
    var skips: [ImportSkippedItem] = [], consumed = Set<Int>()
    var previousEnd = first, securitiesRows = 0
    for (index, line) in lines.enumerated() where index != first && index != last && !consumed.contains(index) {
        let dated = regexFirst(line, "^([0-9]{2}\\.[0-9]{2}\\.) ([0-9]{2}\\.[0-9]{2}\\.) (.+)$")
        guard dated != nil || regexFirst(line, "\(money)$") != nil else { continue }
        guard first < index, index < last, let dated else {
            throw PortfolioIOError.invalid("Flatex: unrecognized or misplaced amount in the wrapped statement.")
        }
        let inline = regexFirst(dated[3], "^(.+?) \(money)$")
        let next = index + 1
        let continued = next < last ? regexFirst(lines[next], "^(.+?) \(money)$") : nil
        guard let amount = inline ?? continued,
              inline != nil || regexFirst(lines[next], "^[0-9]{2}\\.[0-9]{2}\\.") == nil else {
            throw PortfolioIOError.invalid("Flatex: a wrapped booking is missing its amount.")
        }
        if inline == nil { consumed.insert(next) }
        let bookingDate = try importDate(dated[1] + year), valueDate = try importDate(dated[2] + year)
        guard openingDate <= bookingDate, bookingDate <= closingDate else {
            throw PortfolioIOError.invalid("Flatex: a wrapped booking is outside the statement period.")
        }
        let value = try signed(amount[2], amount[3])
        balance += value
        let label = inline?[1] ?? dated[3]
        let preamble = lines[(previousEnd + 1)..<index]
        previousEnd = inline == nil ? next : index
        if regexFirst(label, "^Ausführung ORDER (?:Kauf|Verkauf) [A-Z0-9]{12}$") != nil {
            guard inline == nil, regexFirst(amount[1], "^[0-9]+$") != nil else {
                throw PortfolioIOError.invalid("Flatex: unverified order settlement row.")
            }
            securitiesRows += 1
        } else if regexFirst(label, "^(?:Dividendenzahlung|Erträgnisausschüttung) [A-Z0-9]{12}$") != nil, inline != nil {
            securitiesRows += 1
        } else if label == "Thesaurierung transparenter Fonds", inline == nil,
                  regexFirst(amount[1], "^[A-Z0-9]{12}$") != nil {
            securitiesRows += 1
        } else if regexFirst(label, "^Zinsabschluss \(pdfDay) - \(pdfDay)$") != nil, inline != nil {
            if value == 0 {
                skips.append(ImportSkippedItem(reason: "Flatex: zero interest does not create a booking.",
                                               date: valueDate, amount: "0", currency: "EUR", shares: "0"))
            } else {
                interest.append((value < 0 ? "INTEREST_CHARGE" : "INTEREST", valueDate, decimalString(abs(value)), label))
            }
        } else {
            guard value != 0, regexFirst(label, "^[A-Za-z0-9]{10,30}$") != nil,
                  preamble.contains("Lastschrift") || preamble.contains("Überweisung") else {
                throw PortfolioIOError.invalid("Flatex: the wrapped cash row has no verified payment type.")
            }
            let note: String
            if inline != nil {
                // A second reference is the payment note in PP's two-line cash layout.
                note = next < last && regexFirst(lines[next], "^[A-Za-z0-9]{10,30}$") != nil ? lines[next] : label
            } else if regexFirst(label, "^[A-Za-z0-9]{10,12}$") != nil {
                guard regexFirst(amount[1], "^[A-Za-z0-9]{10,30}$") != nil else {
                    throw PortfolioIOError.invalid("Flatex: the bank-code payment is missing its cash reference.")
                }
                note = amount[1]
            } else {
                note = label
            }
            let entry: Booking = (value < 0 ? "REMOVAL" : "DEPOSIT", valueDate, decimalString(abs(value)), note)
            if inline != nil { cash.append(entry) } else { wrappedCash.append(entry) }
        }
    }
    guard balance == (try signed(end[3], end[4])),
          !cash.isEmpty || !wrappedCash.isEmpty || !interest.isEmpty || !skips.isEmpty else {
        throw PortfolioIOError.invalid("Flatex: wrapped statement bookings and closing balance do not reconcile.")
    }
    for (type, date, amount, note) in cash + wrappedCash + interest {
        try appendImportTransaction(&result, context, type: type, date: date, amount: amount, currency: "EUR", note: note)
    }
    if securitiesRows > 0 {
        result.warnings.append("Flatex: use the separate securities documents for trade, income and related fee rows on this statement.")
    }
    if !skips.isEmpty {
        result.skippedItems = skips
        result.warnings.append("Flatex: zero interest does not create a booking.")
    }
}
