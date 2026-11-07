import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Account statements based on OldenburgischeLandesbankAGPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

func parseOLBCash(_ lines: [String], context: ImportContext, result: inout ImportPreview) throws {
    let short = #"[0-9]{2}\.[0-9]{2}\."#
    let header = "^Auszug Euro-Konto ([0-9 ]+) (\(short)[0-9]{2}) NR\\. ([0-9]+)/([0-9]+)$"
    let pages = olbMatches(lines, header)
    guard let first = pages.first, pages.count == lines.filter({ $0.hasPrefix("Auszug Euro-Konto ") }).count,
        pages.enumerated().allSatisfy({ index, page in
            page.fields[1...3] == first.fields[1...3] && Int(page.fields[4]) == index + 1
        })
    else { throw olbError("Konto, Auszugsnummer und Seitenfolge sind nicht eindeutig.") }
    let dateText = first.fields[2]
    let cutoff = try importDate(String(dateText.prefix(6)) + "20" + String(dateText.suffix(2)))
    let year = String(cutoff.prefix(4))
    let month = String(cutoff.prefix(7))
    let yearless = olbMatches(lines, "^Rechnungsabschluss per (\(olbDay))$")
    guard yearless.count <= 1, yearless.first.map({ $0.fields[1].hasSuffix(year) }) ?? true else {
        throw olbError("Das Buchungsjahr ist nicht eindeutig.")
    }
    let opening = try olbField(lines, "^Alter Saldo EUR (\(olbMoney))([+-])$", "Alter Saldo")
    let closing = try olbField(lines, "^Neuer Saldo EUR (\(olbMoney))([+-])$", "Neuer Saldo")
    guard opening.index < closing.index, first.index < opening.index,
        pages.last.map({ $0.index < closing.index }) == true
    else { throw olbError("Saldo und Auszugsseiten sind nicht eindeutig abgegrenzt.") }

    let row = "^(\(short))([0-9]{2})? (\(short)) (.+?) (\(olbMoney))([+-])$"
    let checkpoint = "^(?:Fortsetzung Seite ([0-9]+) )?Übertrag EUR (\(olbMoney))([+-])$"
    var balance = try olbSigned(opening.fields[1], opening.fields[2])
    var carried: Decimal?
    var matchedTransfers = 0
    var deposits: [(date: String, amount: Decimal)] = []
    for line in lines[(opening.index + 1)..<closing.index] {
        if let item = regexFirst(line, row) {
            guard carried == nil, item[2] == String(year.suffix(2)) || (item[2].isEmpty && !yearless.isEmpty) else {
                throw olbError("Auszugsjahr oder Seitenübertrag sind nicht eindeutig.")
            }
            let booking = try importDate(item[1] + year)
            let value = try importDate(item[3] + year)
            let amount = try olbSigned(item[5], item[6])
            guard booking.hasPrefix(month), value.hasPrefix(month), booking <= cutoff, value <= cutoff, amount != 0 else {
                throw olbError("Buchungstag, Wertstellung oder Betrag passen nicht zum Auszug.")
            }
            balance += amount
            switch item[4] {
            case "DA-GUTSCHR", "GUTSCHRIFT", "CORE-LA-EV EINGANG VORBEHALTEN":
                guard amount > 0 else { throw olbError("Das Vorzeichen passt nicht zur Gutschrift.") }
                deposits.append((value, amount))
            case "WERTPAPIERE":
                // This cash movement is the offset for a separate securities statement.
                break
            case "WP-ZINS/DIV":
                guard amount > 0 else { throw olbError("Das Vorzeichen passt nicht zur Ausschüttung.") }
            default:
                throw olbError("Ein Kontoumsatz ist keinem belegten Vorgang zugeordnet.")
            }
        } else if let carry = regexFirst(line, checkpoint) {
            let value = try olbSigned(carry[2], carry[3])
            guard value == balance else { throw olbError("Der Seitenübertrag stimmt nicht mit den Umsätzen überein.") }
            if carry[1].isEmpty {
                guard carried == value else { throw olbError("Der übernommene Seitensaldo stimmt nicht überein.") }
                carried = nil
                matchedTransfers += 1
            } else {
                guard carried == nil, Int(carry[1]) == matchedTransfers + 2 else {
                    throw olbError("Der Seitenübertrag ist mehrdeutig.")
                }
                carried = value
            }
        } else if regexFirst(line, "^\(short)(?:[0-9]{2})? \(short)") != nil {
            throw olbError("Eine datierte Umsatzzeile ist nicht eindeutig lesbar.")
        }
    }
    guard carried == nil, matchedTransfers == pages.count - 1, !deposits.isEmpty,
        try balance == olbSigned(closing.fields[1], closing.fields[2]) else {
        throw olbError("Umsätze, Seitenüberträge und Endsaldo stimmen nicht überein.")
    }
    for item in deposits {
        try appendImportTransaction(&result, context, type: "DEPOSIT", date: item.date,
            amount: decimalString(item.amount), currency: "EUR")
    }
}

private func olbSigned(_ value: String, _ sign: String) throws -> Decimal {
    let amount = try olbDecimal(value)
    return sign == "-" ? -amount : amount
}
