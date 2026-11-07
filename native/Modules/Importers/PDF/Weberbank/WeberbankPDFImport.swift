import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Statement variants based on WeberbankPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

private let weberSource = "Weberbank Actiengesellschaft"
let weberDay = #"[0-9]{2}\.[0-9]{2}\.[0-9]{4}"#
let weberNumber = #"(?:[0-9]{1,3}(?:\.[0-9]{3})+|[0-9]+)(?:,[0-9]+)?"#
private let weberISIN = #"[A-Z]{2}[A-Z0-9]{9}[0-9]"#
let weberCent = Decimal(string: "0.01")!
private let weberTaxHeading = #"^Steuerliche Ausgleichrechnung$"#

func isWeberbankDocument(_ raw: String) -> Bool {
    regexFirst(raw, #"\b(?:BLZ +(?:10120100|101 201 00)|BIC[ \t\r\n]+WELADED1WBB)\b"#) != nil
}

func parseWeberbankPDF(_ raw: String, context: ImportContext) -> ImportPreview {
    var result = ImportPreview(source: weberSource)
    do {
        let text = weberText(raw)
        let trade = try weberOptional(text, #"^Wertpapier Abrechnung (Kauf|Verkauf)(?: |$)"#, "Handelsabrechnung")
        let income = try weberOptional(text, #"^(Dividendengutschrift|Zinsgutschrift)$"#, "Ertragsabrechnung")
        guard (trade != nil) != (income != nil) else {
            throw weberInvalid("Belegart fehlt oder mehrere Belegarten sind vermischt.")
        }
        if let trade {
            let tax = try weberOptional(text, weberTaxHeading, "Steuerliche Ausgleichrechnung")
            let parts = tax.map { text.components(separatedBy: "\n" + $0[0] + "\n") } ?? [text]
            guard tax == nil || (parts.count == 2 && !parts[1].isEmpty) else {
                throw weberInvalid("Die steuerliche Ausgleichrechnung ist unvollständig.")
            }
            try parseWeberTrade(parts[0], fullText: text, refund: parts.dropFirst().first,
                                buy: trade[1] == "Kauf", context: context, result: &result)
        } else if let income {
            guard weberMatches(text, weberTaxHeading).isEmpty else {
                throw weberInvalid("Ertrag und steuerliche Ausgleichrechnung sind vermischt.")
            }
            try parseWeberIncome(text, coupon: income[1] == "Zinsgutschrift", context: context, result: &result)
        }
    } catch {
        result = ImportPreview(source: weberSource)
        result.errors = [error.localizedDescription]
    }
    return result
}

private func weberText(_ raw: String) -> String {
    raw.precomposedStringWithCanonicalMapping
        .replacingOccurrences(of: "\u{00a0}", with: " ")
        .replacingOccurrences(of: "\u{202f}", with: " ")
        .components(separatedBy: .newlines)
        .map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: "\n")
}

func weberInvalid(_ message: String) -> PortfolioIOError {
    .invalid("Weberbank: " + message)
}

func weberMatches(_ text: String, _ pattern: String) -> [[String]] {
    regexMatches(text, pattern, options: .anchorsMatchLines)
}

func weberOptional(_ text: String, _ pattern: String, _ field: String) throws -> [String]? {
    let rows = weberMatches(text, pattern)
    guard rows.count <= 1 else { throw weberInvalid("\(field) ist mehrdeutig.") }
    return rows.first
}

func weberOne(_ text: String, _ pattern: String, _ field: String) throws -> [String] {
    guard let row = try weberOptional(text, pattern, field) else {
        throw weberInvalid("\(field) fehlt.")
    }
    return row
}

func weberDecimal(_ value: String, precision: Int = 2) throws -> Decimal {
    decimalValue(try importNumber(value, locale: "de", precision: precision))
}

func weberRepeatedReference(_ text: String, _ pattern: String, _ field: String) throws -> String? {
    let values = Set(weberMatches(text, pattern).map { $0[1] })
    guard values.count <= 1 else { throw weberInvalid("\(field) ist mehrdeutig.") }
    return values.first
}

struct WeberPosition {
    let name: String
    let isin: String
    let wkn: String
    let nominalCurrency: String?
    let quantity: Decimal

    var shares: String { decimalString(nominalCurrency == nil ? quantity : rounded(quantity / 100, scale: 8)) }

    init(_ text: String) throws {
        let row = try weberOne(
            text, "^Nominale Wertpapierbezeichnung ISIN \\(WKN\\)\\n(Stück|[A-Z]{3}) (\(weberNumber)) (.+) (\(weberISIN)) \\(([A-Z0-9]{6})\\)\\n([^\\n]+)$",
            "Wertpapierposition")
        let suffix = row[6]
        name = suffix.hasPrefix("Handels-/Ausführungsplatz") || suffix.hasPrefix("Zahlbarkeitstag")
            ? row[3] : row[3] + " " + suffix
        isin = row[4]
        wkn = row[5]
        nominalCurrency = row[1] == "Stück" ? nil : row[1]
        quantity = try weberDecimal(row[2], precision: 8)
        guard quantity > 0 else { throw weberInvalid("Stückzahl oder Nominalbetrag muss positiv sein.") }
    }

    func security(
        _ result: inout ImportPreview, context: ImportContext, currency: String, accountCurrency: String
    ) throws -> Security {
        let security = try importSecurity(&result, context, name: name, isin: isin, wkn: wkn, currency: currency)
        guard security.isin == nil || security.isin == isin,
              security.currency == currency || security.currency == accountCurrency else {
            throw weberInvalid("ISIN oder Wertpapierwährung widerspricht dem Bestand.")
        }
        return security
    }
}

struct WeberExchange {
    let currency: String
    let foreign: String
    let rate: Decimal

    init(_ row: [String], currency: String, foreign: String) throws {
        self.currency = currency
        self.foreign = foreign
        rate = try weberDecimal(row[3], precision: 10)
        guard rate > 0, row[1] == currency, row[2] == foreign, currency != foreign else {
            throw weberInvalid("Devisenpaar oder Wechselkurs widerspricht der Abrechnung.")
        }
    }

    func unit(type: String, amount: Decimal, foreignAmount: Decimal) -> TransactionUnit {
        TransactionUnit(
            type: type, amount: decimalString(amount), currency: currency,
            forexAmount: decimalString(foreignAmount), forexCurrency: foreign,
            exchangeRate: decimalString(rounded(1 / rate, scale: 10)))
    }
}

func weberAmount(_ text: String) throws -> (amount: Decimal, sign: String, currency: String) {
    let row = try weberOne(text, "^Ausmachender Betrag (\(weberNumber))([+-]?) ([A-Z]{3})$", "Ausmachender Betrag")
    let amount = try weberDecimal(row[1])
    guard amount > 0 else { throw weberInvalid("Ausmachender Betrag muss positiv sein.") }
    return (amount, row[2], row[3])
}

private func parseWeberIncome(
    _ text: String, coupon: Bool, context: ImportContext, result: inout ImportPreview
) throws {
    let position = try WeberPosition(text)
    let payment = try weberOne(text, "^Zahlbarkeitstag (\(weberDay))(?: .*)?$", "Zahlbarkeitstag")[1]
    let date = try importDate(payment)
    let net = try weberAmount(text)
    guard net.sign == "+" else { throw weberInvalid("Ertragsbeleg enthält keine Gutschrift.") }
    let label = coupon ? "Zinsertrag" : "Dividendengutschrift"
    let fx = try weberOptional(
        text, "^Devisenkurs ([A-Z]{3}) / ([A-Z]{3}) (\(weberNumber))$", "Devisenkurs")
    let gross: Decimal
    let foreignGross: Decimal
    let currency: String
    let exchange: WeberExchange?
    if let fx {
        let values = try weberOne(
            text, "^\(label) (\(weberNumber)) ([A-Z]{3}) (\(weberNumber))\\+ ([A-Z]{3})$", "Brutto in beiden Währungen")
        currency = values[2]
        foreignGross = try weberDecimal(values[1])
        gross = try weberDecimal(values[3])
        let rate = try WeberExchange(fx, currency: net.currency, foreign: currency)
        guard values[4] == net.currency, abs(rounded(foreignGross / rate.rate) - gross) <= weberCent else {
            throw weberInvalid("Gedruckte Bruttoausschüttung und Devisenkurs stimmen nicht überein.")
        }
        if let copy = try weberOptional(text, "^Umrechnung in \(net.currency) (\(weberNumber)) \(net.currency)$", "Umrechnungsbetrag"),
           try weberDecimal(copy[1]) != gross {
            throw weberInvalid("Die ausgewiesenen Umrechnungsbeträge widersprechen einander.")
        }
        exchange = rate
    } else {
        let values = try weberOne(text, "^\(label) (\(weberNumber))\\+ ([A-Z]{3})$", "Bruttoertrag")
        currency = values[2]
        guard currency == net.currency else { throw weberInvalid("Fremdwährungsertrag ohne Wechselkurs.") }
        gross = try weberDecimal(values[1])
        foreignGross = gross
        exchange = nil
    }
    if coupon {
        guard position.nominalCurrency == currency else { throw weberInvalid("Nominalwährung widerspricht der Zinsgutschrift.") }
        if !weberMatches(text, #"Laufzeit Zinsschein 360 Tag\(e\)"#).isEmpty {
            let rate = try weberOne(
                text, "^Zahlbarkeitstag \(weberDay) Zinssatz p\\. a\\. (\(weberNumber)) %$", "Kuponzinssatz")[1]
            let annual = try weberDecimal(rate, precision: 8)
            guard rounded(position.quantity * annual / 100) == foreignGross else {
                throw weberInvalid("Nominalbetrag, Kuponzinssatz und Zinsertrag widersprechen einander.")
            }
        }
    } else {
        let quote = try weberOne(
            text, "^Zahlbarkeitstag \(weberDay) Dividende pro Stück (\(weberNumber)) ([A-Z]{3})$",
            "Dividende je Stück")
        let price = try weberDecimal(quote[1], precision: 8)
        guard position.nominalCurrency == nil, quote[2] == currency, rounded(position.quantity * price) == foreignGross else {
            throw weberInvalid("Stückzahl, Stückdividende und Bruttoausschüttung widersprechen einander.")
        }
    }
    let security = try position.security(&result, context: context, currency: currency, accountCurrency: net.currency)
    var units = try weberTaxes(text, currency: net.currency, exchange: exchange, securityCurrency: security.currency)
    let expenses = units.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
    guard gross - expenses == net.amount else {
        throw weberInvalid("Bruttoertrag und Steuern widersprechen dem Auszahlungsbetrag.")
    }
    if let exchange, security.currency != net.currency {
        units.insert(exchange.unit(type: "GROSS_VALUE", amount: gross, foreignAmount: foreignGross), at: 0)
    }
    let ex = try weberOptional(text, "^Ex-Tag (\(weberDay))(?: .*)?$", "Ex-Tag")?[1]
    let exDate = try ex.map { try importDate($0) }
    guard (exDate ?? date) <= date else { throw weberInvalid("Ex-Tag liegt nach der Auszahlung.") }
    let reference = try weberRepeatedReference(text, #"^(Abrechnungsnr\. [0-9]+)(?: |$)"#, "Abrechnungsnummer")
    let kind = try weberOptional(text, #"^.* Art der Dividende (.+)$"#, "Dividendenart")?[1]
    let notes = [reference, kind].compactMap { $0 }
    try appendImportTransaction(
        &result, context, type: "DIVIDENDS", date: date, amount: decimalString(net.amount),
        currency: net.currency, shares: position.shares, securityID: security.id, units: units,
        note: notes.isEmpty ? nil : notes.joined(separator: " | "))
    result.transactions[result.transactions.count - 1].exDate = exDate
}
