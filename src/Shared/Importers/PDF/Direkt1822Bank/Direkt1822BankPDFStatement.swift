import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Account statements based on Direkt1822BankPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

private struct Direkt1822CashRow {
    let type: String
    let date: String
    let amount: Decimal
    let note: String
}

func parseDirekt1822Statement(_ lines: [String], context: ImportContext, result: inout ImportPreview) throws {
    let iban = #"DE(?: *[0-9]){20}"#
    let day = direkt1822Day
    let money = direkt1822Money
    let signed = "([+-]) *(\(money))"
    let ending = #"(?: *[€\u0080])? *\*$"#
    let detail = try direkt1822Field(lines, "^A: .+, IBAN (\(iban))$", "Kontodetail").fields
    let header = try direkt1822Field(lines, "^1822direkt Kontoauszug .+ Konto (\(iban)) Seite [0-9]+$", "Auszugsseite").fields
    let account = try direkt1822Field(lines, "^A (\(iban)) .+ \(signed)" + ending, "Kontoübersicht").fields
    guard [detail[1], header[1], account[1]].map({ $0.replacingOccurrences(of: " ", with: "") }).allSatisfy({
        $0 == detail[1].replacingOccurrences(of: " ", with: "")
    }) else { throw direkt1822Error("Kontoübersicht und Auszugsseite nennen unterschiedliche IBANs.") }

    let period = try direkt1822Field(lines, "(?:^| )Umsätze vom (\(day)) bis (\(day))$", "Zeitraum").fields
    let opening = try direkt1822Field(lines, "^Anfangssaldo vom (\(day)) \(signed)" + ending, "Anfangssaldo")
    let closing = try direkt1822Field(lines, "^Endsaldo vom (\(day)) \(signed)" + ending, "Endsaldo")
    let printed = try direkt1822Field(lines, "^Gesamtsaldo \(signed)" + ending, "Gesamtsaldo").fields
    let start = try importDate(period[1])
    let end = try importDate(period[2])
    guard opening.index < closing.index, opening.fields[1] == period[1], closing.fields[1] == period[2], start <= end,
        try direkt1822Signed(account[2], account[3]) == direkt1822Signed(closing.fields[2], closing.fields[3]),
        try direkt1822Signed(printed[1], printed[2]) == direkt1822Signed(closing.fields[2], closing.fields[3])
    else { throw direkt1822Error("Zeitraum und gedruckte Salden der Auszugsseiten stimmen nicht überein.") }

    let activity = "^(\(day)) (Gutschrift Überw\\.|Echtzeitüberweisung|Debitkartenzahlung) .+ \(signed)€$"
    let posting = "^\(day) \(iban)(?: .*)?$"
    let charge = "^(\(day)) Entgeltabschluss \\*\\*Endsaldo\\*\\* \\+0,00€$"
    let rows = Array(lines[(opening.index + 1)..<closing.index])
    var bookings: [Direkt1822CashRow] = []
    var skips: [ImportSkippedItem] = []
    var balance = try direkt1822Signed(opening.fields[2], opening.fields[3])
    var consumed: Set<Int> = []
    for (index, line) in rows.enumerated() where !consumed.contains(index) {
        if let entry = regexFirst(line, activity) {
            let date = try importDate(entry[1])
            let isCredit = entry[2] == "Gutschrift Überw."
            let amount = try direkt1822Signed(entry[3], entry[4])
            guard isCredit ? amount > 0 : amount < 0, date >= start, date <= end,
                rows.indices.contains(index + 1), regexFirst(rows[index + 1], posting) != nil
            else { throw direkt1822Error("Buchungsdatum, Wertstellung oder Vorzeichen sind widersprüchlich.") }
            consumed.insert(index + 1)
            balance += amount
            bookings.append(Direkt1822CashRow(type: isCredit ? "DEPOSIT" : "REMOVAL", date: date, amount: abs(amount),
                note: isCredit ? "Gutschrift (Überweisung)" : entry[2]))
        } else if let entry = regexFirst(line, charge) {
            let date = try importDate(entry[1])
            guard date >= start, date <= end, skips.isEmpty,
                let finish = rows.indices.dropFirst(index + 1).first(where: { rows[$0].hasPrefix("Rechnungsnummer: ") })
            else { throw direkt1822Error("Die Gebührenabrechnung ist nicht vollständig abgegrenzt.") }
            let detail = Array(rows[(index + 1)..<finish])
            let fee = try direkt1822Field(detail, "^Entgelte vom \(day) bis (\(day)) (\(money))-$", "Entgelte").fields
            let free = try direkt1822Field(detail,
                "^abzüglich 100% Nachlass auf (\(money))- (\(money))\\+ (\(money))\\+$", "Entgeltnachlass").fields
            let zero = try direkt1822Field(detail, "^Abrechnung (\(day)) 0,00\\+$", "Gebührenabrechnung").fields
            guard fee[1] == zero[1], free.dropFirst().allSatisfy({ $0 == fee[2] }) else {
                throw direkt1822Error("Die Gebührenabrechnung weist keinen vollständig belegten Nachlass aus.")
            }
            consumed.formUnion((index + 1)...finish)
            skips.append(ImportSkippedItem(reason: "Buchung wird nicht unterstützt bzw. benötigt.",
                date: try importDate(zero[1]), amount: "0", currency: "EUR", shares: "0"))
        } else if regexFirst(line, "^\(day) ") != nil || line.hasSuffix("€") {
            throw direkt1822Error("Eine Umsatzzeile konnte keinem abgestimmten Vorgang zugeordnet werden.")
        }
    }
    guard !bookings.isEmpty, try balance == direkt1822Signed(closing.fields[2], closing.fields[3]) else {
        throw direkt1822Error("Die Umsätze stimmen nicht mit dem Endsaldo überein.")
    }
    for type in ["DEPOSIT", "REMOVAL"] {
        for entry in bookings where entry.type == type {
            try appendImportTransaction(&result, context, type: entry.type, date: entry.date,
                amount: decimalString(entry.amount), currency: "EUR", note: entry.note)
        }
    }
    if !skips.isEmpty { result.skippedItems = skips }
}

private func direkt1822Signed(_ sign: String, _ value: String) throws -> Decimal {
    let amount = try direkt1822Decimal(value)
    return sign == "-" ? -amount : amount
}
