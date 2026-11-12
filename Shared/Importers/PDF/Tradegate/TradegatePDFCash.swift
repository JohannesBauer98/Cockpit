import ImportKit
// SPDX-License-Identifier: EPL-1.0
import Foundation
import PortfolioCore

func appendTradegateAdvanceTax(
    _ text: String, context: ImportContext, result: inout ImportPreview
) throws {
    _ = try tradegateOne(text, "^Vorabpauschale \(tradegateNumber) EUR pro Stück$", "Vorabpauschale pro Stück")
    let net = try tradegateNet(text)
    guard net.currency == "EUR", net.amount <= 0 else {
        throw tradegateInvalid("Vorabpauschale hat eine unklare Belastungsrichtung.")
    }
    let shares = try tradegateShares(text)
    let date = try importDate(tradegateOne(text, "^Ex-Datum (\(tradegateDay))$", "Buchungsdatum")[1])
    let taxes = try tradegateTaxes(text)
    let amount = -net.amount
    guard taxes.allSatisfy({ $0.currency == "EUR" }),
        taxes.reduce(Decimal.zero, { $0 + $1.amount }) == amount
    else { throw tradegateInvalid("Steuerkomponenten stimmen nicht mit der Vorabpauschale überein.") }
    if amount == 0 {
        let fields = try tradegateSecurityFields(text)
        let reason = "Vorabpauschale ohne Kontobelastung"
        result.skippedItems = [ImportSkippedItem(
            reason: reason, date: date, amount: "0", currency: "EUR", shares: shares, isin: fields.isin)]
        result.warnings.append(reason)
        return
    }
    let settlement = try tradegateOne(
        text, "^.* Verrechnungskonto mit Valuta (\(tradegateDay)) belastet\\.$", "Valuta")
    guard try importDate(settlement[1]) == date else {
        throw tradegateInvalid("Valuta weicht vom Buchungsdatum der Vorabpauschale ab.")
    }
    let security = try tradegateSecurity(text, currency: "EUR", context: context, result: &result)
    try appendImportTransaction(
        &result, context, type: "TAXES", date: date, amount: decimalString(amount),
        currency: "EUR", shares: shares, securityID: security.id, note: tradegateNote(text))
}

func appendTradegateTaxAdjustment(
    _ text: String, context: ImportContext, result: inout ImportPreview
) throws {
    let interval = try tradegateOne(
        text, "^Durch steuerliche\\s*Verrechnungen .+ für den\\s*Zeitraum\\s*vom\\s*(\(tradegateDay))\\s*bis\\s+(\(tradegateDay))$", "Steuerzeitraum")
    let total = try tradegateOne(
        text, "^(Gutgeschriebener Betrag|Belastung) (-?\(tradegateNumber))$", "Steuerbetrag")
    let amount = try tradegateDecimal(total[2])
    let debit = total[1] == "Belastung"
    guard debit ? amount < 0 : amount > 0 else {
        throw tradegateInvalid("Vorzeichen der Steuerbuchung ist widersprüchlich.")
    }
    var components = Decimal.zero
    for name in ["Kapitalertragsteuer", "Solidaritätszuschlag", "Kirchensteuer"] {
        let row = try tradegateOne(text, "^\(name) (-?\(tradegateNumber))$", name)
        components += try tradegateDecimal(row[1])
    }
    guard amount == components else { throw tradegateInvalid("Steuerbetrag stimmt nicht mit seinen Einzelbeträgen überein.") }
    let date = try importDate(interval[2])
    guard try importDate(interval[1]) <= date else { throw tradegateInvalid("Ungültiger Steuerzeitraum.") }
    let period = interval[1] + " - " + interval[2]
    let note = try tradegateNote(text).map { $0 + " | " + period } ?? period
    try appendImportTransaction(
        &result, context, type: debit ? "TAXES" : "TAX_REFUND", date: date,
        amount: decimalString(abs(amount)), currency: "EUR", note: note)
}

func appendTradegateStatement(
    _ text: String, context: ImportContext, result: inout ImportPreview
) throws {
    let lines = text.components(separatedBy: "\n")
    let opens = lines.indices.filter { lines[$0].hasPrefix("Alter Kontostand per ") }
    let closes = lines.indices.filter { lines[$0].hasPrefix("Neuer Kontostand per ") }
    guard opens.count == 1, closes.count == 1, opens[0] < closes[0] else {
        throw tradegateInvalid("Anfangs- und Endsaldo fehlen oder sind mehrdeutig.")
    }
    let openIndex = opens[0], closeIndex = closes[0]
    for name in ["Führung Verrechnungskonto", "Depotführung", "Saldo Rechnungsabschluss"] {
        if let annex = try tradegateOptional(text, "^\(name) (-?\(tradegateNumber))(?: EUR)?$", name),
            try tradegateDecimal(annex[1]) != 0
        {
            throw tradegateInvalid("Nichtnulliger Rechnungsabschluss benötigt eine eigene Buchungsregel.")
        }
    }
    let balancePattern = "Kontostand per (\(tradegateDay)) (-?\(tradegateNumber)) EUR$"
    guard let opening = regexFirst(lines[openIndex], balancePattern),
        let closing = regexFirst(lines[closeIndex], balancePattern)
    else { throw tradegateInvalid("Kontoauszug ist nicht eindeutig in EUR ausgestellt.") }
    let start = try importDate(opening[1]), end = try importDate(closing[1])
    var balance = try tradegateDecimal(opening[2])
    for line in lines[(openIndex + 1)..<closeIndex] {
        try Task.checkCancellation()
        if line.isEmpty || line.hasPrefix("Order-/") || line.hasPrefix("Ref.nr.") { continue }
        // The second payment line contains the IBAN and the separately printed value date.
        if regexFirst(line, "^[A-Za-z]{2}[A-Za-z0-9 ]+ \(tradegateDay)$") != nil { continue }
        guard let row = regexFirst(
            line, "^([0-9]+) (Einzahlung|Auszahlung) (\(tradegateDay)) (-?\(tradegateNumber))$")
        else { throw tradegateInvalid("Unbekannte oder unvollständige Kontoauszugszeile.") }
        let amount = try tradegateDecimal(row[4])
        let debit = row[2] == "Auszahlung"
        let date = try importDate(row[3])
        guard (debit ? amount < 0 : amount > 0), start <= date, date <= end else {
            throw tradegateInvalid("Buchungsrichtung oder Buchungsdatum widerspricht dem Kontoauszug.")
        }
        balance += amount
        try appendImportTransaction(
            &result, context, type: debit ? "REMOVAL" : "DEPOSIT", date: date,
            amount: decimalString(abs(amount)), currency: "EUR", note: "Ref.nr. " + row[1])
    }
    guard !result.transactions.isEmpty, try balance == tradegateDecimal(closing[2]) else {
        throw tradegateInvalid("Buchungsbeträge stimmen nicht mit dem Endsaldo überein.")
    }
}
