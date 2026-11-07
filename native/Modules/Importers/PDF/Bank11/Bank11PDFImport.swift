import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Layout and transaction order based on Bank11PDFExtractor in PP 0.90.0.
import Foundation
import PortfolioCore

private let bank11Issuer = "Bank11 für Privatkunden und Handel GmbH"
private let bank11Account = #"^([A-Z]{3})-Konto\s+Kontonummer\s+([0-9]+)$"#
private let bank11Statement = #"Kontoauszug\s+Nr\.\s+([0-9]{1,2})/([0-9]{4})$"#
private let bank11DatePrefix = #"^[0-9]{2}\.[0-9]{2}\.(?:\s|$)"#
private let bank11Row = #"^([0-9]{2}\.[0-9]{2}\.)\s+[0-9]{2}\.[0-9]{2}\.\s+(.+?)\s+([0-9.,]+)\s+([HS])$"#

private enum Bank11CashKind: String, CaseIterable {
    case deposit = "DEPOSIT"
    case removal = "REMOVAL"
    case interest = "INTEREST"
}

private func bank11Lines(_ raw: String) -> [String] {
    raw.precomposedStringWithCanonicalMapping.components(separatedBy: .newlines)
        .map { $0.trimmingCharacters(in: .whitespaces) }
}

func isBank11Document(_ raw: String) -> Bool {
    guard raw.contains("Bank11"), raw.contains("Kontonummer") else { return false }
    let lines = bank11Lines(raw)
    return lines.contains(bank11Issuer) && lines.contains { regexFirst($0, bank11Account) != nil }
}

func parseBank11PDF(_ raw: String, context: ImportContext) -> ImportPreview {
    var result = ImportPreview(source: bank11Issuer)
    do {
        let lines = bank11Lines(raw)
        let accounts = lines.compactMap { regexFirst($0, bank11Account) }
        let statements = lines.compactMap { regexFirst($0, bank11Statement) }
        guard lines.contains(bank11Issuer), let account = accounts.first, let statement = statements.first,
            accounts.allSatisfy({ $0[1] == account[1] && $0[2] == account[2] }),
            statements.allSatisfy({ $0[1] == statement[1] && $0[2] == statement[2] })
        else {
            throw PortfolioIOError.invalid("Bank11-Konto und Auszugsnummer sind nicht eindeutig")
        }
        guard account[1] == "EUR" else {
            throw PortfolioIOError.invalid("Bank11-Kontoauszüge werden nur in EUR unterstützt")
        }
        guard lines.contains(where: { regexFirst($0, #"^Bu-Tag\s+Wert\s+Vorgang$"#) != nil }) else {
            throw PortfolioIOError.invalid("Bank11-Transaktionstabelle fehlt")
        }

        func balance(_ prefix: String) throws -> Decimal {
            let balances = lines.filter { $0.hasPrefix(prefix) }
            let pattern = "^" + prefix + #"(?:\s+vom\s+[0-9]{2}\.[0-9]{2}\.[0-9]{4})?\s+([0-9.,]+)\s+([HS])$"#
            guard balances.count == 1, let balance = regexFirst(balances[0], pattern) else {
                throw PortfolioIOError.invalid("Bank11-Saldo ist nicht eindeutig: \(prefix)")
            }
            let amount = decimalValue(try importNumber(balance[1], locale: "de", precision: 2))
            return balance[2] == "S" ? -amount : amount
        }
        var balanceAfterRows = try balance("alter Kontostand")
        let closing = try balance("neuer Kontostand")

        struct Booking {
            let kind: Bank11CashKind
            let date: String
            let amount: String
            let note: String?
        }
        var bookings: [Booking] = []
        for line in lines where regexFirst(line, bank11DatePrefix) != nil {
            try Task.checkCancellation()
            guard let row = regexFirst(line, bank11Row) else {
                throw PortfolioIOError.invalid("Bank11-Buchungszeile ist unvollständig")
            }
            let label = row[2].trimmingCharacters(in: .whitespaces)
            let kind: Bank11CashKind
            let note: String?
            if row[4] == "H" && (label.hasSuffix("gutschr.") || label.hasSuffix("gutschr")) {
                kind = .deposit
                note = label == "Überweisungsgutschr." ? "Überweisungsgutschrift" : label
            } else if row[4] == "S" && (label == "Umbuchung" || label.hasSuffix("berweisungsauftrag")) {
                kind = .removal
                note = label
            } else if row[4] == "H" && label.hasPrefix("Abschluss") {
                kind = .interest
                note = nil
            } else {
                throw PortfolioIOError.invalid("Bank11-Buchungsart und Soll-/Habenkennzeichen sind nicht belegt")
            }
            let amount = try importNumber(row[3], locale: "de", precision: 2)
            let value = decimalValue(amount)
            guard value > 0 else { throw PortfolioIOError.invalid("Bank11-Buchungsbetrag ist null") }
            balanceAfterRows += kind == .removal ? -value : value
            bookings.append(Booking(
                kind: kind, date: try importDate(row[1] + statement[2]), amount: amount, note: note))
        }
        guard !bookings.isEmpty, balanceAfterRows == closing else {
            throw PortfolioIOError.invalid("Bank11-Buchungen stimmen nicht mit Anfangs- und Endsaldo überein")
        }

        // The original parser outputs inflows first, then outflows, then interest.
        for kind in Bank11CashKind.allCases {
            for booking in bookings where booking.kind == kind {
                try appendImportTransaction(
                    &result, context, type: kind.rawValue, date: booking.date,
                    amount: booking.amount, currency: "EUR", note: booking.note)
            }
        }
    } catch {
        result.transactions.removeAll()
        result.errors.append(error.localizedDescription)
    }
    return result
}
