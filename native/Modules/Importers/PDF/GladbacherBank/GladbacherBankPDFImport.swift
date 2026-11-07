import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Statement variants based on GladbacherBankAGPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

private let gladSource = "Gladbacher Bank AG"
let gladDay = #"[0-9]{2}\.[0-9]{2}\.[0-9]{4}"#
let gladNumber = #"(?:[0-9]{1,3}(?:\.[0-9]{3})+|[0-9]+)(?:,[0-9]+)?"#
private let gladISIN = #"[A-Z]{2}[A-Z0-9]{9}[0-9]"#
let gladCent = Decimal(string: "0.01")!

func isGladbacherBankDocument(_ raw: String) -> Bool {
    guard raw.contains(gladSource) else { return false }
    let text = gladText(raw)
    return !gladMatches(text, #"^Gladbacher Bank AG von 1922 +· +Postfach .+$"#).isEmpty
        || (!gladMatches(text, #"^Gladbacher Bank AG(?: |$)"#).isEmpty
            && !gladMatches(text, #"\bBIC +GENODED1GBM\b"#).isEmpty)
}

func parseGladbacherBankPDF(_ raw: String, context: ImportContext) -> ImportPreview {
    var result = ImportPreview(source: gladSource)
    do {
        let text = gladText(raw)
        let trade = try gladOptional(text, #"^Wertpapier Abrechnung (Kauf|Verkauf)(?: |$)"#, "Handelsabrechnung")
        let income = try gladOptional(text, #"^Dividendengutschrift$"#, "Dividendengutschrift")
        guard (trade != nil) != (income != nil) else {
            throw gladInvalid("Belegart fehlt oder mehrere Belegarten sind vermischt.")
        }
        let position = try GladPosition(text)
        if let trade {
            try parseGladTrade(text, position: position, buy: trade[1] == "Kauf", context: context, result: &result)
        } else {
            try parseGladDividend(text, position: position, context: context, result: &result)
        }
    } catch {
        result = ImportPreview(source: gladSource)
        result.errors = [error.localizedDescription]
    }
    return result
}

private func gladText(_ raw: String) -> String {
    raw.precomposedStringWithCanonicalMapping
        .replacingOccurrences(of: "\u{00a0}", with: " ")
        .replacingOccurrences(of: "\u{202f}", with: " ")
        .components(separatedBy: .newlines)
        .map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: "\n")
}

func gladInvalid(_ message: String) -> PortfolioIOError {
    .invalid("Gladbacher Bank AG: " + message)
}

func gladMatches(_ text: String, _ pattern: String) -> [[String]] {
    regexMatches(text, pattern, options: .anchorsMatchLines)
}

func gladOptional(_ text: String, _ pattern: String, _ label: String) throws -> [String]? {
    let rows = gladMatches(text, pattern)
    guard rows.count <= 1 else { throw gladInvalid("\(label) ist mehrdeutig.") }
    return rows.first
}

func gladOne(_ text: String, _ pattern: String, _ label: String) throws -> [String] {
    guard let row = try gladOptional(text, pattern, label) else {
        throw gladInvalid("\(label) fehlt.")
    }
    return row
}

func gladDecimal(_ value: String, precision: Int = 2) throws -> Decimal {
    decimalValue(try importNumber(value, locale: "de", precision: precision))
}

struct GladPosition {
    let quantity: Decimal
    let name: String
    let isin: String
    let wkn: String

    init(_ text: String) throws {
        let row = try gladOne(
            text, "^Stück (\(gladNumber)) ([^\\n]+?) +(\(gladISIN)) \\(([A-Z0-9]{6})\\)\\n([^\\n]+)$",
            "Wertpapier und Stückzahl")
        quantity = try gladDecimal(row[1], precision: 8)
        let title = row[2].trimmingCharacters(in: .whitespaces)
        let suffix = row[5]
        name = suffix.hasPrefix("Handels-/Ausführungsplatz") ? title : title + " " + suffix
        isin = row[3]
        wkn = row[4]
        guard quantity > 0 else { throw gladInvalid("Stückzahl muss positiv sein.") }
    }

    func security(
        _ result: inout ImportPreview, context: ImportContext, currency: String, accountCurrency: String
    ) throws -> Security {
        let security = try importSecurity(&result, context, name: name, isin: isin, wkn: wkn, currency: currency)
        guard security.isin == nil || security.isin == isin,
              security.currency == currency || security.currency == accountCurrency else {
            throw gladInvalid("ISIN oder Wertpapierwährung widerspricht dem Bestand.")
        }
        return security
    }
}

struct GladRate {
    let currency: String
    let foreign: String
    let value: Decimal

    func unit(type: String, amount: Decimal, foreignAmount: Decimal) -> TransactionUnit {
        TransactionUnit(
            type: type, amount: decimalString(amount), currency: currency,
            forexAmount: decimalString(foreignAmount), forexCurrency: foreign,
            exchangeRate: decimalString(rounded(1 / value, scale: 10)))
    }
}

private func parseGladTrade(
    _ text: String, position: GladPosition, buy: Bool, context: ImportContext, result: inout ImportPreview
) throws {
    let price = try gladOne(text, "^Ausführungskurs (\(gladNumber)) ([A-Z]{3})(?: .*)?$", "Ausführungskurs")
    let gross = try gladOne(text, "^Kurswert (\(gladNumber))(-?) ([A-Z]{3})$", "Kurswert")
    let net = try gladOne(text, "^Ausmachender Betrag (\(gladNumber))(-?) ([A-Z]{3})$", "Ausmachender Betrag")
    let amount = try gladDecimal(net[1])
    let value = try gladDecimal(gross[1])
    let quote = try gladDecimal(price[1], precision: 8)
    let currency = net[3]
    guard amount > 0, quote > 0, price[2] == currency, gross[3] == currency,
          (gross[2] == "-") == buy, (net[2] == "-") == buy, rounded(position.quantity * quote) == value else {
        throw gladInvalid("Ausführungskurs, Kurswert oder Buchungsrichtung widerspricht der Abrechnung.")
    }
    let expenses = try gladCosts(text, currency: currency, rate: nil, securityCurrency: currency)
    let total = expenses.units.reduce(.zero) { $0 + decimalValue($1.amount) }
    let impliedGross = amount + (buy ? -total : total)
    guard impliedGross == value else {
        if !buy, let credit = expenses.flatCreditable, credit > 0, impliedGross == value + credit {
            throw gladInvalid("Ausgewiesener Kurswert \(decimalString(value)) \(currency) weicht vom Original-Brutto \(decimalString(impliedGross)) \(currency) ab. Verrechnetes Quellensteuerguthaben von \(decimalString(credit)) \(currency) würde als eigener Steuerabzug erfasst.")
        }
        throw gladInvalid("Kurswert, Steuern und Gebühren widersprechen dem Nettobetrag.")
    }
    let day = try gladOne(
        text, "^Schlusstag/-Zeit (\(gladDay)) ([0-9]{2}:[0-9]{2}:[0-9]{2})(?: .*)?$", "Schlusstag und Uhrzeit")
    let booked = try gladOne(
        text, "^Den Gegenwert buchen wir mit Valuta (\(gladDay)) zu (Lasten|Gunsten) .+$", "Valuta")
    guard (booked[2] == "Lasten") == buy, try importDate(booked[1]) >= importDate(day[1]) else {
        throw gladInvalid("Kontobuchung widerspricht Handelstag oder Handelsrichtung.")
    }
    let reference = try gladOptional(text, #"^Rechnungsnummer (.+)$"#, "Rechnungsnummer")?[1]
    let limit = try gladOptional(text, #"^Market-Order\n(Limit [^\n]+)$"#, "Handelslimit")?[1]
    let notes = [reference.map { "R.-Nr.: " + $0 }, limit].compactMap { $0 }
    let security = try position.security(&result, context: context, currency: currency, accountCurrency: currency)
    try appendImportTransaction(
        &result, context, type: buy ? "BUY" : "SELL", date: importDate(day[1] + " " + day[2]),
        amount: decimalString(amount), currency: currency, shares: decimalString(position.quantity),
        securityID: security.id, units: expenses.units, note: notes.isEmpty ? nil : notes.joined(separator: " | "))
}

private func parseGladDividend(
    _ text: String, position: GladPosition, context: ImportContext, result: inout ImportPreview
) throws {
    let payment = try gladOne(
        text, "^Zahlbarkeitstag (\(gladDay)) Dividende pro Stück (\(gladNumber)) ([A-Z]{3})$", "Zahlbarkeitstag und Stückdividende")
    let booked = try gladOne(
        text, "^Den Betrag buchen wir mit Wertstellung (\(gladDay)) zu Gunsten .+$", "Wertstellung")
    let net = try gladOne(text, "^Ausmachender Betrag (\(gladNumber))\\+ ([A-Z]{3})$", "Gutschrift")
    let account = net[2]
    let currency = payment[3]
    let price = try gladDecimal(payment[2], precision: 8)
    let amount = try gladDecimal(net[1])
    let foreignGross = rounded(price * position.quantity)
    let fx = try gladOptional(text, "^Devisenkurs ([A-Z]{3}) / ([A-Z]{3}) +(\(gladNumber))$", "Devisenkurs")
    let gross: Decimal
    let rate: GladRate?
    if let fx {
        let row = try gladOne(
            text, "^Dividendengutschrift (\(gladNumber)) ([A-Z]{3}) (\(gladNumber))\\+ ([A-Z]{3})$",
            "Bruttoertrag in beiden Währungen")
        let conversion = try gladDecimal(fx[3], precision: 10)
        gross = try gladDecimal(row[3])
        guard conversion > 0, fx[1] == account, fx[2] == currency, account != currency, row[2] == currency,
              row[4] == account, try gladDecimal(row[1]) == foreignGross,
              abs(rounded(foreignGross / conversion) - gross) <= gladCent else {
            throw gladInvalid("Bruttoertrag und Devisenkurs widersprechen einander.")
        }
        if let copy = try gladOptional(text, "^Umrechnung in \(account) (\(gladNumber)) \(account)$", "Umrechnungsbetrag"),
           try gladDecimal(copy[1]) != gross {
            throw gladInvalid("Ausgewiesene Umrechnungsbeträge widersprechen einander.")
        }
        rate = GladRate(currency: account, foreign: currency, value: conversion)
    } else {
        let row = try gladOne(text, "^Dividendengutschrift (\(gladNumber))\\+ ([A-Z]{3})$", "Bruttoertrag")
        gross = try gladDecimal(row[1])
        guard account == currency, row[2] == currency, gross == foreignGross else {
            throw gladInvalid("Ausschüttungswährung oder Bruttoertrag ist nicht eindeutig belegt.")
        }
        rate = nil
    }
    let security = try position.security(&result, context: context, currency: currency, accountCurrency: account)
    let expenses = try gladCosts(text, currency: account, rate: rate, securityCurrency: security.currency)
    let total = expenses.units.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
    guard amount > 0, price > 0, gross - total == amount else {
        throw gladInvalid("Ausschüttung und Steuerabzug widersprechen der Gutschrift.")
    }
    var units = expenses.units
    if let rate, security.currency != account {
        units.insert(rate.unit(type: "GROSS_VALUE", amount: gross, foreignAmount: foreignGross), at: 0)
    }
    let date = try importDate(booked[1])
    let paymentDate = try importDate(payment[1])
    let rawEx = try gladOptional(text, "^Ex-Tag (\(gladDay))(?: .*)?$", "Ex-Tag")?[1]
    let exDate = try rawEx.map { try importDate($0) }
    guard paymentDate <= date, (exDate ?? paymentDate) <= paymentDate else {
        throw gladInvalid("Ex-Tag, Zahlbarkeitstag und Wertstellung widersprechen einander.")
    }
    let reference = Set(gladMatches(text, #"^Abrechnungsnr\. +([0-9]+)$"#).map { $0[1] })
    guard reference.count <= 1 else { throw gladInvalid("Abrechnungsnummer ist mehrdeutig.") }
    let kind = try gladOptional(text, #"^.*Art der Dividende (.+)$"#, "Dividendenart")?[1]
    let notes = [reference.first.map { "Abrechnungsnr.: " + $0 }, kind].compactMap { $0 }
    try appendImportTransaction(
        &result, context, type: "DIVIDENDS", date: date, amount: decimalString(amount), currency: account,
        shares: decimalString(position.quantity), securityID: security.id, units: units,
        note: notes.isEmpty ? nil : notes.joined(separator: " | "))
    result.transactions[result.transactions.count - 1].exDate = exDate
}
