import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Statement rules based on BundesschatzPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

private let bundesschatzTitle =
    #"^[\t ]*(Kontoauszug|Ein- und Auszahlungen) Bundesschatz(?: +Bundes(?:schatz)?)?[\t ]*$"#
private let bundesschatzDay = #"[0-9]{2}\.[0-9]{2}\.[0-9]{4}"#
private let bundesschatzAmount = #"(?:[0-9]+|[0-9]{1,3}(?:\.[0-9]{3})+),[0-9]{2}"#
private let bundesschatzIBAN = #"[A-Z]{2}[0-9]{2}(?:[ ]?[A-Z0-9]){11,30}"#

func isBundesschatzDocument(_ raw: String) -> Bool {
    regexFirst(String(raw.prefix(4_096)), bundesschatzTitle, options: .anchorsMatchLines) != nil
}

func parseBundesschatzPDF(_ raw: String, context: ImportContext) -> ImportPreview {
    var result = ImportPreview(source: "Bundesschatz")
    do {
        let lines = raw.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\u{00a0}", with: " ")
            .precomposedStringWithCanonicalMapping.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard lines.allSatisfy({ $0.utf8.count <= 4_096 }) else {
            throw bundesschatzError("Eine ausgelesene Zeile ist zu lang.")
        }
        let titles = lines.compactMap { regexFirst($0, bundesschatzTitle) }
        guard titles.count == 1 else {
            throw bundesschatzError("Belegtitel fehlt oder ist mehrfach vorhanden.")
        }
        let interest = titles[0][1] == "Kontoauszug"
        let currencyPattern = #"^Währung: ([A-Z]{3}) Erstellt am: .+$"#
        let currencies = lines.compactMap { regexFirst($0, currencyPattern)?[1] }
        guard currencies == ["EUR"] else {
            throw bundesschatzError("Genau eine EUR-Währungsangabe im Belegkopf erwartet.")
        }
        let header = interest
            ? #"^Produkt Erwerb Fälligkeit Kapital Zinssatz Zinsen Steuer- Steuer Zinsen Gesamt Abgerechnet$"#
            : #"^Datum Art Betrag(?: IBAN)?$"#
        let headings = lines.indices.filter { regexFirst(lines[$0], header) != nil }
        guard headings.count == 1, let start = headings.first else {
            throw bundesschatzError("Buchungstabelle fehlt oder ist mehrfach vorhanden.")
        }
        let periodPattern = "^Konto: .+ Zeitraum: (\(bundesschatzDay)) - (\(bundesschatzDay))$"
        let periods = lines[..<start].compactMap { regexFirst($0, periodPattern) }
        guard periods.count == 1 else {
            throw bundesschatzError("Abrechnungszeitraum fehlt oder ist mehrdeutig.")
        }
        let firstDay = try importDate(periods[0][1])
        let lastDay = try importDate(periods[0][2])
        guard firstDay <= lastDay else {
            throw bundesschatzError("Abrechnungszeitraum ist widersprüchlich.")
        }

        var rows: [String] = []
        var pageEnd = false
        for line in lines.dropFirst(start + 1) {
            if interest && line == "p.a. satz netto netto" && rows.isEmpty { continue }
            if regexFirst(line, #"^Seite 1 / 1$"#) != nil && !pageEnd {
                pageEnd = true
                continue
            }
            guard !pageEnd else {
                throw bundesschatzError("Weitere Zeilen nach dem Seitenende.")
            }
            rows.append(line)
        }
        guard pageEnd, !rows.isEmpty else {
            throw bundesschatzError("Buchungstabelle ist leer oder endet vor dem Seitenabschluss.")
        }
        if interest {
            for row in rows {
                try Task.checkCancellation()
                try appendBundesschatzInterest(row, period: firstDay...lastDay, context: context, result: &result)
            }
            if result.transactions.isEmpty {
                result.warnings.append("Der Bundesschatz-Kontoauszug enthält noch keine abgerechneten Zinsen.")
            }
        } else {
            try appendBundesschatzTransfers(rows, period: firstDay...lastDay, context: context, result: &result)
        }
    } catch {
        result.transactions = []
        result.warnings = []
        result.errors.append(error.localizedDescription)
    }
    return result
}

private func appendBundesschatzTransfers(
    _ rows: [String], period: ClosedRange<String>, context: ImportContext,
    result: inout ImportPreview
) throws {
    let start = "^(\(bundesschatzDay)) (Einzahlung|Auszahlung) "
    let amount = "(-?\(bundesschatzAmount))"
    let iban = "(\(bundesschatzIBAN))"
    let firstAmount = start + amount + " " + iban + "$"
    let lastAmount = start + iban + " " + amount + "$"
    var entries: [(date: String, type: String, amount: String, note: String)] = []
    var laterFormat: [(date: String, type: String, amount: String, note: String)] = []
    for row in rows {
        try Task.checkCancellation()
        let legacy = regexFirst(row, firstAmount)
        guard let match = legacy ?? regexFirst(row, lastAmount) else {
            throw bundesschatzError("Eine Zahlungszeile passt zu keinem geprüften Format.")
        }
        let date = try importDate(match[1])
        let printedAmount = legacy == nil ? match[4] : match[3]
        let note = legacy == nil ? match[3] : match[4]
        let value = decimalValue(try importNumber(printedAmount, locale: "de", precision: 2))
        let deposit = match[2] == "Einzahlung"
        guard period.contains(date), value != 0, (value > 0) == deposit else {
            throw bundesschatzError("Datum, Betrag oder Vorzeichen der Zahlung widerspricht dem Beleg.")
        }
        let entry = (date, deposit ? "DEPOSIT" : "REMOVAL", decimalString(abs(value)), note)
        if legacy == nil { laterFormat.append(entry) } else { entries.append(entry) }
    }
    // PP processes the two table layouts in separate blocks.
    for entry in entries + laterFormat {
        try appendImportTransaction(
            &result, context, type: entry.type, date: entry.date, amount: entry.amount,
            currency: "EUR", note: entry.note)
    }
}

private func appendBundesschatzInterest(
    _ row: String, period: ClosedRange<String>, context: ImportContext,
    result: inout ImportPreview
) throws {
    let amount = "(\(bundesschatzAmount))"
    let rate = #"[0-9]+(?:,[0-9]+)? *%"#
    let pattern = "^(.+?) (\(bundesschatzDay)) (\(bundesschatzDay)) \(amount) \(rate) \(amount) \(rate) "
        + "\(amount) \(amount) \(amount) (ja|nein)$"
    guard let match = regexFirst(row, pattern) else {
        throw bundesschatzError("Eine Zeile der Zinstabelle ist unvollständig oder unbekannt.")
    }
    let start = try importDate(match[2])
    let maturity = try importDate(match[3])
    let values = try match[4...8].map { decimalValue(try importNumber($0, locale: "de", precision: 2)) }
    let principal = values[0], gross = values[1], tax = values[2], net = values[3], total = values[4]
    guard start <= maturity, gross - tax == net, principal + net == total else {
        throw bundesschatzError("Fälligkeit, Nettozins, Steuer oder Gesamtsumme widersprechen dem Beleg.")
    }
    guard match[9] == "ja" else { return }
    guard period.contains(maturity) else {
        throw bundesschatzError("Abgerechnete Zinsen liegen außerhalb des Belegzeitraums.")
    }
    let note = "\(match[2]) - \(match[3]) (\(match[1]))"
    let unit = TransactionUnit(type: "TAX", amount: decimalString(tax), currency: "EUR")
    try appendImportTransaction(
        &result, context, type: "INTEREST", date: maturity, amount: decimalString(net),
        currency: "EUR", units: [unit], note: note)
}

private func bundesschatzError(_ message: String) -> PortfolioIOError {
    .invalid("Bundesschatz: " + message)
}
