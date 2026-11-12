// SPDX-License-Identifier: EPL-1.0
// Bounded port of PP 0.90.0 RevertDeliveryAction.
import Foundation

public struct DeliveryReversalPreview: Equatable, Sendable {
  public let before: Transaction
  public let after: Transaction
  public let grossAmount: String
}

public func previewDeliveryReversal(
  _ input: PortfolioDocument, transactionId: String
) throws -> DeliveryReversalPreview {
  let rows = input.transactions.filter { $0.id == transactionId }
  guard !transactionId.isEmpty, rows.count == 1, let before = rows.first,
    before.ownerType == "portfolio", before.crossEntryId == nil,
    before.type == "DELIVERY_INBOUND" || before.type == "DELIVERY_OUTBOUND",
    input.portfolios.filter({ $0.id == before.ownerId }).count == 1,
    let securityId = before.securityId
  else {
    throw PortfolioCalculationError.unsupported("Nur eine eindeutige Ein- oder Auslieferung ohne Gegenbuchung kann umgekehrt werden.")
  }
  let securities = input.securities.filter { $0.id == securityId }
  guard securities.count == 1, let security = securities.first,
    try decimal(before.shares) > 0, validDay(localDay(before.date))
  else { throw PortfolioCalculationError.unsupported("Datum, Stückzahl oder Wertpapier der Lieferung ist ungültig.") }

  func cents(_ amount: String) throws -> Decimal {
    let value = try decimal(amount)
    guard value >= 0, rounded(value) == value,
      value * 100 <= Decimal(Int64.max)
    else { throw PortfolioCalculationError.unsupported("Die Lieferung benötigt nichtnegative Beträge im PP-Centbereich.") }
    return value
  }

  let inbound = before.type == "DELIVERY_INBOUND"
  let net = try cents(before.amount)
  var costs: Decimal = 0
  for unit in before.units where unit.type == "FEE" || unit.type == "TAX" {
    guard unit.currency == before.currency else {
      throw PortfolioCalculationError.unsupported("Gebühren und Steuern müssen in Buchungswährung ausgewiesen sein.")
    }
    costs += try cents(unit.amount)
  }
  let gross = net + (inbound ? -costs : costs)
  let grossUnits = before.units.filter { $0.type == "GROSS_VALUE" }
  if let unit = grossUnits.first {
    guard grossUnits.count == 1, unit.currency == before.currency,
      unit.forexCurrency == security.currency, security.currency != before.currency,
      let foreign = unit.forexAmount, try cents(foreign) > 0,
      let rate = unit.exchangeRate, try decimal(rate) > 0, try cents(unit.amount) == gross
    else {
      throw PortfolioCalculationError.unsupported("Die Fremdwährungseinheit ist unvollständig oder widerspricht Betrag und Kosten.")
    }
  } else if security.currency != before.currency {
    throw PortfolioCalculationError.unsupported("Die Lieferung in Fremdwährung benötigt einen belegten Bruttobetrag.")
  }

  let revisedNet = gross + (inbound ? -costs : costs)
  let revisedAmount = try cents(decimalString(revisedNet))
  _ = try cents(decimalString(gross))
  var after = before
  after.type = inbound ? "DELIVERY_OUTBOUND" : "DELIVERY_INBOUND"
  after.amount = decimalString(revisedAmount)
  return DeliveryReversalPreview(before: before, after: after, grossAmount: decimalString(gross))
}
