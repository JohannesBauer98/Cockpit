// SPDX-License-Identifier: EPL-1.0
import Foundation
import PortfolioCore

struct TradegateTax {
    let amount: Decimal
    let currency: String

    var nativeUnit: TransactionUnit {
        TransactionUnit(type: "TAX", amount: decimalString(amount), currency: currency)
    }
}

func tradegateTaxes(_ text: String) throws -> [TradegateTax] {
    let patterns = [
        #"Abgeführte .*Quellensteuer.*"#,
        #"Abgeführte Kapitalertrags?steuer"#,
        #"Abgeführter Solidaritätszuschlag"#,
        #"Abgeführte Kirchensteuer"#,
    ]
    var taxes: [TradegateTax] = []
    for name in patterns {
        let prefix = "^\(name) "
        let declared = tradegateMatches(text, prefix)
        guard declared.count <= 1 else { throw tradegateInvalid("Mehrfach vorhandene Steuerzeile.") }
        if declared.isEmpty { continue }
        let row = try tradegateOne(
            text, prefix + "(-?)(\(tradegateNumber)) ([A-Z]{3})$", "Steuerbetrag")
        let value = try tradegateDecimal(row[2])
        guard value == 0 || row[1] == "-" else {
            throw tradegateInvalid("Steuervorzeichen entspricht keinem Abzug.")
        }
        taxes.append(TradegateTax(amount: value, currency: row[3]))
    }
    guard taxes.count == tradegateMatches(text, #"^Abgeführte[rn]? "#).count else {
        throw tradegateInvalid("Unbekannte Steuerzeile.")
    }
    return taxes
}

private struct TradegateFX {
    let quote: Decimal
    let foreign: String

    var storedRate: String {
        let inverse = 1 / quote
        let lower = rounded(inverse, scale: 10, mode: .down)
        let half = Decimal(string: "0.00000000005")!
        return decimalString(inverse - lower == half ? lower : rounded(inverse, scale: 10))
    }

    func convert(_ value: Decimal) -> Decimal {
        // PP dividiert den Centbetrag mit zehn signifikanten Stellen und rundet dann auf Cent.
        let cents = value * 100 / quote
        let parts = decimalString(cents).split(separator: ".", omittingEmptySubsequences: false)
        let significant: Decimal
        if cents == 0 {
            significant = 0
        } else if let integer = parts.first, integer != "0" {
            significant = rounded(cents, scale: 10 - integer.count)
        } else {
            let zeros = (parts.dropFirst().first ?? "").prefix(while: { $0 == "0" }).count
            significant = rounded(cents, scale: 10 + zeros)
        }
        return rounded(significant, scale: 0) / 100
    }

    func unit(_ type: String, converted: Decimal, original: Decimal) -> TransactionUnit {
        TransactionUnit(
            type: type, amount: decimalString(converted), currency: "EUR",
            forexAmount: decimalString(original), forexCurrency: foreign, exchangeRate: storedRate)
    }
}

func appendTradegateDividend(
    _ text: String, context: ImportContext, result: inout ImportPreview
) throws {
    let unit = try tradegateOne(
        text, "^(?:Ausschüttung|Dividende) (\(tradegateNumber)) ([A-Z]{3}) pro Stück$", "Ausschüttungswährung")
    let currency = unit[2]
    guard ["EUR", "USD"].contains(currency) else {
        throw tradegateInvalid("Nicht belegte Ausschüttungswährung.")
    }
    let shares = try tradegateShares(text)
    let settlement = try tradegateOne(
        text, "^.* Verrechnungskonto mit Valuta (\(tradegateDay)) gutgeschrieben\\.$", "Valuta")
    let date = try importDate(settlement[1])
    let net = try tradegateNet(text)
    let grossRow = try tradegateOne(text, "^Bruttobetrag (\(tradegateNumber)) \(currency)$", "Bruttobetrag")
    let foreignNet = try tradegateOne(text, "^Nettobetrag (\(tradegateNumber)) \(currency)$", "Netto in Ausschüttungswährung")
    let gross = try tradegateDecimal(grossRow[1])
    let printedForeignNet = try tradegateDecimal(foreignNet[1])
    let taxes = try tradegateTaxes(text)
    let taxSum = taxes.reduce(Decimal.zero) { $0 + $1.amount }
    guard taxes.allSatisfy({ $0.currency == currency }), gross > 0, net.amount > 0, net.currency == "EUR",
        gross - taxSum == printedForeignNet
    else { throw tradegateInvalid("Brutto, Steuern und Netto sind widersprüchlich.") }
    var units: [TransactionUnit]
    if currency == "EUR" {
        guard tradegateMatches(text, #"^Devisenkurs "#).isEmpty, net.amount == printedForeignNet else {
            throw tradegateInvalid("Unklare Währungsumrechnung.")
        }
        units = taxes.filter { $0.amount > 0 }.map(\.nativeUnit)
    } else {
        let rateRow = try tradegateOne(text, "^Devisenkurs (\(tradegateNumber)) EUR/\(currency)$", "Devisenkurs")
        let quote = try tradegateDecimal(rateRow[1], precision: 12)
        guard quote >= Decimal(string: "0.000001")!, quote <= 1_000_000 else {
            throw tradegateInvalid("Devisenkurs außerhalb der belegten Eingabegrenzen.")
        }
        let fx = TradegateFX(quote: quote, foreign: currency)
        guard fx.convert(printedForeignNet) == net.amount else {
            throw tradegateInvalid("Devisenkurs widerspricht dem gedruckten Nettobetrag.")
        }
        let taxUnits = taxes.filter { $0.amount > 0 }.map {
            fx.unit("TAX", converted: fx.convert($0.amount), original: $0.amount)
        }
        let expectedGross = net.amount + taxUnits.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
        let convertedGross = fx.convert(gross)
        guard abs(convertedGross - expectedGross) <= Decimal(string: "0.01")! else {
            throw tradegateInvalid("Fremdwährungsbrutto stimmt nicht mit der Abrechnung überein.")
        }
        let grossUnit = fx.unit("GROSS_VALUE", converted: expectedGross, original: gross)
        // PP hängt eine korrigierte Bruttoeinheit nach den Steuerkomponenten wieder an.
        units = convertedGross == expectedGross ? [grossUnit] + taxUnits : taxUnits + [grossUnit]
    }
    let security = try tradegateSecurity(text, currency: currency, context: context, result: &result)
    try appendImportTransaction(
        &result, context, type: "DIVIDENDS", date: date, amount: decimalString(net.amount),
        currency: "EUR", shares: shares, securityID: security.id, units: units, note: tradegateNote(text))
}
