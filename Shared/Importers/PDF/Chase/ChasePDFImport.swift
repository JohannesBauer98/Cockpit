import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Statement structure based on ChasePDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

private let chaseHeading = #"^Kontoauszug [–—-] Chase Tagesgeld$"#
private let chaseDate = #"^([0-9]{1,2})\. ([\p{L}]+)\.? ([0-9]{4}) (.+)$"#
private let chaseAmount = #"[0-9.,]+"#
private let chaseMonths = [
    "Jan": 1, "Januar": 1, "Feb": 2, "Februar": 2, "Mär": 3, "März": 3,
    "Apr": 4, "April": 4, "Mai": 5, "Jun": 6, "Juni": 6, "Jul": 7, "Juli": 7,
    "Aug": 8, "August": 8, "Sep": 9, "Sept": 9, "September": 9,
    "Okt": 10, "Oktober": 10, "Nov": 11, "November": 11, "Dez": 12, "Dezember": 12,
]

private enum ChaseInterestTax: String, CaseIterable {
    case income = "Kapitalertragsteuer"
    case solidarity = "Solidaritätszuschlag"
    case church = "Kirchensteuer"
}

private struct ChasePosting {
    let type: String
    let date: String
    let amount: Decimal
    let note: String?
    var units: [TransactionUnit] = []
}

private func chaseLines(_ raw: String) -> [String] {
    raw.precomposedStringWithCanonicalMapping.components(separatedBy: .newlines)
        .map { $0.trimmingCharacters(in: .whitespaces) }
}

func isChaseDocument(_ raw: String) -> Bool {
    raw.contains("J.P. Morgan SE") && raw.contains("Chase Tagesgeld")
        && chaseLines(raw).contains { regexFirst($0, chaseHeading) != nil }
}

func parseChasePDF(_ raw: String, context: ImportContext) -> ImportPreview {
    var result = ImportPreview(source: "J.P. Morgan SE (Chase)")
    do {
        let lines = chaseLines(raw)
        guard raw.contains("J.P. Morgan SE"), lines.filter({ regexFirst($0, chaseHeading) != nil }).count == 1 else {
            throw chaseInvalid("Tagesgeldauszug und Absender sind nicht eindeutig.")
        }
        let tables = lines.indices.filter {
            regexFirst(lines[$0], #"^Datum\s+Beschreibung\s+Betrag\s+Kontostand$"#) != nil
        }
        guard tables.count == 1 else { throw chaseInvalid("Transaktionstabelle fehlt oder ist mehrdeutig.") }
        let table = tables[0]
        let opening = try chaseSummary(lines[..<table], "Startsaldo", sign: "-?")
        let ending = try chaseSummary(lines[..<table], "Endsaldo", sign: "-?")
        let credits = try chaseSummary(lines[..<table], "Kontogutschriften", sign: "\\+")
        let debits = try chaseSummary(lines[..<table], "Kontobelastungen", sign: "-")
        let pageEnd = lines.indices.dropFirst(table + 1).first {
            regexFirst(lines[$0], #"^Seite [0-9]+ von [0-9]+$"#) != nil
        } ?? lines.count
        let body = lines[(table + 1)..<pageEnd]
        let dated = body.indices.filter { regexFirst(body[$0], #"^[0-9]{1,2}\. "#) != nil }
        guard !dated.isEmpty else { throw chaseInvalid("Keine Buchungszeilen gefunden.") }

        var running = opening
        var cash: [ChasePosting] = []
        var interest: [ChasePosting] = []
        var positive = Decimal.zero
        var negative = Decimal.zero
        var sawOpening = false
        var sawClosing = false
        for (offset, index) in dated.enumerated() {
            try Task.checkCancellation()
            guard !sawClosing, let row = regexFirst(body[index], chaseDate),
                let day = Int(row[1]), let month = chaseMonths[row[2]]
            else { throw chaseInvalid("Datum oder Reihenfolge der Buchungszeilen ist ungültig.") }
            let date = try importDate(row[3] + String(format: "-%02d-%02d", month, day))
            let next = offset + 1 < dated.count ? dated[offset + 1] : body.endIndex
            let details = body[(index + 1)..<next].filter { !$0.isEmpty }

            if row[4] == "Kontoeröffnung" {
                guard !sawOpening, cash.isEmpty, interest.isEmpty else {
                    throw chaseInvalid("Kontoeröffnung steht außerhalb des Auszugsanfangs.")
                }
                continue
            }
            if let start = regexFirst(row[4], "^Startsaldo (-?\(chaseAmount)) €$") {
                guard !sawOpening, cash.isEmpty, interest.isEmpty,
                    try chaseMoney(start[1]) == opening
                else { throw chaseInvalid("Anfangssaldo der Tabelle widerspricht der Übersicht.") }
                sawOpening = true
                continue
            }
            if let end = regexFirst(row[4], "^Endsaldo (-?\(chaseAmount)) €$") {
                guard sawOpening, try chaseMoney(end[1]) == ending else {
                    throw chaseInvalid("Endsaldo der Tabelle widerspricht der Übersicht.")
                }
                sawClosing = true
                continue
            }
            guard sawOpening, let entry = regexFirst(
                row[4], "^(.+?) ([+-]\(chaseAmount)) € (-?\(chaseAmount)) €$")
            else { throw chaseInvalid("Unbekannte oder nicht in EUR ausgestellte Buchung.") }
            let amount = try chaseMoney(entry[2])
            running += amount
            guard amount != 0, try running == chaseMoney(entry[3]) else {
                throw chaseInvalid("Gedruckter Kontostand widerspricht der Buchungszeile.")
            }
            if amount > 0 { positive += amount } else { negative += amount }
            if entry[1] == "Zinsen", amount > 0 {
                let units = try chaseTaxes(details)
                interest.append(ChasePosting(type: "INTEREST", date: date, amount: amount, note: nil, units: units))
                continue
            }
            let incoming = entry[1].hasPrefix("Von ")
            let outgoing = entry[1].hasPrefix("An ")
            guard (incoming && amount > 0) || (outgoing && amount < 0),
                !details.contains("Steuerabzüge:")
            else { throw chaseInvalid("Buchungsart und Vorzeichen passen nicht zusammen.") }
            let ibans = details.indices.filter { details[$0].hasPrefix("IBAN: ") }
            guard ibans.count <= 1 else { throw chaseInvalid("Überweisungsreferenz ist mehrdeutig.") }
            let note = ibans.first.flatMap { $0 + 1 < details.count ? details[$0 + 1] : nil }
            cash.append(ChasePosting(
                type: incoming ? "DEPOSIT" : "REMOVAL", date: date, amount: abs(amount), note: note))
        }
        guard sawClosing, running == ending, positive == credits, negative == debits,
            !cash.isEmpty || !interest.isEmpty
        else { throw chaseInvalid("Buchungen stimmen nicht mit den Auszugssummen überein.") }

        // The original parser outputs deposits and withdrawals before interest transactions.
        for posting in cash + interest {
            try appendImportTransaction(
                &result, context, type: posting.type, date: posting.date,
                amount: decimalString(posting.amount), currency: "EUR",
                units: posting.units, note: posting.note)
        }
    } catch {
        result.transactions.removeAll()
        result.errors.append(error.localizedDescription)
    }
    return result
}

private func chaseSummary(_ lines: ArraySlice<String>, _ label: String, sign: String) throws -> Decimal {
    let amounts = lines.compactMap { regexFirst($0, "^\(label): (\(sign)\(chaseAmount)) €$") }
    guard amounts.count == 1 else { throw chaseInvalid("\(label) fehlt oder ist mehrdeutig.") }
    return try chaseMoney(amounts[0][1])
}

private func chaseTaxes(_ lines: [String]) throws -> [TransactionUnit] {
    guard !lines.isEmpty else { return [] }
    guard lines.first == "Steuerabzüge:", lines.count > 1 else {
        throw chaseInvalid("Steuerabzüge fehlen oder sind nicht eindeutig zugeordnet.")
    }
    var taxes: [ChaseInterestTax: Decimal] = [:]
    for line in lines.dropFirst() {
        guard let row = regexFirst(line, "^(\(chaseAmount)) € (.+)$") else {
            throw chaseInvalid("Steuerzeile ist unvollständig oder in anderer Währung.")
        }
        let label = row[2] == "Kapitalertragssteuer" ? "Kapitalertragsteuer" : row[2]
        guard let tax = ChaseInterestTax(rawValue: label), taxes[tax] == nil else {
            throw chaseInvalid("Steuerzeile ist unbekannt oder mehrfach vorhanden.")
        }
        taxes[tax] = try chaseMoney(row[1])
    }
    return ChaseInterestTax.allCases.compactMap { tax in
        taxes[tax].map { TransactionUnit(type: "TAX", amount: decimalString($0), currency: "EUR") }
    }
}

private func chaseMoney(_ raw: String) throws -> Decimal {
    decimalValue(try importNumber(raw, locale: "de", precision: 2))
}

private func chaseInvalid(_ reason: String) -> PortfolioIOError {
    .invalid("Chase: " + reason)
}
