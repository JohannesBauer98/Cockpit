import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Layout and transaction order based on ABNAMROGroupPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

private let abnDay = #"[0-9]{2}\.[0-9]{2}\.[0-9]{4}"#
private let abnMoney = #"(?:[0-9]+|[0-9]{1,3}(?:\.[0-9]{3})+),[0-9]{2}"#
private let abnIssuer = "ABN AMRO Bank N.V."

func isABNAMRODocument(_ raw: String) -> Bool {
    guard raw.contains(abnIssuer) else { return false }
    let header = String(raw.prefix(4_096))
    return regexFirst(header, #"^Kontoauszug\s*$"#, options: .anchorsMatchLines) != nil
        && regexFirst(header, #"^Tagesgeldkonto\b"#, options: .anchorsMatchLines) != nil
}

func parseABNAMROPDF(_ raw: String, context: ImportContext) -> ImportPreview {
    var result = ImportPreview(source: "ABN AMRO Group / MoneYou")
    do {
        let lines = raw.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\u{00a0}", with: " ")
            .replacingOccurrences(of: "a¨", with: "ä")
            .replacingOccurrences(of: "u¨", with: "ü")
            .precomposedStringWithCanonicalMapping.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let starts = lines.indices.filter { lines[$0] == "Kontoauszug" }
        guard isABNAMRODocument(raw), !starts.isEmpty, starts.count <= 999,
            lines.allSatisfy({ $0.utf8.count <= 4_096 })
        else {
            throw abnError("Absender oder Seitenbestand ist nicht eindeutig.")
        }
        var bookings: [ABNAMROBooking] = []
        var statementAccount: String?
        var previousBalance: Decimal?
        for (offset, start) in starts.enumerated() {
            try Task.checkCancellation()
            let end = offset + 1 < starts.count ? starts[offset + 1] : lines.count
            let page = Array(lines[(start + 1)..<end])
            let parsed = try readABNAMROPage(page, number: offset + 1, last: offset + 1 == starts.count)
            guard statementAccount == nil || statementAccount == parsed.account,
                previousBalance == nil || previousBalance == parsed.opening
            else {
                throw abnError("Kontonummer oder Seitensaldo wechselt innerhalb des Auszugs.")
            }
            bookings += parsed.bookings
            statementAccount = parsed.account
            previousBalance = parsed.closing
        }
        guard !bookings.isEmpty else { throw abnError("Keine unterstützte Kontobuchung gefunden.") }
        // The original parser outputs deposits, withdrawals, and interest in separate blocks.
        for type in ["DEPOSIT", "REMOVAL", "INTEREST"] {
            for row in bookings where row.type == type {
                try appendImportTransaction(
                    &result, context, type: type, date: row.date, amount: decimalString(row.amount), currency: "EUR")
            }
        }
    } catch {
        result.transactions = []
        result.errors.append(error.localizedDescription)
    }
    return result
}

private struct ABNAMROBooking {
    let date: String
    let counterparty: String
    let type: String
    let amount: Decimal
}

private func readABNAMROPage(
    _ lines: [String], number: Int, last: Bool
) throws -> (account: String, opening: Decimal, closing: Decimal, bookings: [ABNAMROBooking]) {
    let markers = lines.prefix(4).compactMap { regexFirst($0, #"^.+ ([0-9]{4})( \*)?$"#) }
    guard markers.count == 1, Int(markers[0][1]) == number, !markers[0][2].isEmpty == last,
        lines.contains(where: { $0.hasPrefix(abnIssuer) }),
        lines.contains("datum stellung von/nach Konto Buchungstext Belastungen Gutschriften")
    else {
        throw abnError("Auszugsseite \(number) fehlt, ist doppelt oder unvollständig.")
    }
    let accountPattern = "^([0-9]{8} - [0-9]+|DE[0-9]{20}) (\(abnMoney)) (?:\(abnDay) )?Saldo (\(abnMoney))$"
    let summaryPattern = "^Tagesgeldkonto(?: \\(alle Beträge in ([A-Z]{3})\\))? (\(abnMoney)) (\(abnDay)) (\(abnMoney))$"
    let countPattern = "^(?:\(abnMoney) )?([0-9]{3}) ([0-9]{3})$"
    let account = try abnField(lines, accountPattern, "Kontonummer und Anfangssaldo")
    let summary = try abnField(lines, summaryPattern, "Tagesgeldsumme und Endsaldo")
    let counts = try abnField(lines, countPattern, "Anzahl Belastungen und Gutschriften")
    guard summary[1].isEmpty || summary[1] == "EUR" else {
        throw abnError("Geprüft sind EUR-Tagesgeldkontoauszüge.")
    }
    _ = try importDate(summary[3])
    let opening = try abnDecimal(account[3])
    let closing = try abnDecimal(summary[4])
    let printedDebits = try abnDecimal(account[2])
    let printedCredits = try abnDecimal(summary[2])

    let rowPattern = "^(\(abnDay)) (\(abnDay)) ([A-Z0-9-]+) (.+?) +(\(abnMoney))$"
    let datedPattern = "^\(abnDay) "
    var bookings: [ABNAMROBooking] = []
    var credits: [Decimal] = []
    var debits: [Decimal] = []
    var taxes: [ABNAMROBooking] = []
    for line in lines where regexFirst(line, datedPattern) != nil {
        guard let row = regexFirst(line, rowPattern) else {
            throw abnError("Unbekannte oder abgeschnittene Buchungszeile auf Seite \(number).")
        }
        _ = try importDate(row[1])
        let date = try importDate(row[2])
        let amount = try abnDecimal(row[5])
        guard amount > 0 else { throw abnError("Buchungsbetrag muss positiv sein.") }
        let type: String
        switch row[4] {
        case "Zahlungseingang", "Rückzahlung Ihres Festgeldes": type = "DEPOSIT"
        case "Zahlungsausgang", "Abschluss eines Festgeldes": type = "REMOVAL"
        case "Ihre Zinsabrechnung", "Ihre Tagesgeldzinsen", "Zinszahlung Festgeld": type = "INTEREST"
        case "Abgeltungssteuer", "Solidaritätszuschlag", "Kirchensteuer": type = "TAXES"
        default: throw abnError("Nicht unterstützte Buchungsart auf Seite \(number).")
        }
        let booking = ABNAMROBooking(date: date, counterparty: row[3], type: type, amount: amount)
        if ["DEPOSIT", "INTEREST"].contains(type) { credits.append(amount) } else { debits.append(amount) }
        if type == "TAXES" { taxes.append(booking) } else { bookings.append(booking) }
    }
    guard Int(counts[1]) == debits.count, Int(counts[2]) == credits.count,
        debits.reduce(0, +) == printedDebits, credits.reduce(0, +) == printedCredits,
        opening + printedCredits - printedDebits == closing
    else {
        throw abnError("Buchungsanzahl, Belastung, Gutschrift oder Saldo stimmt auf Seite \(number) nicht.")
    }
    if !taxes.isEmpty {
        guard taxes.allSatisfy({ tax in
            bookings.filter { $0.type == "INTEREST" && $0.date == tax.date && $0.counterparty == tax.counterparty }.count == 1
        }) else {
            throw abnError("Steuerbelastung ist keiner eindeutigen Zinsbuchung zugeordnet.")
        }
        // The PP adapter preserves the full interest amount as an account transaction.
        // An attached TAX unit would miss the debit printed in the balance.
        throw abnError("Separat belastete Zinssteuern widersprechen dem PP-Buchungsbetrag und dem Auszugssaldo.")
    }
    return (account[1], opening, closing, bookings)
}

private func abnField(_ lines: [String], _ pattern: String, _ label: String) throws -> [String] {
    let rows = lines.compactMap { regexFirst($0, pattern) }
    guard rows.count == 1 else { throw abnError("\(label) fehlt oder ist mehrdeutig.") }
    return rows[0]
}

private func abnDecimal(_ value: String) throws -> Decimal {
    decimalValue(try importNumber(value, locale: "de", precision: 2))
}

private func abnError(_ message: String) -> PortfolioIOError {
    .invalid("ABN AMRO / MoneYou: " + message)
}
