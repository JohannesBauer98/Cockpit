import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Layout and transaction order based on C24BankGmbHPDFExtractor in PP 0.90.0.
import Foundation
import PortfolioCore

private let c24StatementHeading = #"^(?:Vorläufiger\s+)?Kontoauszug\s+([0-9]{2})/([0-9]{4})(?:\s|$)"#
private let c24Footer = #"^[0-9]{2}/[0-9]{4}\s+.+\s+Seite\s+[0-9]+\s+von\s+[0-9]+(?:\s|$)"#
private let c24TableHeading = #"^Buchung\s+Valuta\s+Transaktionsinformation\s+Betrag$"#
private let c24Issuer = #"^C24\s+Bank\s+GmbH$"#
private let c24DatePrefix = #"^[0-9]{2}\.[0-9]{2}\.(?:\s|$)"#
private let c24Booking = #"^([0-9]{2}\.[0-9]{2}\.)\s+[0-9]{2}\.[0-9]{2}\.\s+(.+?)\s+([+-])\s*([0-9.,]+)\s*€$"#
private let c24InterestPeriod = #"^[0-9]{2}\.[0-9]{2}\.[0-9]{4}\s*-\s*[0-9]{2}\.[0-9]{2}\.[0-9]{4}$"#

private func c24Lines(_ raw: String) -> [String] {
    raw.components(separatedBy: .newlines).compactMap { line in
        let trimmed = line.trimmingCharacters(in: .whitespaces).precomposedStringWithCanonicalMapping
        return trimmed.isEmpty ? nil : trimmed
    }
}

private func hasC24Issuer(_ lines: [String]) -> Bool {
    zip(lines, lines.dropFirst()).contains { line, next in
        regexFirst(line, c24Issuer) != nil && regexFirst(next, c24Footer) != nil
    }
}

func isC24Document(_ raw: String) -> Bool {
    guard raw.contains("C24"), raw.contains("Kontoauszug") else { return false }
    let lines = c24Lines(raw)
    return hasC24Issuer(lines) && lines.contains { regexFirst($0, c24StatementHeading) != nil }
}

func parseC24PDF(_ raw: String, context: ImportContext) -> ImportPreview {
    var result = ImportPreview(source: "C24 Bank GmbH")
    do {
        let lines = c24Lines(raw)
        let headings = lines.compactMap { regexFirst($0, c24StatementHeading) }
        guard hasC24Issuer(lines), let heading = headings.first else {
            throw PortfolioIOError.invalid("C24-Kontoauszug oder Absenderkopf nicht erkannt")
        }
        let month = heading[1], year = heading[2]
        guard headings.count == 1, let number = Int(month), (1...12).contains(number)
        else {
            throw PortfolioIOError.invalid("Mehrere oder ungültige C24-Abrechnungszeiträume")
        }
        guard lines.contains(where: { regexFirst($0, c24TableHeading) != nil }) else {
            throw PortfolioIOError.invalid("C24-Transaktionstabelle fehlt")
        }

        struct Booking {
            var date: String
            var label: String
            var outgoing: Bool
            var amount: String
            var noteLines: ArraySlice<String>
        }
        var bookings: [Booking] = []
        let starts = lines.indices.filter { regexFirst(lines[$0], c24DatePrefix) != nil }
        for (offset, index) in starts.enumerated() {
            try Task.checkCancellation()
            guard let row = regexFirst(lines[index], c24Booking) else {
                throw PortfolioIOError.invalid("C24-Buchungszeile ist unvollständig oder nicht in EUR")
            }
            guard String(row[1].dropFirst(3).prefix(2)) == month else {
                throw PortfolioIOError.invalid("C24-Buchungsdatum liegt außerhalb des Abrechnungsmonats")
            }
            let label = row[2].trimmingCharacters(in: .whitespaces)
            if ["Zinsen", "Steuern"].contains(where: { label.hasPrefix($0) && label != $0 }) {
                throw PortfolioIOError.invalid("C24-Zins- oder Steuerbuchung ist nicht eindeutig bezeichnet")
            }
            let next = offset + 1 < starts.count ? starts[offset + 1] : lines.endIndex
            let notesEnd = (index + 1..<next).first { position in
                let line = lines[position]
                return line.hasPrefix("IBAN:") || line.hasPrefix("Zusammenfassung")
                    || regexFirst(line, c24TableHeading) != nil
                    || regexFirst(line, c24Footer) != nil
                    || (position + 1 < lines.count && regexFirst(lines[position + 1], c24Footer) != nil)
            } ?? next
            bookings.append(Booking(
                date: try importDate(row[1] + year),
                label: label,
                outgoing: row[3] == "-",
                amount: try importNumber(row[4], locale: "de", precision: 2),
                noteLines: lines[index + 1..<notesEnd]))
        }

        let interest = bookings.filter { $0.label == "Zinsen" }
        let taxes = bookings.filter { $0.label == "Steuern" }
        if let tax = taxes.first {
            let sameDay = interest.filter { $0.date == tax.date }
            guard taxes.count == 1, tax.outgoing, sameDay.count == 1, sameDay.first?.outgoing == false else {
                throw PortfolioIOError.invalid("C24-Steuer ist keiner eindeutigen Zinsgutschrift zugeordnet")
            }
        }

        for booking in bookings where booking.label != "Zinsen" && booking.label != "Steuern" {
            var noteParts = [booking.label]
            if let counterparty = booking.noteLines.first { noteParts.append(counterparty) }
            if booking.noteLines.count > 1 {
                noteParts.append(booking.noteLines.dropFirst().joined(separator: " "))
            }
            let note = noteParts.joined(separator: " | ")
            try appendImportTransaction(
                &result, context, type: booking.outgoing ? "REMOVAL" : "DEPOSIT",
                date: booking.date, amount: booking.amount, currency: "EUR", note: note)
        }
        // The original parser outputs general account movements before interest transactions.
        for booking in interest {
            let period = booking.noteLines.first { regexFirst($0, c24InterestPeriod) != nil }
            let note = period.map { "Zinsen | \($0)" } ?? "Zinsen"
            var units: [TransactionUnit] = []
            if let tax = taxes.first, tax.date == booking.date {
                units.append(TransactionUnit(type: "TAX", amount: tax.amount, currency: "EUR"))
            }
            try appendImportTransaction(
                &result, context, type: booking.outgoing ? "INTEREST_CHARGE" : "INTEREST",
                date: booking.date, amount: booking.amount, currency: "EUR", units: units, note: note)
        }
        guard !result.transactions.isEmpty else {
            throw PortfolioIOError.invalid("Keine unterstützten C24-Buchungen gefunden")
        }
    } catch {
        result.transactions.removeAll()
        result.errors.append(error.localizedDescription)
    }
    return result
}
