import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Statement structure based on TradegateAGPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

let tradegateNumber = #"[0-9.,]+"#
let tradegateDay = #"[0-9]{2}\.[0-9]{2}\.[0-9]{4}"#
private let tradegateIssuer =
    #"^Tradegate AG(?:\s*Wertpapierhandelsbank)?\s*·\s*Kurfürstendamm\s+129d\s*·\s*10711\s+Berlin$"#

func isTradegateDocument(_ raw: String) -> Bool {
    raw.contains("Tradegate AG") && !tradegateMatches(tradegateText(raw), tradegateIssuer).isEmpty
}

private func tradegateText(_ raw: String) -> String {
    raw.precomposedStringWithCanonicalMapping.components(separatedBy: .newlines)
        .map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: "\n")
}

func tradegateInvalid(_ message: String) -> PortfolioIOError {
    .invalid("Tradegate: " + message)
}

func tradegateMatches(_ text: String, _ pattern: String) -> [[String]] {
    regexMatches(text, pattern, options: .anchorsMatchLines)
}

func tradegateOne(_ text: String, _ pattern: String, _ label: String) throws -> [String] {
    let rows = tradegateMatches(text, pattern)
    guard rows.count == 1 else { throw tradegateInvalid("\(label) fehlt oder ist mehrdeutig.") }
    return rows[0]
}

func tradegateOptional(_ text: String, _ pattern: String, _ label: String) throws -> [String]? {
    let rows = tradegateMatches(text, pattern)
    guard rows.count <= 1 else { throw tradegateInvalid("\(label) ist mehrfach vorhanden.") }
    return rows.first
}

func tradegateDecimal(_ input: String, precision: Int = 2) throws -> Decimal {
    decimalValue(try importNumber(input, locale: "de", precision: precision))
}

func tradegateNote(_ text: String) throws -> String? {
    try tradegateOptional(text, #"^.*?(Order-/Ref\.nr\. \S.*)$"#, "Orderreferenz")?[1]
}

func tradegateSecurityFields(_ text: String) throws -> (name: String, isin: String, wkn: String) {
    let name = try tradegateOne(text, #"^Wertpapier (\S.*)$"#, "Wertpapiername")[1]
    let isin = try tradegateOne(text, #"^ISIN ([A-Z]{2}[A-Z0-9]{9}[0-9])(?: Gültigkeit .+)?$"#, "ISIN")[1]
    let wkn = try tradegateOne(text, #"^WKN ([A-Z0-9]{6})$"#, "WKN")[1]
    return (name, isin, wkn)
}

func tradegateSecurity(
    _ text: String, currency: String, context: ImportContext, result: inout ImportPreview
) throws -> Security {
    let fields = try tradegateSecurityFields(text)
    let security = try importSecurity(
        &result, context, name: fields.name, isin: fields.isin, wkn: fields.wkn, currency: currency)
    guard security.currency == currency else {
        throw tradegateInvalid("Wertpapierwährung widerspricht dem vorhandenen Titel.")
    }
    return security
}

func tradegateNet(_ text: String) throws -> (amount: Decimal, currency: String) {
    let row = try tradegateOne(
        text, "^Ausmachender Betrag (-?\(tradegateNumber)) ([A-Z]{3})$", "Nettobetrag")
    return (try tradegateDecimal(row[1]), row[2])
}

func tradegateShares(_ text: String) throws -> String {
    let row = try tradegateOne(text, "^Nominal/Stück (\(tradegateNumber)) Stück$", "Stückzahl")
    let shares = try importNumber(row[1], locale: "de")
    guard decimalValue(shares) > 0 else { throw tradegateInvalid("Stückzahl ist null.") }
    return shares
}

func parseTradegatePDF(_ raw: String, context: ImportContext) -> ImportPreview {
    let text = tradegateText(raw)
    var result = ImportPreview(source: "Tradegate AG")
    do {
        guard !tradegateMatches(text, tradegateIssuer).isEmpty else {
            throw tradegateInvalid("Absender fehlt.")
        }
        guard tradegateMatches(text, #"^(?:Storno(?:abrechnung|beleg)?|Stornierung)(?:\s|$)"#).isEmpty else {
            throw tradegateInvalid("Storno benötigt eine belegte Originalzuordnung.")
        }
        let trade = !tradegateMatches(text, #"^Wertpapierabrechnung$"#).isEmpty
        let dividend = !tradegateMatches(text, #"^(?:Ertragsgutschrift|Bardividende(?: Netto)?)$"#).isEmpty
        let advanceTax = !tradegateMatches(text, #"^Vorabpauschale$"#).isEmpty
        let adjustment = !tradegateMatches(text, #"^Durch steuerliche\s*Verrechnungen .+ für den\s*Zeitraum\s*vom\s*[0-9]"#).isEmpty
        let statement = !tradegateMatches(text, #"^Kontoauszug$"#).isEmpty
        guard [trade, dividend, advanceTax, adjustment, statement].filter({ $0 }).count == 1 else {
            throw tradegateInvalid("Unbekannter oder zusammengesetzter Belegtyp.")
        }
        if trade {
            try appendTradegateTrade(text, context: context, result: &result)
        } else if dividend {
            try appendTradegateDividend(text, context: context, result: &result)
        } else if advanceTax {
            try appendTradegateAdvanceTax(text, context: context, result: &result)
        } else if adjustment {
            try appendTradegateTaxAdjustment(text, context: context, result: &result)
        } else {
            try appendTradegateStatement(text, context: context, result: &result)
        }
    } catch {
        result = ImportPreview(source: "Tradegate AG")
        result.errors.append(error.localizedDescription)
    }
    return result
}

private func appendTradegateTrade(
    _ text: String, context: ImportContext, result: inout ImportPreview
) throws {
    let order = try tradegateOne(text, #"^Orderart (Kauf|Verkauf)(?: .*)?$"#, "Orderart")
    let buy = order[1] == "Kauf"
    let quantityRows = tradegateMatches(text, "^Stück ausgeführt (\(tradegateNumber))$")
    let priceRows = tradegateMatches(text, "^Ausführungskurs (\(tradegateNumber)) ([A-Z]{3})$")
    let executions = tradegateMatches(text, "^Handelstag/-zeit (\(tradegateDay)) ([0-9]{2}:[0-9]{2}:[0-9]{2})$")
    guard !quantityRows.isEmpty, quantityRows.count == priceRows.count, quantityRows.count == executions.count,
        priceRows.allSatisfy({ $0[2] == "EUR" })
    else { throw tradegateInvalid("Ausführungen oder Währungen passen nicht zusammen.") }
    let shares = try quantityRows.map { try tradegateDecimal($0[1], precision: 8) }
    let prices = try priceRows.map { try tradegateDecimal($0[1], precision: 8) }
    guard shares.allSatisfy({ $0 > 0 }), prices.allSatisfy({ $0 > 0 }) else {
        throw tradegateInvalid("Ausführung enthält eine Nullmenge oder einen Nullkurs.")
    }
    let executedShares = shares.reduce(0, +)
    let executionValue = zip(shares, prices).reduce(Decimal.zero) { $0 + $1.0 * $1.1 }
    let dates = try executions.map { try importDate($0[1] + " " + $0[2]) }
    let date = dates[0]
    if quantityRows.count > 1 {
        let mixed = try tradegateOne(
            text, "^Daraus ergibt sich ein Mischkurs von (\(tradegateNumber)) EUR für insgesamt (\(tradegateNumber)) Stück\\.$", "Mischkurs")
        let printedPrecision = mixed[1].split(separator: ",").dropFirst().first?.count ?? 0
        guard try tradegateDecimal(mixed[2], precision: 8) == executedShares,
            try tradegateDecimal(mixed[1], precision: 8)
                == rounded(executionValue / executedShares, scale: printedPrecision),
            dates == dates.sorted(), executions.allSatisfy({ $0[1] == executions[0][1] })
        else { throw tradegateInvalid("Teilausführungen stimmen nicht mit der Sammelzeile überein.") }
    }
    let grossRow = try tradegateOne(text, "^Kurswert (\(tradegateNumber)) EUR$", "Kurswert")
    let gross = try tradegateDecimal(grossRow[1])
    guard gross == rounded(executionValue) else { throw tradegateInvalid("Kurswert widerspricht den Ausführungen.") }

    for name in ["Orderprovision", "Fremde Gebühren und Spesen"] {
        let fee = try tradegateOne(text, "^\(name) (\(tradegateNumber)) EUR$", name)
        guard try tradegateDecimal(fee[1]) == 0 else {
            throw tradegateInvalid("Nichtnullige Handelsgebühren sind für dieses Layout nicht belegt.")
        }
    }
    let taxes = try tradegateTaxes(text)
    guard taxes.allSatisfy({ $0.currency == "EUR" }) else {
        throw tradegateInvalid("Fremdwährungssteuer im Handelsbeleg.")
    }
    let charge = taxes.reduce(Decimal.zero) { $0 + $1.amount }
    let net = try tradegateNet(text)
    guard net.currency == "EUR", net.amount > 0, net.amount == gross + (buy ? charge : -charge) else {
        throw tradegateInvalid("Kurswert, Steuern und Nettobetrag stimmen nicht überein.")
    }
    let settlement = try tradegateOne(
        text, "^Der Abrechnungsbetrag i\\. H\\. v\\. (\(tradegateNumber)) EUR .* Valuta \(tradegateDay) (belastet|gutgeschrieben)\\.$", "Gegenbuchung")
    guard try tradegateDecimal(settlement[1]) == net.amount, settlement[2] == (buy ? "belastet" : "gutgeschrieben") else {
        throw tradegateInvalid("Verrechnungskontobetrag oder Buchungsrichtung widerspricht der Abrechnung.")
    }

    let security = try tradegateSecurity(text, currency: "EUR", context: context, result: &result)
    let reference = try tradegateNote(text)
    let limit = try tradegateOptional(text, "^(Limit \(tradegateNumber) EUR)$", "Limit")?[1]
    let notes = [reference, limit].compactMap { $0 }
    try appendImportTransaction(
        &result, context, type: buy ? "BUY" : "SELL", date: date,
        amount: decimalString(net.amount), currency: "EUR", shares: decimalString(executedShares),
        securityID: security.id, units: taxes.filter { $0.amount != 0 }.map(\.nativeUnit),
        note: notes.isEmpty ? nil : notes.joined(separator: " | "))
}
