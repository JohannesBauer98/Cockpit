import Foundation

/// Add the inclusive opening day's payment details for dashboard charts.
/// Performance anchors and later points remain untouched: PP's return interval
/// still treats the opening valuation as the starting capital, not a new flow.
public func dashboardTimelineWithOpeningDay(
  _ document: PortfolioDocument, options: OverviewOptions, timeline: [TimelinePoint]
) throws -> [TimelinePoint] {
  try Task.checkCancellation()
  guard var first = timeline.first else { return timeline }
  guard validDay(first.date) else { throw PortfolioCalculationError.invalidDate(first.date) }
  let rates = try RateBook(document.exchangeRates ?? [])
  let currency = options.currency ?? document.baseCurrency
  let (transactions, _, _) = scopedTransactions(document, options)
  var inbound: Decimal = 0
  var outbound: Decimal = 0
  var gross: Decimal = 0
  var net: Decimal = 0
  var divGross: Decimal = 0
  var divNet: Decimal = 0
  var intGross: Decimal = 0
  var intNet: Decimal = 0
  var creditGross: Decimal = 0
  var creditNet: Decimal = 0
  var charges: Decimal = 0
  var fees: Decimal = 0
  var taxes: Decimal = 0
  var buys: Decimal = 0
  var sells: Decimal = 0
  var known = true
  for (index, t) in transactions.enumerated() {
    if index % 1024 == 0 { try Task.checkCancellation() }
    guard localDay(t.date) == first.date else { continue }
    let amount = try decimal(t.amount)
    func converted(_ amount: Decimal) -> Decimal {
      if amount == 0 { return 0 }
      guard let rate = rates.rate(t.currency, currency, first.date) else {
        known = false
        return 0
      }
      return halfDown(amount * rate, scale: 2)
    }
    func units(_ type: String) throws -> Decimal {
      try t.units.filter { $0.type == type }.reduce(Decimal(0)) { sum, unit in
        guard unit.currency == t.currency else {
          known = false
          return sum
        }
        return sum + (try decimal(unit.amount))
      }
    }
    let unitFee = try units("FEE")
    let unitTax = try units("TAX")
    if t.ownerType == "portfolio" {
      fees += converted(unitFee)
      taxes += converted(unitTax)
      if t.type == "BUY" { buys += converted(amount) }
      if t.type == "SELL" { sells += converted(amount) }
    } else if ["DIVIDENDS", "INTEREST"].contains(t.type) {
      let g = converted(amount + unitFee + unitTax)
      let n = converted(amount)
      gross += g
      net += n
      if t.type == "DIVIDENDS" {
        divGross += g
        divNet += n
      } else {
        intGross += g
        intNet += n
        creditGross += g
        creditNet += n
      }
      if t.type == "DIVIDENDS" { fees += converted(unitFee) }
      taxes += converted(unitTax)
    } else if t.type == "INTEREST_CHARGE" {
      let value = converted(amount)
      gross -= value
      net -= value
      intGross -= value
      intNet -= value
      charges += value
    } else if ["FEES", "FEES_REFUND"].contains(t.type) {
      fees += converted(amount) * (t.type == "FEES" ? 1 : -1)
    } else if ["TAXES", "TAX_REFUND"].contains(t.type) {
      taxes += converted(amount) * (t.type == "TAXES" ? 1 : -1)
    }
    let isIn = t.ownerType == "account" ? t.type == "DEPOSIT" : t.type == "DELIVERY_INBOUND"
    let isOut = t.ownerType == "account" ? t.type == "REMOVAL" : t.type == "DELIVERY_OUTBOUND"
    if isIn { inbound += converted(amount) }
    if isOut { outbound += converted(amount) }
  }
  first.inbound = known ? asDouble(inbound) : nil
  first.outbound = known ? asDouble(outbound) : nil
  first.earningsGross = known ? asDouble(gross) : nil
  first.earningsNet = known ? asDouble(net) : nil
  first.dividendsGross = known ? asDouble(divGross) : nil
  first.dividendsNet = known ? asDouble(divNet) : nil
  first.interestGross = known ? asDouble(intGross) : nil
  first.interestNet = known ? asDouble(intNet) : nil
  first.interestCreditsGross = known ? asDouble(creditGross) : nil
  first.interestCreditsNet = known ? asDouble(creditNet) : nil
  first.interestCharges = known ? asDouble(charges) : nil
  first.fees = known ? asDouble(fees) : nil
  first.taxes = known ? asDouble(taxes) : nil
  first.buys = known ? asDouble(buys) : nil
  first.sells = known ? asDouble(sells) : nil
  try Task.checkCancellation()
  var output = timeline
  output[0] = first
  return output
}
