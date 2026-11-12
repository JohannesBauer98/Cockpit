import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Account statement and year assignment based on Bank99PDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

private let bank99Number = #"[0-9][0-9.,]*"#
private let bank99DayMonth = #"[0-9]{2}\.[0-9]{2}"#
private let bank99FullDate = bank99DayMonth + #"\.[0-9]{4}"#
private let bank99Issuer = #"^bank99 AG, Sitz Wien\b.*\bKONTOAUSZUG$"#
private let bank99Table = "Datum Buchungstext Wert Betrag"

private struct Bank99Row {
    let type: String
    let date: String
    let amount: Decimal
    var note: String?
    var units: [TransactionUnit] = []
}

func isBank99Document(_ raw: String) -> Bool {
    raw.contains("bank99") &&
        regexFirst(bank99Text(raw), bank99Issuer, options: .anchorsMatchLines) != nil
}

func parseBank99PDF(_ raw: String, context: ImportContext) -> ImportPreview {
    let source = "bank99 AG"
    do {
        let text = bank99Text(raw)
        guard regexFirst(text, bank99Issuer, options: .anchorsMatchLines) != nil else {
            throw bank99Error("Absender oder Kontoauszugstitel fehlt.")
        }
        let statementDates = Set(regexMatches(text, "^Handelsgericht .* vom (" + bank99FullDate +
            ")$", options: .anchorsMatchLines).map { $0[1] })
        guard statementDates.count == 1, let rawEnd = statementDates.first else {
            throw bank99Error("Das Auszugsdatum fehlt oder ist widersprüchlich.")
        }
        let end = try importDate(rawEnd)
        let open = try bank99One(text, "^Alter Saldo per (" + bank99FullDate + ") (" +
            bank99Number + "-?)$", "Anfangssaldo")
        let start = try importDate(open[1])
        guard start <= end else { throw bank99Error("Der Auszugszeitraum ist widersprüchlich.") }

        let closingHeader = try bank99One(text, "^Neuer Saldo zu Ihren Gunsten\\n.+ ([A-Z]{3}) (" +
            bank99Number + "-?)$", "Währung und Endsaldo")
        let currency = try importCurrency(closingHeader[1])
        guard !context.accountId.isEmpty, context.accountCurrency == nil || context.accountCurrency == currency else {
            throw bank99Error("Wähle ein Verrechnungskonto in \(currency).")
        }

        let lines = text.components(separatedBy: "\n")
        guard let firstTable = lines.firstIndex(of: bank99Table) else { throw bank99Error("Buchungstabelle fehlt.") }
        let activity = lines.dropFirst(firstTable + 1)
        let starts = activity.indices.filter {
            regexFirst(activity[$0], "^" + bank99DayMonth + "(?: |$)") != nil
        }
        guard !starts.isEmpty else { throw bank99Error("Buchungstabelle ist leer.") }
        var rows: [Bank99Row] = []
        for (offset, index) in starts.enumerated() {
            try Task.checkCancellation()
            let following = offset + 1 < starts.count ? starts[offset + 1] : lines.endIndex
            let block = lines[(index + 1)..<following].prefix { line in
                line != bank99Table && !line.hasPrefix("Neuer Saldo zu Ihren Gunsten")
                    && !line.hasPrefix("IBAN BIC Filiale Auszug Blatt/Gesamt")
            }
            rows.append(try bank99Row(activity[index], details: block.joined(separator: "\n"),
                start: start, end: end, currency: currency))
        }

        let credit = try bank99One(text, "^Summe der Gutschriften (" + bank99Number + ")$", "Summe der Gutschriften")
        let debit = try bank99One(text, "^Summe der Lastschriften (" + bank99Number + ")-?$", "Summe der Lastschriften")
        let closingFooter = try bank99One(text, "^Neuer Saldo zu Ihren Gunsten (" + bank99Number + "-?)$", "Endsaldo der Buchungstabelle")
        let bookedCredit = rows.filter { $0.type != "REMOVAL" }.reduce(Decimal.zero) { $0 + $1.amount }
        let bookedDebit = rows.filter { $0.type == "REMOVAL" }.reduce(Decimal.zero) { $0 + $1.amount }
        let closing = try bank99Amount(closingHeader[2])
        guard try bank99Amount(credit[1]) == bookedCredit, try bank99Amount(debit[1]) == bookedDebit,
              try bank99Amount(closingFooter[1]) == closing,
              try bank99Amount(open[2]) + bookedCredit - bookedDebit == closing else {
            throw bank99Error("Einzelbuchungen, Summen oder Salden stimmen nicht überein.")
        }

        var preview = ImportPreview(source: source)
        for type in ["DEPOSIT", "REMOVAL", "INTEREST"] {
            for row in rows where row.type == type {
                try appendImportTransaction(&preview, context, type: row.type, date: row.date,
                    amount: decimalString(row.amount), currency: currency, units: row.units, note: row.note)
            }
        }
        return preview
    } catch {
        var preview = ImportPreview(source: source)
        preview.errors = [error.localizedDescription]
        return preview
    }
}

private func bank99Text(_ raw: String) -> String {
    raw.components(separatedBy: .newlines)
        .map { $0.replacingOccurrences(of: #"\h+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces).precomposedStringWithCanonicalMapping }
        .filter { !$0.isEmpty }
        .joined(separator: "\n")
}

private func bank99Error(_ message: String) -> PortfolioIOError { .invalid("bank99: " + message) }

private func bank99One(_ text: String, _ pattern: String, _ label: String) throws -> [String] {
    let rows = regexMatches(text, pattern, options: .anchorsMatchLines)
    guard rows.count == 1 else { throw bank99Error(label + " fehlt oder ist mehrdeutig.") }
    return rows[0]
}

private func bank99Amount(_ raw: String) throws -> Decimal {
    let signed = raw.hasSuffix("-") ? "-" + String(raw.dropLast()) : raw
    return decimalValue(try importNumber(signed, locale: "de", precision: 2))
}

private func bank99Date(_ raw: String, end: String) throws -> String {
    guard let month = Int(raw.suffix(2)), let closingMonth = Int(end.dropFirst(5).prefix(2)),
          let closingYear = Int(end.prefix(4)), (1...12).contains(month)
    else { throw bank99Error("Das Buchungsdatum ist ungültig.") }
    let year = closingYear - (month > closingMonth ? 1 : 0)
    return try importDate(raw + "." + String(format: "%04d", year))
}

private func bank99Row(
    _ line: String, details: String, start: String, end: String, currency: String
) throws -> Bank99Row {
    guard let booking = regexFirst(line, "^(" + bank99DayMonth + ") (.+) (" +
        bank99DayMonth + ") (" + bank99Number + ")(-?)$") else {
        throw bank99Error("Eine Buchungszeile ist unvollständig.")
    }
    let date = try bank99Date(booking[1], end: end)
    _ = try bank99Date(booking[3], end: end)
    let amount = try bank99Amount(booking[4])
    guard start <= date, date <= end, amount > 0 else {
        throw bank99Error("Buchungsdatum oder Betrag liegt außerhalb des belegten Auszugs.")
    }

    let label = booking[2]
    let outgoing = booking[5] == "-"
    if label.hasPrefix("Realisat") {
        guard label == "Realisat", !outgoing else { throw bank99Error("Die Zinsbuchung ist nicht eindeutig.") }
        let gross = try bank99One(details, "^Habenzinsen (" + bank99Number + ")$", "Habenzinsen")
        let bonus = try bank99InterestAmount(details, label: "Bonus")
        let tax = try bank99InterestAmount(details, label: "KESt", suffix: "-")
        guard try bank99Amount(gross[1]) + (bonus ?? 0) - (tax ?? 0) == amount else {
            throw bank99Error("Zinsen, Bonus und KESt ergeben nicht den Nettobetrag.")
        }
        let units = tax.map { [TransactionUnit(type: "TAX", amount: decimalString($0), currency: currency)] } ?? []
        return Bank99Row(type: "INTEREST", date: date, amount: amount, units: units)
    }
    if outgoing {
        return Bank99Row(type: "REMOVAL", date: date, amount: amount,
            note: label.hasPrefix("IBAN: ") ? label : nil)
    }
    let notes = regexMatches(details, "^IBAN: .+$", options: .anchorsMatchLines)
    guard notes.count <= 1 else { throw bank99Error("Mehrere IBAN-Hinweise zu einer Buchung.") }
    return Bank99Row(type: "DEPOSIT", date: date, amount: amount, note: notes.first?[0])
}

private func bank99InterestAmount(_ text: String, label: String, suffix: String = "") throws -> Decimal? {
    let lines = regexMatches(text, "^" + label + "(?: |$).*$", options: .anchorsMatchLines)
    guard !lines.isEmpty else { return nil }
    guard lines.count == 1, let row = regexFirst(lines[0][0], "^" + label + " (" + bank99Number +
        ")" + suffix + "$") else { throw bank99Error("Die Zinskomponente \(label) ist widersprüchlich.") }
    return try bank99Amount(row[1])
}
