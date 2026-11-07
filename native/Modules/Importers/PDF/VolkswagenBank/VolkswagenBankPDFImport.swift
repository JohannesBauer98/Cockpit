import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Statement structure based on VolkswagenBankPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

private let volkswagenIssuer = #"^Volkswagen Bank\s*·\s*38093\s+Braunschweig$"#
private let volkswagenHeading = #"^Kontoauszug / Saldenmitteilung(?:\s|$)"#
private let volkswagenDay = #"[0-9]{2}\.[0-9]{2}\.[0-9]{4}"#
private let volkswagenRow = "^([0-9]+)\\s+(\(volkswagenDay))\\s+(.+?)\\s+(\(volkswagenDay))\\s+(-?[0-9.,]+)$"

private enum VolkswagenInterestTax: String, CaseIterable {
    case income = "Abgeltungsteuer"
    case solidarity = "Solidaritätszuschlag"
    case church = "Kirchensteuer"
}

private struct VolkswagenPosting {
    let date: String
    let amount: Decimal
}

private struct VolkswagenInterest {
    let bookingDate: String
    let posting: VolkswagenPosting
    var taxes: [VolkswagenInterestTax: Decimal] = [:]
}

private func volkswagenLines(_ raw: String) -> [String] {
    raw.precomposedStringWithCanonicalMapping.components(separatedBy: .newlines)
        .map { $0.trimmingCharacters(in: .whitespaces) }
}

func isVolkswagenBankDocument(_ raw: String) -> Bool {
    guard raw.contains("Volkswagen Bank"), raw.contains("Kontoauszug / Saldenmitteilung") else {
        return false
    }
    let lines = volkswagenLines(raw)
    return lines.contains { regexFirst($0, volkswagenIssuer) != nil }
        && lines.contains { regexFirst($0, volkswagenHeading) != nil }
}

func parseVolkswagenBankPDF(_ raw: String, context: ImportContext) -> ImportPreview {
    var result = ImportPreview(source: "Volkswagen Bank")
    do {
        let lines = volkswagenLines(raw)
        let headers = lines.indices.filter { regexFirst(lines[$0], volkswagenHeading) != nil }
        let starts = lines.indices.filter { lines[$0].hasPrefix("Alter Kontostand in ") }
        let ends = lines.indices.filter { lines[$0].hasPrefix("Neuer Kontostand in ") }
        guard lines.contains(where: { regexFirst($0, volkswagenIssuer) != nil }),
            headers.count == 1, starts.count == 1, ends.count == 1,
            headers[0] < starts[0], starts[0] < ends[0]
        else { throw volkswagenInvalid("Auszug und Anfangs- oder Endsaldo sind nicht eindeutig.") }

        let start = starts[0], end = ends[0]
        let pattern = #"Kontostand in EUR:\s*(-?[0-9.,]+)$"#
        guard let opening = regexFirst(lines[start], pattern), let closing = regexFirst(lines[end], pattern) else {
            throw volkswagenInvalid("Auszug ist nicht eindeutig in EUR ausgestellt.")
        }
        var balance = try volkswagenMoney(opening[1])
        var deposits: [VolkswagenPosting] = []
        var removals: [VolkswagenPosting] = []
        var interest: [VolkswagenInterest] = []
        var priorRowNumber: Int?
        var canAttachTax = false
        for line in lines[(start + 1)..<end] where regexFirst(line, #"^[0-9]+\s+[0-9]"#) != nil {
            try Task.checkCancellation()
            guard let row = regexFirst(line, volkswagenRow), let number = Int(row[1]), number > 0,
                priorRowNumber.map({ number - 1 == $0 }) ?? true
            else { throw volkswagenInvalid("Buchungszeile ist unvollständig oder ihre Nummer fehlt.") }
            priorRowNumber = number
            let bookingDate = try importDate(row[2])
            let date = try importDate(row[4])
            let amount = try volkswagenMoney(row[5])
            balance += amount
            switch row[3] {
            case "Gutschrift", "Gutschrift Echtzeit":
                guard amount > 0 else { throw volkswagenInvalid("Gutschrift ohne positiven Betrag.") }
                deposits.append(VolkswagenPosting(date: date, amount: amount))
                canAttachTax = false
            case "Belastung", "Telebanking Belastung":
                guard amount < 0 else { throw volkswagenInvalid("Belastung ohne negatives Vorzeichen.") }
                removals.append(VolkswagenPosting(date: date, amount: -amount))
                canAttachTax = false
            case "Habenzinsen":
                guard amount > 0 else { throw volkswagenInvalid("Habenzinsen ohne positiven Betrag.") }
                interest.append(VolkswagenInterest(
                    bookingDate: bookingDate, posting: VolkswagenPosting(date: date, amount: amount)))
                canAttachTax = true
            default:
                guard let tax = VolkswagenInterestTax(rawValue: row[3]), canAttachTax,
                    let index = interest.indices.last, interest[index].bookingDate == bookingDate,
                    interest[index].posting.date == date, interest[index].taxes[tax] == nil,
                    amount < 0
                else { throw volkswagenInvalid("Buchungsart oder Zinssteuer ist nicht eindeutig zugeordnet.") }
                interest[index].taxes[tax] = -amount
            }
        }
        guard priorRowNumber != nil, try balance == volkswagenMoney(closing[1]) else {
            throw volkswagenInvalid("Buchungsbeträge stimmen nicht mit dem Endsaldo überein.")
        }
        // The original parser outputs credits, debits, and interest transactions in separate groups.
        for (type, postings) in [("DEPOSIT", deposits), ("REMOVAL", removals)] {
            for posting in postings {
                try appendImportTransaction(
                    &result, context, type: type, date: posting.date,
                    amount: decimalString(posting.amount), currency: "EUR")
            }
        }
        for item in interest {
            let amounts = VolkswagenInterestTax.allCases.compactMap { item.taxes[$0] }
            let net = item.posting.amount - amounts.reduce(Decimal.zero, +)
            guard net > 0 else { throw volkswagenInvalid("Steuerabzüge erreichen oder übersteigen die Zinsen.") }
            let units = amounts.map { TransactionUnit(type: "TAX", amount: decimalString($0), currency: "EUR") }
            try appendImportTransaction(
                &result, context, type: "INTEREST", date: item.posting.date,
                amount: decimalString(net), currency: "EUR", units: units)
        }
    } catch {
        result.transactions.removeAll()
        result.errors.append(error.localizedDescription)
    }
    return result
}

private func volkswagenMoney(_ value: String) throws -> Decimal {
    decimalValue(try importNumber(value, locale: "de", precision: 2))
}

private func volkswagenInvalid(_ message: String) -> PortfolioIOError {
    .invalid("Volkswagen Bank: " + message)
}
