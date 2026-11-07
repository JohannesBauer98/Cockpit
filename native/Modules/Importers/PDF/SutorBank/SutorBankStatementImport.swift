import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Securities account movements based on SutorBankGmbHPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

private let sutorStatementCurrency = #"(?:[A-Z]{3}|[A-Z]{2}\p{Sc})"#
private let sutorStatementFeeKind = #"Verwaltungsgebühr/Vertriebskosten|Verwaltgebühr/Vertriebskosten|Kontoführungs-u\.Depotgebühren|Depot- u\. Verwaltgebühr|Kontoführungsgebühr|Servicegebühr|Vermögensverwaltungsgebühr"#
private let sutorStatementFeePrefix = #"(?:anteil\.|Gebühr(?:en)? (?:anteil\.|anteilige )?)?"#

private enum SutorStatementKind: Int {
    case trade, dividend, movement, tax, fee
}

func parseSutorBankStatement(_ lines: [String]) throws -> [SutorBooking] {
    let row = "^(" + sutorDay + ") (" + sutorDay + ") (.+)$"
    let incomplete = "^" + sutorDay + " (?:Kauf|Verkauf|Übertrag|Storno|Ausschüttung|Einzahlung|Auszahlung|Überweisung|Umbuchung|Gebühr|Steuerbuchung|-?" +
        sutorNumber + ")(?: |$)"
    var bookings: [SutorStatementKind: [SutorBooking]] = [:]
    for (index, line) in lines.enumerated() {
        try Task.checkCancellation()
        guard let dated = regexFirst(line, row) else {
            if regexFirst(line, incomplete) != nil {
                throw sutorError("Buchungs- oder Valutadatum der Umsatzzeile fehlt.")
            }
            continue
        }
        let details = index + 1 < lines.count ? lines[index + 1] : ""
        let (kind, booking) = try sutorStatementRow(dated[3], posting: dated[1], value: dated[2], details: details)
        bookings[kind, default: []].append(booking)
    }
    return [SutorStatementKind.trade, .dividend, .movement, .tax, .fee].flatMap { bookings[$0] ?? [] }
}

private func sutorStatementRow(
    _ row: String, posting: String, value: String, details: String
) throws -> (SutorStatementKind, SutorBooking) {
    if row.hasPrefix("Übertrag ") || row.hasPrefix("Storno Kauf ") || row.hasPrefix("Storno Verkauf ") {
        throw sutorError("Depotübertrag oder Handelsstorno benötigt die ursprüngliche Buchung oder einen belegten Einstand.")
    }
    if let booking = try sutorStatementTrade(row, date: value, details: details) {
        return (.trade, booking)
    }
    let date = try importDate(value)
    if row.hasPrefix("Ausschüttung ") {
        return (.dividend, try sutorStatementDividend(row, date: date, details: details))
    }
    let cash = " - (-?" + sutorNumber + ")$"
    if let movement = regexFirst(row, "^(Einzahlung|Auszahlung|Überweisung) (.+)" + cash) {
        let amount = try sutorAmount(movement[3])
        if movement[1] == "Einzahlung" && decimalValue(amount) <= 0 {
            throw sutorError("Einzahlung hat ein widersprüchliches Vorzeichen.")
        }
        if movement[1] == "Auszahlung" && decimalValue(amount) >= 0 {
            throw sutorError("Auszahlung hat ein widersprüchliches Vorzeichen.")
        }
        return (.movement, SutorBooking(type: movement[1] == "Einzahlung" ? "DEPOSIT" : "REMOVAL", date: date,
            amount: absolute(amount), note: movement[2]))
    }
    if let legacy = regexFirst(row, "^(" + sutorNumber + ") (Zulage [0-9]{4}|automatischer Lastschrifteinzug)(?:[: ].*)?$") {
        return (.movement, SutorBooking(type: "DEPOSIT", date: date, amount: try sutorAmount(legacy[1]), note: legacy[2]))
    }
    if let removal = regexFirst(row, "^(Umbuchung Verrechnung Nachlasskapitale) - (" + sutorNumber + ")$") {
        return (.movement, SutorBooking(type: "REMOVAL", date: date, amount: try sutorAmount(removal[2]), note: removal[1]))
    }
    if let tax = regexFirst(row, "^Steuerbuchung (?:KapSt|SolZ)[0-9]{4}(Vorabpauschale .+) - -(" + sutorNumber + ")$") {
        return (.tax, SutorBooking(type: "TAXES", date: date, amount: try sutorAmount(tax[2]), note: tax[1]))
    }
    if let fee = try sutorStatementFee(row, date: date, posting: posting, value: value) {
        return (.fee, fee)
    }
    throw sutorError("Der Depotbericht enthält eine noch nicht belegte Umsatzzeile.")
}

private func sutorStatementTrade(_ row: String, date: String, details: String) throws -> SutorBooking? {
    let trade = "^(Kauf Kauf|Verkauf Verkauf|Kauf Switch in|Verkauf Switch ex|Verkauf Gebührentilgung) (.+)$"
    if let kind = regexFirst(row, trade) {
        return try sutorModernTrade(kind[2], kind: kind[1], date: date, details: details)
    }
    let legacy = "^(-?" + sutorNumber + ") (Kauf|Gebührentilgung) (.+?) (?:(" + sutorNumber + ") )?(" +
        sutorNumber + ")(?: (" + sutorStatementCurrency + "))? (-?" + sutorNumber + ")$"
    guard let row = regexFirst(row, legacy) else { return nil }
    let sale = row[2] == "Gebührentilgung"
    let amount = try sutorAmount(row[1])
    let shares = try importNumber(row[7], locale: "de")
    guard sale == (decimalValue(shares) < 0), sale == (decimalValue(amount) > 0) else {
        throw sutorError("Betrag und Stückzahl der Depotbuchung widersprechen der Handelsart.")
    }
    return SutorBooking(type: sale ? "SELL" : "BUY", date: try importDate(date), amount: absolute(amount),
        shares: absolute(shares), fund: SutorFund(name: row[3]), note: sale ? "Gebührentilgung" : nil)
}

private func sutorModernTrade(_ trade: String, kind: String, date: String, details: String) throws -> SutorBooking {
    let detailPattern = #"^(?:([0-9]{2}:[0-9]{2}) .+?|außerbörslich) ("# + sutorISIN + ") " +
        sutorNumber + " (" + sutorStatementCurrency + ")(?: -(" + sutorNumber + "))?$"
    guard let meta = regexFirst(details, detailPattern) else {
        throw sutorError("ISIN, Handelsplatz oder Abrechnungskurs fehlen in der folgenden Zeile.")
    }
    let sale = kind.hasPrefix("Verkauf")
    let fx = meta[3] != "EUR"
    let quote = fx ? " (" + sutorNumber + ")" : ""
    var taxUnits: [TransactionUnit] = []
    let name: String
    let amount: String
    let shares: String
    if !meta[4].isEmpty {
        let pattern = "^(.+) -(" + sutorNumber + ")" + quote + " (" + sutorNumber + ") (" +
            sutorNumber + ") -(" + sutorNumber + ")$"
        guard sale, !meta[1].isEmpty, let taxed = regexFirst(trade, pattern) else {
            throw sutorError("Steuern sind keinem belegten Verkauf zugeordnet.")
        }
        let shift = fx ? 1 : 0
        name = taxed[1]
        shares = try importNumber(taxed[2], locale: "de")
        amount = try sutorAmount(taxed[3 + shift])
        let taxes = try sutorMoney(taxed[5 + shift]) + sutorMoney(meta[4])
        let gross = try sutorMoney(taxed[4 + shift])
        guard gross == decimalValue(amount) + taxes, taxes > 0 else {
            throw sutorError("Steuern, Brutto- und Nettobetrag des Verkaufs stimmen nicht überein.")
        }
        taxUnits = [TransactionUnit(type: "TAX", amount: decimalString(taxes), currency: "EUR")]
    } else {
        let signs = sale ? ("-", "") : ("", "-")
        let pattern = "^(.+?) " + signs.0 + "(" + sutorNumber + ")" + quote + " " + signs.1 + "(" + sutorNumber + ")$"
        guard let plain = regexFirst(trade, pattern), !fx || !meta[1].isEmpty else {
            throw sutorError("Vorzeichen, Betrag oder Wechselkurs der Depotbuchung fehlen.")
        }
        name = plain[1]
        shares = try importNumber(plain[2], locale: "de")
        amount = try sutorAmount(plain[fx ? 4 : 3])
    }
    let dateTime = try importDate(date + (meta[1].isEmpty ? "" : "T" + meta[1]))
    return SutorBooking(type: sale ? "SELL" : "BUY", date: dateTime, amount: amount, shares: shares,
        fund: SutorFund(name: name, isin: meta[2]), note: kind == "Verkauf Gebührentilgung" ? "Gebührentilgung" : nil,
        units: taxUnits)
}

private func sutorStatementDividend(_ row: String, date: String, details: String) throws -> SutorBooking {
    let pattern = "^Ausschüttung Betrag der Ausschüttung (.+?) - (" + sutorNumber + ")(?: (" +
        sutorNumber + ") -(" + sutorNumber + "))?$"
    let detailPattern = "^(" + sutorISIN + ") " + sutorStatementCurrency + "(?: -(" + sutorNumber + "))?$"
    guard let payout = regexFirst(row, pattern), let meta = regexFirst(details, detailPattern),
          payout[4].isEmpty == meta[2].isEmpty else {
        throw sutorError("Ausschüttung, Fonds oder Steuern sind nicht eindeutig zugeordnet.")
    }
    let amount = try sutorAmount(payout[2])
    var units: [TransactionUnit] = []
    if !payout[4].isEmpty {
        let taxes = try sutorMoney(payout[4]) + sutorMoney(meta[2])
        guard try sutorMoney(payout[3]) == decimalValue(amount) + taxes, taxes > 0 else {
            throw sutorError("Steuern und Ausschüttungsbetrag stimmen nicht überein.")
        }
        units = [TransactionUnit(type: "TAX", amount: decimalString(taxes), currency: "EUR")]
    }
    return SutorBooking(type: "DIVIDENDS", date: date, amount: amount, fund: SutorFund(name: payout[1], isin: meta[1]),
        units: units)
}

private func sutorStatementFee(_ row: String, date: String, posting: String, value: String) throws -> SutorBooking? {
    let kind = "(" + sutorStatementFeeKind + ")"
    if let refund = regexFirst(row, "^Storno Storno " + sutorStatementFeePrefix + kind + ".* - (" + sutorNumber + ")$") {
        return SutorBooking(type: "FEES_REFUND", date: try importDate(posting), amount: try sutorAmount(refund[2]),
            note: "Storno " + refund[1] + " vom " + value)
    }
    if let legacy = regexFirst(row, "^-(" + sutorNumber + ") " + sutorStatementFeePrefix + kind + ".*$") {
        return SutorBooking(type: "FEES", date: date, amount: try sutorAmount(legacy[1]), note: legacy[2])
    }
    let end = " - -(" + sutorNumber + ")$"
    let dated = #"(Kontoführungs-u\.Depotgeb\.[0-9]\. ?Hj\. [0-9]{4})"#
    if let fee = regexFirst(row, "^" + sutorStatementFeePrefix + dated + end)
        ?? regexFirst(row, "^" + sutorStatementFeePrefix + kind + ".*" + end)
        ?? regexFirst(row, "^(?:Umbuchung )(Umbuchung Geld)" + end) {
        return SutorBooking(type: "FEES", date: date, amount: try sutorAmount(fee[2]), note: fee[1])
    }
    return nil
}

private func sutorMoney(_ raw: String) throws -> Decimal { decimalValue(try sutorAmount(raw)) }
