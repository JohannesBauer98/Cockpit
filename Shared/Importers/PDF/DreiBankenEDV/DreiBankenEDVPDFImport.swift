import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Statement rules based on DreiBankenEDVPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

private let dreiDay = #"[0-9]{2}\.[0-9]{2}\.[0-9]{4}"#
private let dreiMoney = #"(?:[0-9]+|[0-9]{1,3}(?:\.[0-9]{3})+),[0-9]{2}"#
private let dreiNumber = #"(?:[0-9]+|[0-9]{1,3}(?:\.[0-9]{3})+)(?:,[0-9]+)?"#

func isDreiBankenEDVDocument(_ raw: String) -> Bool {
    let head = String(raw.prefix(8_192))
    return head.contains("Firmenbuch-Nr.: FN 91810s/Klagenfurt")
}

func parseDreiBankenEDVPDF(_ raw: String, context: ImportContext) -> ImportPreview {
    var result = ImportPreview(source: "Drei Banken EDV")
    do {
        let lines = raw.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\u{feff}", with: "")
            .replacingOccurrences(of: "\u{00a0}", with: " ")
            .replacingOccurrences(of: "−", with: "-")
            .precomposedStringWithCanonicalMapping.components(separatedBy: .newlines)
            .map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }.filter { !$0.isEmpty }
        guard lines.allSatisfy({ $0.utf8.count <= 4_096 }), context.accountCurrency == "EUR" else {
            throw dreiError("Ein ausgewähltes EUR-Konto und lesbare Belegzeilen werden benötigt.")
        }
        let title = try dreiField(lines, #"^Wertpapier-Abrechnu *n *g (Kauf|Verkauf|Dividende|Ausschüttung)$"#, "Belegart")
        let block = Array(lines.dropFirst(title.index).prefix { !$0.hasPrefix("Seite 1 von ") })
        try parseDreiBankenSecurity(block, kind: title.fields[1], context: context, result: &result)
    } catch {
        result.transactions.removeAll()
        result.securities.removeAll()
        result.errors.append(error.localizedDescription)
    }
    return result
}

private func parseDreiBankenSecurity(_ lines: [String], kind: String, context: ImportContext, result: inout ImportPreview) throws {
    let trade = kind == "Kauf" || kind == "Verkauf"
    let buy = kind == "Kauf"
    let position = try dreiField(lines,
        "^([A-Z]{2}[A-Z0-9]{9}[0-9]) (.+?)(?: (Zugang|Abgang))? Stk *\\. +(\(dreiNumber))$", "Wertpapier")
    let shares = try dreiDecimal(position.fields[4], precision: 8)
    let expectedMovement = trade ? (buy ? "Zugang" : "Abgang") : ""
    guard shares > 0, lines.indices.contains(position.index + 1), position.fields[3] == expectedMovement else {
        throw dreiError("Wertpapier, Stückzahl und Buchungsrichtung sind widersprüchlich.")
    }
    let name = position.fields[2] + " " + lines[position.index + 1]
    let priceLabel = trade ? "Kurs" : "Ertrag"
    let price = try dreiField(lines,
        "^\(priceLabel) (\(dreiNumber)) ([A-Z]{3}) Kurswert ([A-Z]{3}) (\(dreiMoney))(?: *(?:Quellensteuer|KESt-Neu) .+)?$",
        "Stückpreis und Kurswert").fields
    let currency = price[2]
    let quote = try dreiDecimal(price[1], precision: 8)
    let gross = try dreiDecimal(price[4])
    guard quote > 0, gross > 0, price[3] == currency, rounded(shares * quote) == gross else {
        throw dreiError("Stückpreis, Kurswert und Wertpapierwährung stimmen nicht überein.")
    }
    let cash = try dreiField(lines,
        "^Wertpapierrechnung Wert (\(dreiDay)) EUR (\(dreiMoney))$", "Verrechnung").fields
    let settlement = try importDate(cash[1])
    let amount = try dreiDecimal(cash[2])
    let direction = buy ? "Lasten" : "Gunsten"
    _ = try dreiField(lines, "^München zu \(direction) Konto [A-Za-z0-9 -]+$", "Kontorichtung")
    guard amount > 0 else { throw dreiError("Der Kontobetrag muss positiv sein.") }

    let labels = [
        ("Auslands-KESt", "TAX"), ("KESt-Neu", "TAX"), ("Quellensteuer", "TAX"),
        ("Kursgewinn-KESt", "TAX"), ("Dritt- und Börsengebühr", "FEE"),
    ]
    let costs: [TransactionUnit] = try labels.compactMap { label, type in
        let pattern = "(?:^|(?<=[0-9]) *)" + NSRegularExpression.escapedPattern(for: label)
            + " ([A-Z]{3}) (-?)(\(dreiMoney))$"
        guard let row = try dreiOptional(lines, pattern, label) else { return nil }
        guard row[1] == currency, row[2] == (buy && type == "FEE" ? "" : "-") else {
            throw dreiError("Gebühr oder Steuer sind in einer widersprüchlichen Währung oder Richtung ausgewiesen.")
        }
        return TransactionUnit(type: type, amount: decimalString(try dreiDecimal(row[3])), currency: currency)
    }
    guard try dreiOptional(lines, "^\(dreiNumber) EUR KESt$", "Separate KESt-Zeile") == nil else {
        throw dreiError("Eine separate EUR-KESt-Zeile ist bereits neben der abgestimmten Gutschrift ausgewiesen.")
    }
    let charges = costs.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
    var units = costs
    if currency == "EUR" {
        let sum = try dreiDecimal(dreiField(lines, "^Summe EUR (\(dreiMoney))$", "Abrechnungssumme").fields[1])
        guard sum == amount, gross + (buy ? charges : -charges) == amount else {
            throw dreiError("Kurswert, Steuern, Gebühren und Kontobetrag stimmen nicht überein.")
        }
    } else {
        let sum = try dreiField(lines, "^Zwischensumme ([A-Z]{3}) (\(dreiMoney))$", "Fremdwährungssumme").fields
        let forex = try dreiField(lines,
            "^(?:15 % QUSt )?a (\(dreiNumber)) v\\. (\(dreiDay)) EUR (\(dreiMoney))$", "Devisenkurs und EUR-Gutschrift").fields
        let rate = try dreiInverse(dreiDecimal(forex[1], precision: 10))
        let grossEUR = rounded(gross * rate)
        guard !trade, currency == sum[1], try dreiDecimal(sum[2]) == gross - charges,
            try dreiDecimal(forex[3]) == amount
        else { throw dreiError("Fremdwährungsbetrag und EUR-Gutschrift sind nicht abgestimmt.") }
        units = costs.map {
            TransactionUnit(type: $0.type, amount: decimalString(rounded(decimalValue($0.amount) * rate)), currency: "EUR",
                forexAmount: $0.amount, forexCurrency: currency, exchangeRate: decimalString(rate))
        }
        let settledCharges = units.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
        guard grossEUR - settledCharges == amount else {
            throw dreiError("Der EUR-Betrag stimmt nicht mit den einzeln gerundeten Abzügen überein.")
        }
        units.insert(TransactionUnit(type: "GROSS_VALUE", amount: decimalString(grossEUR), currency: "EUR",
            forexAmount: decimalString(gross), forexCurrency: currency, exchangeRate: decimalString(rate)), at: 0)
    }

    let date: String
    var exDate: String?
    if trade {
        let execution = try dreiField(lines,
            "^Handelszeitpunkt: (\(dreiDay)) ([0-9]{2}:[0-9]{2}:[0-9]{2})$", "Handelszeitpunkt").fields
        date = try importDate(execution[1] + " " + execution[2])
        let closing = try dreiField(lines, "^Schlusstag (\(dreiDay))$", "Schlusstag").fields[1]
        let value = try dreiField(lines, "^Kassatag (\(dreiDay))$", "Kassatag").fields[1]
        guard execution[1] == closing, value == cash[1] else { throw dreiError("Handels- und Wertstellungstag sind widersprüchlich.") }
    } else {
        date = settlement
        exDate = try dreiOptional(lines, "^Extag (\(dreiDay))$", "Ex-Tag").map { try importDate($0[1]) }
    }
    let security = try importSecurity(&result, context, name: name, isin: position.fields[1], currency: currency)
    guard security.currency == currency || security.currency == "EUR" else {
        throw dreiError("Die vorhandene Wertpapierwährung passt nicht zur Abrechnung.")
    }
    if security.currency != currency {
        units = units.filter { $0.type != "GROSS_VALUE" }.map {
            TransactionUnit(type: $0.type, amount: $0.amount, currency: "EUR")
        }
    }
    try appendImportTransaction(&result, context, type: trade ? (buy ? "BUY" : "SELL") : "DIVIDENDS",
        date: date, amount: decimalString(amount), currency: "EUR", shares: decimalString(shares),
        securityID: security.id, units: units)
    if let exDate { result.transactions[0].exDate = exDate }
}

private func dreiInverse(_ quote: Decimal) throws -> Decimal {
    guard quote >= Decimal(string: "0.000001")!, quote <= 1_000_000 else {
        throw dreiError("Der Devisenkurs liegt außerhalb des unterstützten Bereichs.")
    }
    let inverse = 1 / quote
    let truncated = rounded(inverse, scale: 10, mode: .down)
    let half = Decimal(string: "0.00000000005")!
    return inverse - truncated > half ? truncated + half * 2 : truncated
}

private func dreiDecimal(_ value: String, precision: Int = 2) throws -> Decimal {
    decimalValue(try importNumber(value, locale: "de", precision: precision))
}

private func dreiMatches(_ lines: [String], _ pattern: String) -> [(index: Int, fields: [String])] {
    lines.enumerated().compactMap { index, line in regexFirst(line, pattern).map { (index, $0) } }
}

private func dreiField(_ lines: [String], _ pattern: String, _ label: String) throws -> (index: Int, fields: [String]) {
    let matches = dreiMatches(lines, pattern)
    guard matches.count == 1 else { throw dreiError("\(label) fehlt oder ist mehrdeutig.") }
    return matches[0]
}

private func dreiOptional(_ lines: [String], _ pattern: String, _ label: String) throws -> [String]? {
    let matches = dreiMatches(lines, pattern)
    guard matches.count <= 1 else { throw dreiError("\(label) ist mehrdeutig.") }
    return matches.first?.fields
}

private func dreiError(_ reason: String) -> PortfolioIOError {
    .invalid("Drei Banken EDV: " + reason)
}
