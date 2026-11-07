import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Layout and transaction rules based on NordaxBankABPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

private let nordaxDay = #"[0-9]{2}\.[0-9]{2}\.[0-9]{4}"#
private let nordaxMoney = #"(?:[0-9]+|[0-9]{1,3}(?:\.[0-9]{3})+),[0-9]{2}"#
private let nordaxTitle = #"^[\t ]*Kontoauszug Nordax Bank AB(?: \(publ\))?[\t ]*$"#
private let nordaxNorwegianTitle = #"^[\t ]*Kontoauszug - NO[A-Z0-9]+[\t ]*$"#
private let nordaxNorwegianIssuer = #"^[\t ]*Bank Norwegian, en filial av(?: NOBA Bank Group AB \(publ\))?[\t ]*$"#
private let nordaxDatePrefix = "^(\(nordaxDay))(?:[\\t ]|$)"

func isNordaxBankDocument(_ raw: String) -> Bool {
    let header = String(raw.prefix(4_096))
    return regexFirst(header, nordaxTitle, options: .anchorsMatchLines) != nil
        || (regexFirst(header, nordaxNorwegianTitle, options: .anchorsMatchLines) != nil
            && regexFirst(header, nordaxNorwegianIssuer, options: .anchorsMatchLines) != nil)
}

func parseNordaxBankPDF(_ raw: String, context: ImportContext) -> ImportPreview {
    var result = ImportPreview(source: "Nordax Bank AB")
    do {
        let lines = raw.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\u{00a0}", with: " ")
            .precomposedStringWithCanonicalMapping.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let fixed = lines.filter { regexFirst($0, nordaxTitle) != nil }
        let norwegian = lines.filter { regexFirst($0, nordaxNorwegianTitle) != nil }
        guard lines.allSatisfy({ $0.utf8.count <= 4_096 }), fixed.count + norwegian.count == 1 else {
            throw nordaxError("Belegzeile zu lang oder mehrere Kontoauszüge gefunden.")
        }
        let currencies = lines.compactMap {
            regexFirst($0, #"^(?:.* )?Währung: (?:Euro \()?([A-Z]{3})\)?$"#)?[1]
        }
        guard currencies == ["EUR"] else { throw nordaxError("Genau ein EUR-Kontoauszug wird erwartet.") }
        if fixed.isEmpty {
            try appendNordaxNorwegian(lines, context: context, result: &result)
        } else {
            try appendNordaxFixed(lines, context: context, result: &result)
        }
        guard !result.transactions.isEmpty else { throw nordaxError("Keine unterstützten Buchungen gefunden.") }
    } catch {
        result.transactions = []
        result.warnings = []
        result.errors.append(error.localizedDescription)
    }
    return result
}

private func appendNordaxFixed(
    _ lines: [String], context: ImportContext, result: inout ImportPreview
) throws {
    guard lines.contains("Gävlegatan 22") else { throw nordaxError("Nordax-Absenderanschrift fehlt.") }
    let table = "Valuta Datum Zahlungsvorgang Belastung Gutschrift Saldo"
    let tableIndices = lines.indices.filter { lines[$0] == table }
    let pageLines = lines.filter { $0.hasPrefix("Seite ") }
    guard tableIndices.count == 1, let tableIndex = tableIndices.first, !pageLines.isEmpty,
        pageLines.count <= 100,
        pageLines == (1...pageLines.count).map({ "Seite \($0) von \(pageLines.count)" })
    else {
        throw nordaxError("Festgeldtabelle oder Seiteninventar ist unvollständig.")
    }
    let header = Array(lines.prefix(tableIndex))
    let period = try nordaxField(header, "^Zeitraum: (\(nordaxDay)) bis (\(nordaxDay))$", "Abrechnungszeitraum")
    let firstDay = try importDate(period.fields[1])
    let lastDay = try importDate(period.fields[2])
    let initialBalance = try nordaxSummary(header, "Kontostand am " + period.fields[1])
    let finalBalance = try nordaxSummary(header, "Kontostand am " + period.fields[2])
    let interestTotal = try nordaxSummary(header, "Summe gebuchter Zinsertrag")
    let payoutTotal = try nordaxSummary(header, "Summe Auszahlungen")
    let tax = try nordaxField(
        header, "^Summe ausländische(?: Quellensteuer)? (\(nordaxMoney))$", "Quellensteuer")
    guard firstDay <= lastDay, try nordaxDecimal(tax.fields[1]) == 0 else {
        throw nordaxError("Zeitraum oder Quellensteuer ist mit diesem Festgeldformat nicht belegbar.")
    }
    let opening = try nordaxField(lines, "^(\(nordaxDay)) Alter Kontostand (\(nordaxMoney))$", "Anfangssaldo")
    let closing = try nordaxField(lines, "^(\(nordaxDay)) Neuer Kontostand (\(nordaxMoney))$", "Endsaldo")
    guard opening.index == tableIndex + 1, opening.index < closing.index,
        try importDate(opening.fields[1]) == firstDay, try importDate(closing.fields[1]) == lastDay,
        try nordaxDecimal(opening.fields[2]) == initialBalance,
        try nordaxDecimal(closing.fields[2]) == finalBalance,
        lines[(closing.index + 1)...].first == "Einlagensicherung"
    else {
        throw nordaxError("Buchungstabelle und Saldenübersicht stimmen nicht überein.")
    }
    let bookingPattern = "^(\(nordaxDay)) (Zinsbuchung|Übertrag des verlängerten) (\(nordaxMoney)) (\(nordaxMoney))$"
    var interest: [(date: String, amount: Decimal)] = []
    var transfers: [(date: String, amount: Decimal)] = []
    var balance = initialBalance
    var previousDay = firstDay
    var mayContinueTransfer = false
    for line in lines[(opening.index + 1)..<closing.index] {
        try Task.checkCancellation()
        if mayContinueTransfer && ["Zinsertrags", "Einlagebetrages"].contains(line) {
            mayContinueTransfer = false
            continue
        }
        guard let fields = regexFirst(line, bookingPattern) else {
            throw nordaxError("Unbekannte oder unvollständige Festgeldbuchungszeile.")
        }
        let date = try importDate(fields[1])
        let amount = try nordaxDecimal(fields[3])
        let displayedBalance = try nordaxDecimal(fields[4])
        let credit = fields[2] == "Zinsbuchung"
        let next = balance + (credit ? amount : -amount)
        guard amount > 0, date >= previousDay, date <= lastDay, next >= 0, next == displayedBalance else {
            throw nordaxError("Betrag, Buchungstag oder laufender Saldo widersprechen dem Beleg.")
        }
        if credit { interest.append((date, amount)) } else { transfers.append((date, amount)) }
        balance = next
        previousDay = date
        mayContinueTransfer = !credit
    }
    guard balance == finalBalance,
        interest.reduce(Decimal.zero, { $0 + $1.amount }) == interestTotal,
        transfers.reduce(Decimal.zero, { $0 + $1.amount }) == payoutTotal
    else {
        throw nordaxError("Laufender Saldo, Zins- oder Auszahlungssumme sind widersprüchlich.")
    }
    for row in interest {
        try appendImportTransaction(
            &result, context, type: "INTEREST", date: row.date,
            amount: decimalString(row.amount), currency: "EUR")
    }
    guard !transfers.isEmpty else { return }
    guard !context.accountId.isEmpty, context.accountCurrency == "EUR",
        let destination = context.pdfTransferAccount, !destination.id.isEmpty,
        destination.id != context.accountId, destination.currency == "EUR"
    else {
        throw nordaxError("Wähle das Festgeldkonto und ein anderes Gegenkonto in EUR.")
    }
    for row in transfers {
        let crossID = UUID().uuidString.lowercased()
        let amount = decimalString(row.amount)
        result.transactions += [
            Transaction(id: UUID().uuidString.lowercased(), ownerType: "account", ownerId: context.accountId,
                type: "TRANSFER_OUT", date: row.date, amount: amount, currency: "EUR", shares: "0",
                crossEntryId: crossID),
            Transaction(id: UUID().uuidString.lowercased(), ownerType: "account", ownerId: destination.id,
                type: "TRANSFER_IN", date: row.date, amount: amount, currency: "EUR", shares: "0",
                crossEntryId: crossID),
        ]
    }
}

private func appendNordaxNorwegian(
    _ lines: [String], context: ImportContext, result: inout ImportPreview
) throws {
    let table = "Buchungsda Valutadatu Beschreibung Zahlungseinga Zahlungsausga"
    let tableIndices = lines.indices.filter { lines[$0] == table }
    guard tableIndices.count == 1, let start = tableIndices.first, start + 2 < lines.count,
        lines[start + 1] == "tum m ng ng",
        lines[..<start].contains("Bank Norwegian, en filial av"),
        lines[..<start].contains("NOBA Bank Group AB (publ)")
    else {
        throw nordaxError("Bank-Norwegian-Absender oder Buchungstabelle fehlt.")
    }
    let pattern = "^(\(nordaxDay)) (\(nordaxDay)) (Interest|Zahlung an|Bezahlung von) (\(nordaxMoney))$"
    let footers = ["Bank Norwegian, en filial av ", "Postboks 110, ", "Telefon ", "E-Mail ", "Webseite "]
    func footer(_ line: String) -> Bool { footers.contains { line.hasPrefix($0) } }

    var interest: [(date: String, amount: String)] = []
    var movements: [(type: String, date: String, amount: String, note: String?)] = []
    var cursor = start + 2
    while cursor < lines.count {
        try Task.checkCancellation()
        if footer(lines[cursor]) { cursor += 1; continue }
        guard let fields = regexFirst(lines[cursor], pattern) else {
            throw nordaxError("Unbekannte oder unvollständige Bank-Norwegian-Buchungszeile.")
        }
        _ = try importDate(fields[1])
        let valueDate = try importDate(fields[2])
        let amount = try nordaxDecimal(fields[4])
        guard amount > 0 else { throw nordaxError("Buchungsbetrag muss positiv sein.") }

        cursor += 1
        let notesStart = cursor
        while cursor < lines.count, !footer(lines[cursor]),
            regexFirst(lines[cursor], nordaxDatePrefix) == nil
        {
            cursor += 1
        }
        let notes = lines[notesStart..<cursor]
        if fields[3] == "Interest" {
            guard notes.isEmpty else { throw nordaxError("Nicht zuordenbare Folgezeile einer Zinsbuchung.") }
            interest.append((valueDate, decimalString(amount)))
        } else {
            if let first = notes.first, regexFirst(first, #"^[A-Z]{2}[A-Z0-9]{3,32}$"#) == nil {
                throw nordaxError("Erste Folgezeile ist keine belegte Kontokennung.")
            }
            if notes.count > 2 {
                result.warnings.append("Bank Norwegian: Weitere Notizzeilen wurden wie im Original ausgelassen.")
            }
            let note = notes.isEmpty ? nil : notes.prefix(2).joined(separator: " ")
            movements.append((fields[3] == "Zahlung an" ? "REMOVAL" : "DEPOSIT", valueDate, decimalString(amount), note))
        }
    }
    // PP processes interest lines first, then account movements in statement order.
    for row in interest {
        try appendImportTransaction(
            &result, context, type: "INTEREST", date: row.date, amount: row.amount, currency: "EUR")
    }
    for row in movements {
        try appendImportTransaction(
            &result, context, type: row.type, date: row.date, amount: row.amount,
            currency: "EUR", note: row.note)
    }
}

private func nordaxField(_ lines: [String], _ pattern: String, _ label: String) throws -> (index: Int, fields: [String]) {
    let matches = lines.enumerated().compactMap { index, line in regexFirst(line, pattern).map { (index, $0) } }
    guard matches.count == 1 else { throw nordaxError("\(label) fehlt oder ist mehrdeutig.") }
    return matches[0]
}

private func nordaxSummary(_ lines: [String], _ label: String) throws -> Decimal {
    let prefix = NSRegularExpression.escapedPattern(for: label)
    let value = try nordaxField(lines, "^\(prefix) (\(nordaxMoney))$", label)
    return try nordaxDecimal(value.fields[1])
}

private func nordaxDecimal(_ value: String) throws -> Decimal {
    decimalValue(try importNumber(value, locale: "de", precision: 2))
}

private func nordaxError(_ message: String) -> PortfolioIOError {
    .invalid("Nordax Bank: " + message)
}
