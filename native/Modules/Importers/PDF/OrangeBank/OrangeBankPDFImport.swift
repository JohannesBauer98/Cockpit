import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Statement rules based on OrangeBankPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

private let orangeBankDay = #"[0-9]{2}\.[0-9]{2}\.[0-9]{4}"#
private let orangeBankMoney = #"(?:[0-9]+|[0-9]{1,3}(?:\.[0-9]{3})+),[0-9]{2}"#
private let orangeBankTitle = #"^[\t ]*Kontoauszug Orange Bank[\t ]*$"#
private let orangeBankTable = "Valuta Datum Zahlungsvorgang Belastung Gutschrift Saldo"

func isOrangeBankDocument(_ raw: String) -> Bool {
    regexFirst(String(raw.prefix(4_096)), orangeBankTitle, options: .anchorsMatchLines) != nil
}

func parseOrangeBankPDF(_ raw: String, context: ImportContext) -> ImportPreview {
    var result = ImportPreview(source: "Orange Bank")
    do {
        let lines = raw.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\u{00a0}", with: " ")
            .precomposedStringWithCanonicalMapping.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard lines.allSatisfy({ $0.utf8.count <= 4_096 }) else {
            throw orangeBankError("Eine ausgelesene Belegzeile ist zu lang.")
        }
        let title = try orangeBankRow(lines, orangeBankTitle, "Belegtitel")
        guard lines[(title.index + 1)...].prefix(2).contains("67, rue Robespierre") else {
            throw orangeBankError("Absenderanschrift fehlt oder passt nicht zum geprüften Beleg.")
        }
        let table = lines.indices.filter { lines[$0] == orangeBankTable }
        guard table.count == 1, let tableIndex = table.first else {
            throw orangeBankError("Transaktionstabelle fehlt oder ist mehrdeutig.")
        }
        let endPage = lines.filter { $0.hasPrefix("Seite ") }
        guard endPage == ["Seite 1 von 1"] else {
            throw orangeBankError("Unterstützt werden vollständige einseitige Kontoauszüge.")
        }
        let header = Array(lines.prefix(tableIndex))
        let currency = try orangeBankRow(header, #"^.+ Währung: ([A-Z]{3})$"#, "Kontowährung").fields[1]
        guard currency == "EUR", !context.accountId.isEmpty, context.accountCurrency == currency else {
            throw orangeBankError("Wähle das Anlagekonto in EUR als Zielkonto.")
        }
        let periodPattern = "^Zeitraum: (\(orangeBankDay)) bis (\(orangeBankDay))$"
        let dates = try orangeBankRow(header, periodPattern, "Abrechnungszeitraum").fields
        let firstDay = try importDate(dates[1])
        let lastDay = try importDate(dates[2])
        guard firstDay <= lastDay else { throw orangeBankError("Abrechnungszeitraum ist widersprüchlich.") }
        let balancePrefix = "Kontostand am "
        let startBalance = try orangeBankSummary(header, balancePrefix + dates[1])
        let endBalance = try orangeBankSummary(header, balancePrefix + dates[2])
        let interestTotal = try orangeBankSummary(header, "Summe gebuchter Zinsertrag")
        let transferTotal = try orangeBankSummary(header, "Summe Auszahlungen")
        let withholdingTax = try orangeBankRow(
            header, "^Summe ausländische(?: Quellensteuer)? (\(orangeBankMoney))$", "Quellensteuer").fields[1]
        guard try orangeBankDecimal(withholdingTax) == 0 else {
            throw orangeBankError("Belege mit Quellensteuer benötigen eine belegte Zuordnung zum Zins.")
        }

        let openingPattern = "^(\(orangeBankDay)) Alter Kontostand (\(orangeBankMoney))$"
        let closingPattern = "^(\(orangeBankDay)) Neuer Kontostand (\(orangeBankMoney))$"
        let opening = try orangeBankRow(lines, openingPattern, "Anfangssaldo")
        let closing = try orangeBankRow(lines, closingPattern, "Endsaldo")
        guard opening.index == tableIndex + 1, closing.index > opening.index,
            try importDate(opening.fields[1]) == firstDay,
            try importDate(closing.fields[1]) == lastDay,
            try orangeBankDecimal(opening.fields[2]) == startBalance,
            try orangeBankDecimal(closing.fields[2]) == endBalance,
            lines[(closing.index + 1)...].first == "Einlagensicherung"
        else {
            throw orangeBankError("Buchungstabelle und ausgewiesene Salden stimmen nicht überein.")
        }
        let rows = try orangeBankBookings(
            lines[(opening.index + 1)..<closing.index], opening: startBalance, closing: endBalance,
            period: firstDay...lastDay)
        let interest = rows.filter { $0.kind == "Zinsbuchung" }
        let transfers = rows.filter { $0.kind != "Zinsbuchung" }
        guard !rows.isEmpty, interest.reduce(Decimal.zero, { $0 + $1.amount }) == interestTotal,
            transfers.reduce(Decimal.zero, { $0 + $1.amount }) == transferTotal
        else {
            throw orangeBankError("Buchungszeilen stimmen nicht mit der Zins- oder Auszahlungssumme überein.")
        }

        // The original groups interest before its outbound account transfers.
        for row in interest {
            try appendImportTransaction(
                &result, context, type: "INTEREST", date: row.date,
                amount: decimalString(row.amount), currency: currency)
        }
        if !transfers.isEmpty {
            guard let other = context.pdfTransferAccount, !other.id.isEmpty, other.id != context.accountId,
                other.currency == currency
            else {
                throw orangeBankError("Wähle für die Auszahlungen ein anderes Gegenkonto in EUR.")
            }
            for row in transfers {
                let crossID = UUID().uuidString.lowercased()
                let amount = decimalString(row.amount)
                let outgoing = PortfolioCore.Transaction(
                    id: UUID().uuidString.lowercased(), ownerType: "account", ownerId: context.accountId,
                    type: "TRANSFER_OUT", date: row.date, amount: amount, currency: currency, shares: "0",
                    crossEntryId: crossID)
                let incoming = PortfolioCore.Transaction(
                    id: UUID().uuidString.lowercased(), ownerType: "account", ownerId: other.id,
                    type: "TRANSFER_IN", date: row.date, amount: amount, currency: currency, shares: "0",
                    crossEntryId: crossID)
                result.transactions += [outgoing, incoming]
            }
        }
    } catch {
        result.transactions = []
        result.errors.append(error.localizedDescription)
    }
    return result
}

private struct OrangeBankBooking {
    let date: String
    let kind: String
    let amount: Decimal
}

private func orangeBankBookings(
    _ lines: ArraySlice<String>, opening: Decimal, closing: Decimal, period: ClosedRange<String>
) throws -> [OrangeBankBooking] {
    let pattern = "^(\(orangeBankDay)) (Zinsbuchung|Zinsauszahlung|Rückzahlung des(?: Einlagebetrages)?) "
        + "(\(orangeBankMoney)) (\(orangeBankMoney))$"
    var bookings: [OrangeBankBooking] = []
    var canContinueRepayment = false
    var balance = opening
    for line in lines {
        try Task.checkCancellation()
        if line == "Einlagebetrages", canContinueRepayment {
            canContinueRepayment = false
            continue
        }
        guard let row = regexFirst(line, pattern) else {
            throw orangeBankError("Eine Transaktionszeile ist unvollständig oder unbekannt.")
        }
        let date = try importDate(row[1])
        let amount = try orangeBankDecimal(row[3])
        let next = try orangeBankDecimal(row[4])
        let expected = balance + (row[2] == "Zinsbuchung" ? amount : -amount)
        guard period.contains(date), date >= (bookings.last?.date ?? period.lowerBound),
            amount > 0, next == expected, next >= 0
        else {
            throw orangeBankError("Datum, Betrag oder laufender Saldo einer Buchung widersprechen dem Beleg.")
        }
        balance = next
        canContinueRepayment = row[2] == "Rückzahlung des"
        bookings.append(OrangeBankBooking(date: date, kind: row[2], amount: amount))
    }
    guard balance == closing else {
        throw orangeBankError("Laufender Saldo und Endsaldo stimmen nicht überein.")
    }
    return bookings
}

private func orangeBankRow(
    _ lines: [String], _ pattern: String, _ field: String
) throws -> (index: Int, fields: [String]) {
    let rows = lines.enumerated().compactMap { index, line in
        regexFirst(line, pattern).map { (index, $0) }
    }
    guard rows.count == 1 else { throw orangeBankError("\(field) fehlt oder ist mehrdeutig.") }
    return rows[0]
}

private func orangeBankSummary(_ lines: [String], _ label: String) throws -> Decimal {
    let pattern = "^" + NSRegularExpression.escapedPattern(for: label) + " (\(orangeBankMoney))$"
    return try orangeBankDecimal(orangeBankRow(lines, pattern, label).fields[1])
}

private func orangeBankDecimal(_ value: String) throws -> Decimal {
    decimalValue(try importNumber(value, locale: "de", precision: 2))
}

private func orangeBankError(_ message: String) -> PortfolioIOError {
    .invalid("Orange Bank: " + message)
}
