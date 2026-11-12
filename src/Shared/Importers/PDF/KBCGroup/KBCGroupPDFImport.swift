import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Statement rules based on KBCGroupNVPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

let kbcDay = #"[0-9]{2}/[0-9]{2}/[0-9]{4}"#
let kbcNumber = #"(?:[0-9]+|[0-9]{1,3}(?:\.[0-9]{3})+)(?:,[0-9]+)?"#
let kbcMoney = #"(?:[0-9]+|[0-9]{1,3}(?:\.[0-9]{3})+),[0-9]{2}"#
private let kbcIssuer = #"(?m)^ *KBC BANK NV Documentreferte:"#
private let kbcBorderel = #"^(Borderel [0-9]+)(?: (?:Limit|Market) order)?$"#
private let kbcSecuritiesTitle = #"^Uw (Aankoop|Verkoop|Uitbetaling dividenden)(?: Online)? van (.+)$"#
private let kbcISIN = #"[A-Z]{2}[A-Z0-9]{9}[0-9]"#

func isKBCGroupDocument(_ raw: String) -> Bool {
    let head = String(raw.prefix(16_384)).replacingOccurrences(of: "\u{feff}", with: "")
    return regexFirst(head, kbcIssuer) != nil
}

func parseKBCGroupPDF(_ raw: String, context: ImportContext) -> ImportPreview {
    var result = ImportPreview(source: "KBC Group")
    do {
        let lines = raw.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\u{feff}", with: "")
            .replacingOccurrences(of: "\u{00a0}", with: " ")
            .replacingOccurrences(of: "−", with: "-")
            .precomposedStringWithCanonicalMapping.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard lines.allSatisfy({ $0.utf8.count <= 4_096 }) else {
            throw kbcError("Die Belegzeilen sind nicht zuverlässig abgegrenzt.")
        }
        let starts = lines.indices.filter {
            lines[$0].hasPrefix("Borderel ") || lines[$0].hasPrefix("Rekeninguittreksel Nr ")
        }
        guard !starts.isEmpty else { throw kbcError("Es wurden keine KBC-Abrechnungen gefunden.") }
        var trades: [KBCSecurityBooking] = []
        var dividends: [KBCSecurityBooking] = []
        var cash: [KBCCashBooking] = []
        var notes: Set<String> = []
        let accounts = kbcMatches(lines, #"^([A-Z]{3})-REKENING - [0-9]+$"#)
        for (ordinal, start) in starts.enumerated() {
            let end = ordinal + 1 < starts.count ? starts[ordinal + 1] : lines.count
            let nextAccount = accounts.first { $0.index > start && $0.index < end }?.index
            let section = Array(lines[start..<(nextAccount ?? end)])
            let declaredCurrency = accounts.last { $0.index < start }?.fields[1]
            if lines[start].hasPrefix("Borderel ") {
                let booking = try kbcSecurityBooking(section)
                guard notes.insert(booking.note).inserted,
                    declaredCurrency == nil || declaredCurrency == booking.currency
                else { throw kbcError("Abrechnungsnummer oder Abrechnungskonto sind mehrdeutig.") }
                if booking.type == "DIVIDENDS" { dividends.append(booking) } else { trades.append(booking) }
            } else {
                cash += try parseKBCCashStatement(section, declaredCurrency: declaredCurrency)
            }
        }
        guard !trades.isEmpty || !dividends.isEmpty || !cash.isEmpty else {
            throw kbcError("Die Auszüge enthalten keine eigenständigen importierbaren Buchungen.")
        }
        for booking in trades + dividends {
            let target = try kbcAccount(context, currency: booking.currency)
            let security = try importSecurity(&result, target, name: booking.name, isin: booking.isin, currency: booking.securityCurrency)
            guard security.currency == booking.securityCurrency else {
                throw kbcError("Die vorhandene Wertpapierwährung passt nicht zur Abrechnung.")
            }
            try appendImportTransaction(&result, target, type: booking.type, date: booking.date,
                amount: decimalString(booking.amount), currency: booking.currency, shares: decimalString(booking.shares),
                securityID: security.id, units: booking.units, note: booking.note)
            if let exDate = booking.exDate { result.transactions[result.transactions.count - 1].exDate = exDate }
        }
        for type in ["DEPOSIT", "REMOVAL", "FEES"] {
            for booking in cash where booking.type == type {
                let target = try kbcAccount(context, currency: booking.currency)
                try appendImportTransaction(&result, target, type: booking.type, date: booking.date,
                    amount: decimalString(booking.amount), currency: booking.currency, note: booking.note)
            }
        }
    } catch {
        result.transactions.removeAll()
        result.securities.removeAll()
        result.errors.append(error.localizedDescription)
    }
    return result
}

private struct KBCSecurityBooking {
    let type: String
    let date: String
    let currency: String
    let amount: Decimal
    let shares: Decimal
    let name: String
    let isin: String
    let securityCurrency: String
    let units: [TransactionUnit]
    let note: String
    let exDate: String?
}

private struct KBCPosition {
    let name: String
    let shares: Decimal
    let currency: String
    let gross: Decimal
}

private func kbcSecurityBooking(_ lines: [String]) throws -> KBCSecurityBooking {
    let title = try kbcField(lines, kbcSecuritiesTitle, "Abrechnungsart")
    let note = try kbcField(lines, kbcBorderel, "Abrechnungsnummer").fields[1]
    let position = try kbcPosition(title.fields[2], continuation: lines.dropFirst(title.index + 1).first)
    let execution = try kbcField(lines,
        "^(?:Uitvoeringsdatum : )?(\(kbcDay))(?: Uitvoeringstijdstip :)?" +
        " ([0-9]{2}:[0-9]{2}:[0-9]{2}) (?:Valuta|Valutadatum) *:? *(\(kbcDay))(?: .*)?$",
        "Ausführungsdatum und Valuta").fields
    let date = try kbcDate(execution[1] + " " + execution[2])
    _ = try kbcDate(execution[3])
    let dividend = title.fields[1] == "Uitbetaling dividenden"
    let buy = title.fields[1] == "Aankoop"
    let net = try kbcField(lines, "^Netto (debit|credit) (-?)(\(kbcMoney)) ([A-Z]{3})$", "Kontobuchung").fields
    let amount = try kbcDecimal(net[3])
    let cashCurrency = net[4]
    guard amount > 0, net[1] == (buy ? "debit" : "credit"), net[2] == (buy ? "-" : "") else {
        throw kbcError("Buchungsrichtung und Vorzeichen sind widersprüchlich.")
    }
    let identifiers: (isin: String, exDate: String?)
    if dividend {
        let row = try kbcField(lines,
            "^Cash Dividend (\(kbcISIN))ex ([0-9]{4}-[0-9]{2}-[0-9]{2}) pd ([0-9]{4}-[0-9]{2}-[0-9]{2})$",
            "ISIN und Ex-Tag").fields
        guard try kbcDate(execution[3]) == importDate(row[3]) else {
            throw kbcError("Valuta und Auszahlungstag sind widersprüchlich.")
        }
        identifiers = (row[1], try importDate(row[2]))
    } else {
        identifiers = (try kbcField(lines, "^Waardecode (\(kbcISIN))$", "ISIN").fields[1], nil)
    }
    let costs = try kbcCosts(lines, currency: position.currency)
    let charges = costs.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
    let expected = position.gross + (buy ? charges : -charges)
    var units = costs
    if cashCurrency == position.currency {
        guard expected == amount else { throw kbcError("Kurswert, Gebühren, Steuern und Kontobetrag stimmen nicht überein.") }
    } else {
        guard dividend else {
            throw kbcError("Fremdwährungsbruttowert und gedruckte Kontoumrechnung des Handels sind nicht zuverlässig abgestimmt.")
        }
        let origin = try kbcField(lines, "^Netto (\(kbcMoney)) ([A-Z]{3})$", "Nettoertrag vor Umrechnung").fields
        let quote = try kbcField(lines,
            "^1 ([A-Z]{3}) = (\(kbcNumber)) ([A-Z]{3})$", "Devisenkurs").fields
        let rawRate = try kbcDecimal(quote[2], precision: 10)
        let rate = try kbcInverse(rawRate)
        guard quote[1] == cashCurrency, quote[3] == position.currency, origin[2] == position.currency,
            try kbcDecimal(origin[1]) == expected, rounded(expected * rate) == amount
        else { throw kbcError("Devisenkurs, Nettobetrag und Kontogutschrift stimmen nicht überein.") }
        units = costs.map {
            TransactionUnit(type: $0.type, amount: decimalString(rounded(decimalValue($0.amount) * rate)),
                currency: cashCurrency, forexAmount: $0.amount, forexCurrency: position.currency, exchangeRate: decimalString(rate))
        }
        let settledGross = amount + units.reduce(0) { $0 + decimalValue($1.amount) }
        units.append(TransactionUnit(type: "GROSS_VALUE", amount: decimalString(settledGross),
            currency: cashCurrency, forexAmount: decimalString(position.gross),
            forexCurrency: position.currency, exchangeRate: decimalString(rate)))
    }
    return KBCSecurityBooking(type: dividend ? "DIVIDENDS" : buy ? "BUY" : "SELL",
        date: date, currency: cashCurrency, amount: amount, shares: position.shares, name: position.name,
        isin: identifiers.isin, securityCurrency: position.currency, units: units, note: note, exDate: identifiers.exDate)
}

private func kbcPosition(_ row: String, continuation: String?) throws -> KBCPosition {
    guard let gross = regexFirst(row, "^(.+) (\(kbcMoney)) ([A-Z]{3})$") else {
        throw kbcError("Kurswert und Wertpapierposition fehlen.")
    }
    let amount = try kbcDecimal(gross[2])
    let currency = gross[3]
    let nominal = regexFirst(gross[1], "^([A-Z]{3}) (\(kbcNumber)) (.+)$")
    if let nominal {
        let principal = try kbcDecimal(nominal[2], precision: 8)
        let inline = regexFirst(nominal[3], "^(.+?) aan (\(kbcNumber))%$")
        let follow = continuation.flatMap { regexFirst($0, "^(?:aan )?(\(kbcNumber))%$") }
        guard principal > 0, currency == nominal[1], (inline == nil) != (follow == nil),
            let price = inline?[2] ?? follow?[1],
            try rounded(principal * kbcDecimal(price, precision: 8) / 100) == amount
        else { throw kbcError("Nominalbetrag, Anleihekurs und Kurswert stimmen nicht überein.") }
        let name = inline?[1] ?? (nominal[3].hasSuffix(" aan") ? String(nominal[3].dropLast(4)) : nominal[3])
        return KBCPosition(name: name, shares: principal / 100, currency: currency, gross: amount)
    }
    guard let entry = regexFirst(gross[1], "^(\(kbcNumber)) (.+)$") else {
        throw kbcError("Stückzahl und Wertpapier fehlen.")
    }
    let shares = try kbcDecimal(entry[1], precision: 8)
    let inline = regexFirst(entry[2], "^(.+?) aan (\(kbcNumber))(?: ([A-Z]{3}))?$")
    let follow = continuation.flatMap { regexFirst($0,
        "^(?:.*?aan )?(\(kbcNumber)) ([A-Z]{3})$") }
    let unit: Decimal
    let name: String
    if let inline {
        guard inline[3] == currency || (inline[3].isEmpty && continuation == currency) else {
            throw kbcError("Ausführungs- und Kurswertwährung stimmen nicht überein.")
        }
        unit = try kbcDecimal(inline[2], precision: 8)
        name = inline[1]
    } else if let follow, follow[2] == currency {
        unit = try kbcDecimal(follow[1], precision: 8)
        name = entry[2].hasSuffix(" aan") ? String(entry[2].dropLast(4)) : entry[2]
    } else {
        throw kbcError("Preis je Stück oder Stückwährung ist nicht eindeutig ausgewiesen.")
    }
    guard shares > 0, unit > 0, amount > 0, rounded(shares * unit) == amount else {
        throw kbcError("Stückzahl, Ausführungskurs und Kurswert stimmen nicht überein.")
    }
    return KBCPosition(name: name, shares: shares, currency: currency, gross: amount)
}

private func kbcCosts(_ lines: [String], currency: String) throws -> [TransactionUnit] {
    let basis = " \\(basisbedrag \(kbcNumber) [A-Z]{3}\\)"
    let labels = [
        ("Buitenlandse bronheffing" + basis, "TAX"),
        ("Roerende voorheffing op fondsen", "TAX"),
        ("Roerende voorheffing" + basis, "TAX"),
        ("BTW" + basis, "TAX"),
        ("Beurstaks", "TAX"),
        ("Sec Fee [A-Z]+", "FEE"),
        ("Makelaarsloon", "FEE"),
        ("Makelaarsloon KBC", "FEE"),
        ("Kosten incassostelling" + basis, "FEE"),
    ]
    return try labels.compactMap { label, kind in
        guard let cost = try kbcOptional(lines, "^\(label) (\(kbcMoney)) ([A-Z]{3})$", label) else { return nil }
        guard cost[2] == currency else { throw kbcError("Die gedruckte Steuer oder Gebühr ist in einer anderen Währung ausgewiesen.") }
        return TransactionUnit(type: kind, amount: decimalString(try kbcDecimal(cost[1])), currency: currency)
    }
}

private func kbcAccount(_ context: ImportContext, currency: String) throws -> ImportContext {
    guard ["EUR", "USD"].contains(currency) else { throw kbcError("Die Abrechnungswährung wird nicht unterstützt.") }
    if context.accountCurrency == currency, !context.accountId.isEmpty { return context }
    guard let id = context.currencyAccountIds[currency], !id.isEmpty,
        context.accountCurrency == nil || id != context.accountId,
        !context.currencyAccountIds.contains(where: { $0.key != currency && $0.value == id })
    else { throw kbcError("Für \(currency) fehlt die Kontoauswahl.") }
    var target = context
    target.accountId = id
    target.accountCurrency = currency
    return target
}

private func kbcInverse(_ quote: Decimal) throws -> Decimal {
    guard quote >= Decimal(string: "0.000001")!, quote <= 1_000_000 else {
        throw kbcError("Der Devisenkurs liegt außerhalb des unterstützten Bereichs.")
    }
    let inverse = 1 / quote
    let truncated = rounded(inverse, scale: 10, mode: .down)
    let half = Decimal(string: "0.00000000005")!
    return inverse - truncated > half ? truncated + half * 2 : truncated
}

func kbcDate(_ value: String) throws -> String {
    try importDate(value.replacingOccurrences(of: "/", with: "."))
}

func kbcDecimal(_ value: String, precision: Int = 2) throws -> Decimal {
    decimalValue(try importNumber(value, locale: "de", precision: precision))
}

func kbcMatches(_ lines: [String], _ pattern: String) -> [(index: Int, fields: [String])] {
    lines.enumerated().compactMap { index, line in regexFirst(line, pattern).map { (index, $0) } }
}

func kbcField(_ lines: [String], _ pattern: String, _ label: String) throws -> (index: Int, fields: [String]) {
    let matches = kbcMatches(lines, pattern)
    guard matches.count == 1 else { throw kbcError("\(label) fehlt oder ist mehrdeutig.") }
    return matches[0]
}

private func kbcOptional(_ lines: [String], _ pattern: String, _ label: String) throws -> [String]? {
    let matches = kbcMatches(lines, pattern)
    guard matches.count <= 1 else { throw kbcError("\(label) ist mehrdeutig.") }
    return matches.first?.fields
}

func kbcError(_ reason: String) -> PortfolioIOError {
    .invalid("KBC Group: " + reason)
}
