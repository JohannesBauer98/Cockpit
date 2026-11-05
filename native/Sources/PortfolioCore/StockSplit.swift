import Foundation

public struct StockSplitPreview: Sendable, Equatable {
  public var document: PortfolioDocument
  public var changedTransactions: Int
  public var changedPrices: Int
}
/// Mirrors PP's split wizard. It returns a reviewable copy and never mutates the input.
public func previewStockSplit(
  _ input: PortfolioDocument, securityId: String, exDate: String, newShares: String,
  oldShares: String, changeTransactions: Bool = true, changeHistoricalQuotes: Bool = true
) throws -> StockSplitPreview {
  guard validDay(exDate) else { throw PortfolioCalculationError.invalidDate(exDate) }
  let n = try decimal(newShares)
  let o = try decimal(oldShares)
  guard n > 0 && o > 0 else {
    throw PortfolioCalculationError.unsupported("Aktiensplit: Verhältnis muss positiv sein.")
  }
  guard let index = input.securities.firstIndex(where: { $0.id == securityId }) else {
    throw PortfolioCalculationError.unsupported("Wertpapier nicht gefunden.")
  }
  var doc = input
  var security = doc.securities[index]
  if security.events?.contains(where: { $0.type == "STOCK_SPLIT" && $0.date == exDate }) == true {
    throw PortfolioCalculationError.unsupported(
      "Für dieses Datum ist bereits ein Aktiensplit erfasst.")
  }
  // PP applies its 10-significant-digit HALF_UP MathContext to the
  // scaled-integer division, then rounds that integer HALF_EVEN.
  func splitValue(_ value: Decimal, multiplier: Decimal, divisor: Decimal) throws -> Decimal {
    let scaled = value * 100_000_000
    let result = rounded(ppPrecision10(scaled * multiplier / divisor), scale: 0, mode: .bankers)
    let limit = Decimal(string: "9223372036854775807")!
    guard result <= limit, result >= -limit - 1 else {
      throw PortfolioCalculationError.unsupported(
        "Aktiensplit überschreitet den unterstützten Wertebereich.")
    }
    return result / 100_000_000
  }
  var changedTransactions = 0
  var changedPrices = 0
  if changeTransactions {
    for i in doc.transactions.indices
    where doc.transactions[i].securityId == securityId
      && localDay(doc.transactions[i].date) < exDate
    {
      let old = try decimal(doc.transactions[i].shares)
      let new = try splitValue(old, multiplier: n, divisor: o)
      if new != old {
        doc.transactions[i].shares = decimalString(new)
        changedTransactions += 1
      }
    }
  }
  if changeHistoricalQuotes {
    for i in security.prices.indices where security.prices[i].date < exDate {
      let old = try decimal(security.prices[i].value)
      let new = try splitValue(old, multiplier: o, divisor: n)
      if old != new {
        security.prices[i].value = decimalString(new)
        changedPrices += 1
      }
    }
  }
  var events = security.events ?? []
  events.append(
    SecurityEvent(
      date: exDate, type: "STOCK_SPLIT", details: decimalString(n) + ":" + decimalString(o)))
  security.events = events
  doc.securities[index] = security
  return StockSplitPreview(
    document: doc, changedTransactions: changedTransactions, changedPrices: changedPrices)
}
