// SPDX-License-Identifier: EPL-1.0
// Bounded PP0.90.0 CSVPortfolioTransactionExtractor / BaseCSVExtractor explicit-gross mode.
import Foundation
import PortfolioCore

func csvExplicitFXUnit(type: String, currency: String, amount: String, units: [TransactionUnit],
                       gross: String, grossCurrency: String, exchangeRate: String, locale: String) throws -> TransactionUnit? {
    let fields = [gross, grossCurrency, exchangeRate].map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
    guard fields.contains(where: { !$0.isEmpty }) else { return nil }
    guard fields.allSatisfy({ !$0.isEmpty }) else { throw PortfolioIOError.invalid("CSV-FX benötigt Bruttobetrag, Bruttowährung und Wechselkurs gemeinsam") }
    guard type == "BUY", currency == "EUR", try importCurrency(fields[1]) == "USD" else {
        throw PortfolioIOError.invalid("CSV-FX unterstützt derzeit nur explizite USD-Käufe mit EUR-Belastung")
    }
    let foreign = try importNumber(fields[0], locale: locale, precision: 2)
    let rate = try importNumber(fields[2], locale: locale, precision: 12)
    let foreignValue = decimalValue(foreign), rateValue = decimalValue(rate), net = decimalValue(amount)
    guard foreignValue > 0, foreignValue <= 10_000_000_000, net > 0, net <= 10_000_000_000,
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
    guard converted > 0, converted + charges == net else {
        throw PortfolioIOError.invalid("CSV-FX: Fremdwährungsbrutto × Kurs plus Gebühren/Steuern entspricht nicht der EUR-Belastung")
    }
    // Deliberately reject PP's implicit-rate and fixGrossValue rewrites of user-supplied gross values.
    return TransactionUnit(type: "GROSS_VALUE", amount: decimalString(converted), currency: "EUR",
                           forexAmount: foreign, forexCurrency: "USD", exchangeRate: rate)
}
