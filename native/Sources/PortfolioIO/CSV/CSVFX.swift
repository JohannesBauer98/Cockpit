// SPDX-License-Identifier: EPL-1.0
// Bounded PP0.90.0 CSVPortfolioTransactionExtractor / BaseCSVExtractor explicit-gross mode.
import Foundation
import PortfolioCore

func csvExplicitFXUnit(type: String, currency: String, amount: String, units: [TransactionUnit],
                       gross: String, grossCurrency: String, exchangeRate: String, locale: String) throws -> TransactionUnit? {
    let fields = [gross, grossCurrency, exchangeRate].map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
    guard fields.contains(where: { !$0.isEmpty }) else { return nil }
    guard fields.allSatisfy({ !$0.isEmpty }) else { throw PortfolioIOError.invalid("CSV-FX benötigt Bruttobetrag, Bruttowährung und Wechselkurs gemeinsam") }
    let portfolioTypes = ["BUY", "SELL", "DELIVERY_INBOUND", "DELIVERY_OUTBOUND"]
    guard portfolioTypes.contains(type) || ["DIVIDENDS", "TAXES", "TAX_REFUND", "FEES", "FEES_REFUND"].contains(type) else {
        throw PortfolioIOError.invalid("Explizite CSV-FX-Felder sind für diesen Buchungstyp nicht unterstützt")
    }
    guard csvFXCurrencies.contains(currency), csvFXCurrencies.contains(fields[1]) else {
        throw PortfolioIOError.invalid("CSV-FX benötigt gültige PP-Währungscodes in Großschreibung")
    }
    let foreign = try importNumber(fields[0], locale: locale, precision: 2)
    let rate = try importNumber(fields[2], locale: locale, precision: 12)
    let foreignValue = decimalValue(foreign), rateValue = decimalValue(rate), net = decimalValue(amount)
    guard foreignValue > 0, foreignValue <= 10_000_000_000, net >= 0, net <= 10_000_000_000,
          rateValue >= Decimal(string: "0.000001")!, rateValue <= 1_000_000 else {
        throw PortfolioIOError.invalid("CSV-FX: positiver Betrag oder Kurs außerhalb der geprüften Genauigkeitsgrenzen")
    }
    let product = foreignValue * 100 * rateValue
    guard product > 0, product <= 1_000_000_000_000,
          let originalDouble = Double(decimalString(product)), originalDouble.isFinite else {
        throw PortfolioIOError.invalid("CSV-FX: umgerechneter Bruttobetrag außerhalb der geprüften Genauigkeitsgrenzen")
    }
    // Original explicit mode: BigDecimal.multiply, then Math.round(doubleValue()) in minor units.
    let converted = Decimal(Int64(originalDouble.rounded(.toNearestOrAwayFromZero))) / 100
    let charges = units.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
    let expected: Decimal
    switch type {
    case "BUY", "DELIVERY_INBOUND": expected = converted + charges
    case "SELL", "DELIVERY_OUTBOUND", "DIVIDENDS": expected = converted - charges
    default: expected = converted
    }
    guard converted > 0, expected == net else {
        throw PortfolioIOError.invalid("CSV-FX: Bruttobetrag × Kurs und typabhängige Gebühren/Steuern stimmen nicht mit dem Buchungsbetrag überein")
    }
    if fields[1] == currency {
        guard rateValue == 1 else { throw PortfolioIOError.invalid("Identische Brutto-/Buchungswährung benötigt Kurs 1") }
        return nil
    }
    // Deliberately reject PP's implicit-rate and fixGrossValue rewrites of user-supplied gross values.
    return TransactionUnit(type: "GROSS_VALUE", amount: decimalString(converted), currency: currency,
                           forexAmount: foreign, forexCurrency: fields[1], exchangeRate: rate)
}

// When only an exchange rate is supplied, PP expects booking currency to security currency.
func csvAccountRateOnlyUnit(type: String, currency: String, amount: String, units: [TransactionUnit],
                            securityCurrency: String?, exchangeRate: String, locale: String) throws -> TransactionUnit? {
    guard ["DIVIDENDS", "TAXES", "TAX_REFUND", "FEES", "FEES_REFUND"].contains(type),
          let securityCurrency, csvFXCurrencies.contains(securityCurrency) else {
        throw PortfolioIOError.invalid("CSV: Ein einzelner Wechselkurs erfordert eine Dividende, Steuer- oder Gebührenbuchung mit bekannter Wertpapierwährung")
    }
    let rate = decimalValue(try importNumber(exchangeRate, locale: locale, precision: 12))
    guard rate >= Decimal(string: "0.000001")!, rate <= 1_000_000 else {
        throw PortfolioIOError.invalid("CSV-FX: Wechselkurs außerhalb des geprüften Zahlenbereichs")
    }
    if securityCurrency == currency {
        guard rate == 1 else {
            throw PortfolioIOError.invalid("CSV-FX: Ohne Fremdwährung muss der Wechselkurs 1 sein")
        }
        return nil
    }
    let gross = decimalValue(amount) + units.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
    let product = gross * 100 * rate
    guard gross > 0, gross <= 10_000_000_000, product <= 1_000_000_000_000,
          let originalDouble = Double(decimalString(product)), originalDouble.isFinite else {
        throw PortfolioIOError.invalid("CSV-FX: Umgerechneter Bruttobetrag außerhalb des geprüften Zahlenbereichs")
    }
    let foreign = Decimal(Int64(originalDouble.rounded(.toNearestOrAwayFromZero))) / 100
    guard foreign > 0 else {
        throw PortfolioIOError.invalid("CSV-FX: Umgerechneter Bruttobetrag unterschreitet einen Cent")
    }
    let inverse = 1 / rate
    let lower = rounded(inverse, scale: 10, mode: .down)
    let storedRate = inverse - lower <= Decimal(string: "0.00000000005")!
        ? lower : lower + Decimal(string: "0.0000000001")!
    return TransactionUnit(type: "GROSS_VALUE", amount: decimalString(gross), currency: currency,
                           forexAmount: decimalString(foreign), forexCurrency: securityCurrency,
                           exchangeRate: decimalString(storedRate))
}
