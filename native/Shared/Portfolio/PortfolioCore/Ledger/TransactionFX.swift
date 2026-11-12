import Foundation

/// Build a PP gross-value unit from explicitly supplied foreign gross and bank rate.
/// The rate converts one unit of foreign currency into transaction currency.
public func buildGrossValueUnit(
  transaction: Transaction, forexAmount: String, forexCurrency: String, exchangeRate: String
) throws -> TransactionUnit {
  guard ["BUY", "SELL", "DIVIDENDS"].contains(transaction.type) else {
    throw PortfolioCalculationError.unsupported(
      "Fremdwährungs-Brutto ist für diese Buchungsart nicht unterstützt.")
  }
  guard forexCurrency != transaction.currency,
    forexCurrency.range(of: "^[A-Z]{3}$", options: .regularExpression) != nil,
    transaction.currency.range(of: "^[A-Z]{3}$", options: .regularExpression) != nil
  else { throw PortfolioCalculationError.unsupported("Ungültige oder gleiche Währungen.") }
  let net = try decimal(transaction.amount)
  let foreign = try decimal(forexAmount)
  let rate = try decimal(exchangeRate)
  guard net >= 0, foreign > 0, rate > 0, rounded(net) == net, rounded(foreign) == foreign else {
    throw PortfolioCalculationError.unsupported(
      "Beträge benötigen Centgenauigkeit und einen positiven Wechselkurs.")
  }
  var charges: Decimal = 0
  for unit in transaction.units where unit.type == "FEE" || unit.type == "TAX" {
    guard unit.currency == transaction.currency else {
      throw PortfolioCalculationError.unsupported(
        "Gebühren und Steuern müssen in Buchungswährung vorliegen.")
    }
    let value = try decimal(unit.amount)
    guard value >= 0, rounded(value) == value else {
      throw PortfolioCalculationError.unsupported("Gebühren und Steuern benötigen Centgenauigkeit.")
    }
    charges += value
  }
  let gross = transaction.type == "BUY" ? net - charges : net + charges
  guard gross >= 0 else {
    throw PortfolioCalculationError.unsupported(
      "Gebühren und Steuern überschreiten den Kaufbetrag.")
  }
  let amountCents = gross * 100
  let forexCents = foreign * 100
  let tolerance = Decimal(string: "0.003")!
  func javaRound(_ value: Decimal) -> Decimal {
    rounded(value + Decimal(string: "0.5")!, scale: 0, mode: .down)
  }
  let lower = javaRound((rate - tolerance) * forexCents)
  let upper = javaRound((rate + tolerance) * forexCents)
  if amountCents < min(lower, upper) || amountCents > max(lower, upper) {
    let reverseLow = rounded((amountCents - 1) / rate, scale: 0, mode: .bankers)
    let reverseHigh = rounded((amountCents + 1) / rate, scale: 0, mode: .bankers)
    guard forexCents >= min(reverseLow, reverseHigh), forexCents <= max(reverseLow, reverseHigh)
    else {
      throw PortfolioCalculationError.unsupported(
        "Beträge und Wechselkurs liegen außerhalb der PP-Rundungstoleranz.")
    }
  }
  return TransactionUnit(
    type: "GROSS_VALUE", amount: decimalString(gross), currency: transaction.currency,
    forexAmount: decimalString(foreign), forexCurrency: forexCurrency,
    exchangeRate: decimalString(rate))
}
