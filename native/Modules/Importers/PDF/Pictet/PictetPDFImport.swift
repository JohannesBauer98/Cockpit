import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Statement variants based on PictetCieGruppeSAPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

private let pictetSource = "Banque Pictet & Cie SA"
private let pictetDay = #"[0-9]{2}\.[0-9]{2}\.[0-9]{4}"#
private let pictetNumber = #"(?:[0-9]{1,3}(?:['’ ][0-9]{3})+|[0-9]+)(?:\.[0-9]+)?"#
private let pictetISIN = #"[A-Z]{2}[A-Z0-9]{9}[0-9]"#

func isPictetDocument(_ raw: String) -> Bool {
    raw.contains(pictetSource)
        && !pictetMatches(pictetText(raw), #"^(?:Banque Pictet & Cie SA|[A-Z0-9]+ Banque Pictet & Cie SA / Route des Acacias .+)$"#).isEmpty
}

func parsePictetPDF(_ raw: String, context: ImportContext) -> ImportPreview {
    var result = ImportPreview(source: pictetSource)
    do {
        let text = pictetText(raw)
        let reference = try pictetOne(
            text, #"^(Transaction no\.: [0-9]+)(?: .*)?$"#, "Transaktionsreferenz")[1]
        let title = try pictetOne(text, #"^(STOCK EXCHANGE|SECURITY EVENT)$"#, "Belegart")[1]
        let identity = try pictetOne(
            text, "^ISIN: (\(pictetISIN)) +.*Value date (\(pictetDay)) *Booking date (\(pictetDay))$",
            "ISIN, Valuta und Buchungstag")
        let currency = try pictetOne(
            text, #"^Current account \S+\.([A-Z]{3})/\S+ +IBAN(?: |$)"#, "Kontowährung")[1]
        let booking = try importDate(identity[3])
        let valueDate = try importDate(identity[2])
        guard booking <= valueDate else { throw pictetInvalid("Valuta liegt vor dem Buchungstag.") }
        let units = try pictetCosts(text, currency: currency)
        if title == "STOCK EXCHANGE" {
            try parsePictetTrade(text, currency: currency, booking: booking, isin: identity[1], reference: reference,
                                 units: units, context: context, result: &result)
        } else {
            try parsePictetIncome(text, currency: currency, booking: booking, isin: identity[1], reference: reference,
                                  units: units, context: context, result: &result)
        }
    } catch {
        result = ImportPreview(source: pictetSource)
        result.errors = [error.localizedDescription]
    }
    return result
}

private func pictetText(_ raw: String) -> String {
    raw.precomposedStringWithCanonicalMapping
        .replacingOccurrences(of: "\u{00a0}", with: " ")
        .replacingOccurrences(of: "\u{202f}", with: " ")
        .components(separatedBy: .newlines)
        .map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: "\n")
}

private func pictetInvalid(_ message: String) -> PortfolioIOError {
    .invalid("Banque Pictet & Cie SA: " + message)
}

private func pictetMatches(_ text: String, _ pattern: String) -> [[String]] {
    regexMatches(text, pattern, options: .anchorsMatchLines)
}

private func pictetOptional(_ text: String, _ pattern: String, _ label: String) throws -> [String]? {
    let rows = pictetMatches(text, pattern)
    guard rows.count <= 1 else { throw pictetInvalid("\(label) ist mehrdeutig.") }
    return rows.first
}

private func pictetOne(_ text: String, _ pattern: String, _ label: String) throws -> [String] {
    guard let row = try pictetOptional(text, pattern, label) else {
        throw pictetInvalid("\(label) fehlt.")
    }
    return row
}

private func pictetDecimal(_ value: String, precision: Int = 2) throws -> Decimal {
    decimalValue(try importNumber(value.replacingOccurrences(of: "’", with: "'"), locale: "en", precision: precision))
}

private func pictetCosts(_ text: String, currency: String) throws -> [TransactionUnit] {
    let labels = [("Swiss stamp duty", "TAX"), ("Transaction taxes", "TAX"), ("Brokerage", "FEE"),
                  ("Execution fees", "FEE"), ("Third party settlement fees", "FEE")]
    return try labels.compactMap { label, type in
        let markers = pictetMatches(text, "^\(label)(?: |$)")
        guard !markers.isEmpty else { return nil }
        let row = try pictetOne(text, "^\(label) ([A-Z]{3}) -(\(pictetNumber))(?: |$)", label)
        guard markers.count == 1, row[1] == currency else {
            throw pictetInvalid("Gebühr oder Steuer ist mehrdeutig oder verwendet eine abweichende Währung.")
        }
        return TransactionUnit(type: type, amount: decimalString(try pictetDecimal(row[2])), currency: currency)
    }
}

private func pictetGross(_ text: String, currency: String) throws -> Decimal {
    let rows = pictetMatches(text, "Gross amount ([A-Z]{3}) (-?\(pictetNumber))(?: |$)")
    guard let first = rows.first, rows.count == pictetMatches(text, "Gross amount ").count else {
        throw pictetInvalid("Ein ausgewiesener Bruttobetrag fehlt oder ist unvollständig.")
    }
    let amount = try pictetDecimal(first[2])
    for row in rows {
        guard row[1] == currency, try pictetDecimal(row[2]) == amount else {
            throw pictetInvalid("Ausgewiesene Bruttobeträge oder Währungen widersprechen einander.")
        }
    }
    return amount
}

private struct PictetTradePosition {
    let buy: Bool
    let currency: String
    let name: String
    let quantity: Decimal
    let price: Decimal
    let nominal: Bool

    var shares: String { decimalString(nominal ? rounded(quantity / 100, scale: 8) : quantity) }
}

private func pictetTradePosition(_ text: String) throws -> PictetTradePosition {
    let equity = try pictetOptional(
        text, "^(Purchase|Sale) (-?\(pictetNumber)) (.+) at ([A-Z]{3}) (\(pictetNumber))$", "Wertpapier")
    let bond = try pictetOptional(
        text, "^(Purchase|Sale) ([A-Z]{3}) (-?\(pictetNumber)) (.+) at (\(pictetNumber))%$", "Anleihe")
    guard (equity != nil) != (bond != nil), let row = equity ?? bond else {
        throw pictetInvalid("Handelsposition fehlt oder ist mehrdeutig.")
    }
    let nominal = bond != nil
    let shares = try pictetDecimal(row[nominal ? 3 : 2], precision: 8)
    let price = try pictetDecimal(row[5], precision: 8)
    let buy = row[1] == "Purchase"
    guard shares != 0, price > 0, !buy || shares > 0 else {
        throw pictetInvalid("Stückzahl und Kurs müssen zur Handelsrichtung passen.")
    }
    return PictetTradePosition(
        buy: buy, currency: row[nominal ? 2 : 4], name: row[nominal ? 4 : 3],
        quantity: abs(shares), price: price, nominal: nominal)
}

private func parsePictetTrade(
    _ text: String, currency: String, booking: String, isin: String, reference: String, units: [TransactionUnit],
    context: ImportContext, result: inout ImportPreview
) throws {
    let position = try pictetTradePosition(text)
    let gross = try pictetGross(text, currency: currency)
    let net = try pictetOne(
        text, "^Net amount (?:Other *)?([A-Z]{3}) (-?\(pictetNumber))(?: |$)", "Nettobetrag")
    let signed = try pictetDecimal(net[2])
    let expenses = units.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
    let expectedGross = rounded(position.quantity * position.price / (position.nominal ? 100 : 1))
    guard net[1] == currency, position.currency == currency,
          (position.buy ? gross < 0 && signed < 0 : gross > 0 && signed > 0),
          abs(gross) == expectedGross, gross - expenses == signed else {
        throw pictetInvalid("Handelswährung, Kurswert oder Kosten passen nicht zum Nettobetrag.")
    }
    if !pictetMatches(text, #"^Interest "#).isEmpty {
        let interest = try pictetOne(text, "^Interest ([A-Z]{3}) (-?\(pictetNumber))(?: |$)", "Stückzins")
        guard interest[1] == currency, try pictetDecimal(interest[2]) == 0 else {
            throw pictetInvalid("Der Stückzins benötigt eine gesonderte Prüfung.")
        }
    }
    let label = position.nominal ? "nominal " + currency : "quantity"
    if !pictetMatches(text, #"Executed (?:quantity|nominal)"#).isEmpty {
        let execution = try pictetOne(
            text, "Executed \(label) (-?\(pictetNumber))(?: *Execution price| |$)", "Ausgeführte Stückzahl")
        guard try abs(pictetDecimal(execution[1], precision: 8)) == position.quantity else {
            throw pictetInvalid("Ausgeführte Stückzahl weicht von der Position ab.")
        }
    }
    let order = try pictetOne(
        text, "^Order date (\(pictetDay)) at ([0-9]{2}):([0-9]{2}):([0-9]{2}) (am|pm)$", "Auftragszeit")
    guard let hour = Int(order[2]), (1...12).contains(hour) else {
        throw pictetInvalid("Auftragszeit verwendet keine gültige 12-Stunden-Angabe.")
    }
    let converted = hour % 12 + (order[5] == "pm" ? 12 : 0)
    let date = try importDate(order[1] + String(format: " %02d:%@:%@", converted, order[3], order[4]))
    guard date.prefix(10) <= booking.prefix(10) else { throw pictetInvalid("Auftrag liegt nach der Buchung.") }
    let security = try pictetSecurity(position.name, isin: isin, currency: currency, context: context, result: &result)
    try appendImportTransaction(
        &result, context, type: position.buy ? "BUY" : "SELL", date: date, amount: decimalString(abs(signed)),
        currency: currency, shares: position.shares, securityID: security.id, units: units, note: reference)
}

private func parsePictetIncome(
    _ text: String, currency: String, booking: String, isin: String, reference: String, units: [TransactionUnit],
    context: ImportContext, result: inout ImportPreview
) throws {
    _ = try pictetOne(text, #"^Ordinary dividend$"#, "Dividendenart")
    let position = try pictetOne(
        text, "^(.+) (\(pictetNumber)) GeneralTrade date (\(pictetDay))$", "Dividendenposition")
    let detail = try pictetOne(
        text, "^(\(pictetNumber)) +Quantity held +(\(pictetNumber)) *Net amount ([A-Z]{3}) +Income per unit ([A-Z]{3}) (\(pictetNumber)) *Gross amount ",
        "Nettodividende, Stückzahl und Ausschüttung je Stück")
    let shares = try pictetDecimal(position[2], precision: 8)
    let held = try pictetDecimal(detail[2], precision: 8)
    let price = try pictetDecimal(detail[5], precision: 8)
    let amount = try pictetDecimal(detail[1])
    let gross = try pictetGross(text, currency: currency)
    let expenses = units.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
    guard shares > 0, shares == held, amount > 0, detail[3] == currency, detail[4] == currency,
          gross == rounded(shares * price), amount == gross - expenses else {
        throw pictetInvalid("Stückdividende, Bruttobetrag und Gutschrift widersprechen einander.")
    }
    let dates = try pictetOne(text, "Ex date (\(pictetDay)) *Payment date (\(pictetDay))(?: |$)", "Ex- und Zahlungstag")
    let exDate = try importDate(dates[1])
    let payment = try importDate(dates[2])
    guard exDate <= payment, payment == booking else {
        throw pictetInvalid("Ex-Tag, Zahlungstag und Buchungstag widersprechen einander.")
    }
    let security = try pictetSecurity(position[1], isin: isin, currency: currency, context: context, result: &result)
    try appendImportTransaction(
        &result, context, type: "DIVIDENDS", date: booking, amount: decimalString(amount), currency: currency,
        shares: decimalString(shares), securityID: security.id, units: units, note: reference)
    result.transactions[result.transactions.count - 1].exDate = exDate
}

private func pictetSecurity(
    _ name: String, isin: String, currency: String, context: ImportContext, result: inout ImportPreview
) throws -> Security {
    let security = try importSecurity(&result, context, name: name, isin: isin, currency: currency)
    guard security.currency == currency else { throw pictetInvalid("Wertpapierwährung widerspricht dem vorhandenen Titel.") }
    return security
}
