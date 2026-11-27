
import Foundation

public struct RealEstateCapitalPoint: Identifiable, Sendable {
  public let id: String
  public let contributed: Decimal?
  public let available: Decimal?
  public let topUp: Decimal?
}

public struct RealEstateScenarioEstimate: Sendable {
  public let saleMonth: String
  public let value: Decimal?
  public let debt: Decimal?
  public let fees: Decimal?
  public let proceeds: Decimal?
  public let contribution: Decimal?
  public let remainingCash: Decimal?
  public let gain: Decimal?
  /// Annualized internal rates in percentage points.
  public let irr: Double?
  public let mirr: Double?
}

public extension RealEstateProjection {
  var capitalHistory: [RealEstateCapitalPoint] { capitalHistory(afterTax: false) }

  func capitalHistory(afterTax: Bool) -> [RealEstateCapitalPoint] {
    capitalTimeline(months: months, afterTax: afterTax).points
  }

  func estimateSale(_ scenario: RealEstateEntry, afterTax: Bool = false) -> RealEstateScenarioEstimate {
    let target = String(scenario.day.prefix(7))
    // Sale settles at its modeled month end, after the month's obligations.
    let selected = months.filter { String($0.end.prefix(7)) <= target }
    let last = selected.last
    let exact = last.map { $0.end.hasPrefix(target) } ?? false
    let saleMonth = exact ? last?.end ?? scenario.day : scenario.day
    let value = exact ? last?.value : nil
    let debt = exact ? last?.debt : nil
    let fees = scenario.number("saleCostRate").flatMap { rate in
      value.map { price in
        var raw = price * rate / 100
        var rounded = Decimal.zero
        NSDecimalRound(&rounded, &raw, 2, .plain)
        return rounded
      }
    } ?? scenario.number("fees")
    let proceeds: Decimal?
    if let value, let debt, let fees { proceeds = value - debt - fees }
    else { proceeds = nil }
    let timeline = capitalTimeline(months: selected, afterTax: afterTax)
    let lastPoint = timeline.points.last
    let contribution = lastPoint?.contributed
    let remaining = lastPoint?.available
    if let proceeds, let contribution, let remaining {
      let totalExit = proceeds + remaining
      let flows = timeline.flows + [IRRCashFlow(date: saleMonth, amount: NSDecimalNumber(decimal: totalExit).stringValue)]
      return RealEstateScenarioEstimate(saleMonth: saleMonth,
        value: value, debt: debt, fees: fees, proceeds: proceeds, contribution: contribution, remainingCash: remaining,
        gain: totalExit - contribution, irr: try? calculateIRR(flows),
        mirr: modifiedReturn(flows, to: saleMonth,
          finance: scenario.number("financeRate"), reinvest: scenario.number("reinvestRate")))
    }
    return RealEstateScenarioEstimate(saleMonth: saleMonth, value: value, debt: debt, fees: fees, proceeds: proceeds,
      contribution: contribution, remainingCash: remaining, gain: nil, irr: nil, mirr: nil)
  }

  private func capitalTimeline(months: [RealEstatePlanMonth], afterTax: Bool)
    -> (points: [RealEstateCapitalPoint], flows: [IRRCashFlow])
  {
    var contributed = initialCapital.map { _ in Decimal.zero }
    var available = contributed
    var flows: [IRRCashFlow] = []
    let points = months.map { month in
      var topUp: Decimal?
      if let cash = available, let liquidity = month.liquidity, let tax = afterTax ? month.taxPayment : 0 {
        for (day, amount) in month.capitalByDay.sorted(by: { $0.key < $1.key }) where amount != 0 {
          contributed? += amount
          flows.append(IRRCashFlow(date: day, amount: NSDecimalNumber(decimal: -amount).stringValue))
        }
        let next = cash + month.scheduledCapital + liquidity + tax
        let funding = max(0, cashBuffer - next)
        topUp = funding
        if funding > 0 {
          contributed? += funding
          flows.append(IRRCashFlow(date: month.end, amount: NSDecimalNumber(decimal: -funding).stringValue))
        }
        available = next + funding
      } else {
        contributed = nil
        available = nil
      }
      return RealEstateCapitalPoint(id: month.end, contributed: contributed, available: available, topUp: topUp)
    }
    return (points, flows)
  }
}

private func modifiedReturn(_ flows: [IRRCashFlow], to end: String,
  finance: Decimal?, reinvest: Decimal?
) -> Double? {
  guard let start = flows.map(\.date).min(), let finance, let reinvest,
    let first = parseScenarioDate(start), let last = parseScenarioDate(end), last > first else { return nil }
  let years = last.timeIntervalSince(first) / (365 * 86400)
  var invested: Double = 0
  var returned: Double = 0
  for flow in flows {
    guard let date = parseScenarioDate(flow.date), let amount = Double(flow.amount) else { return nil }
    let offset = max(0,date.timeIntervalSince(first) / (365 * 86400))
    if amount < 0 { invested -= amount / pow(1 + NSDecimalNumber(decimal: finance).doubleValue/100, offset) }
    else { returned += amount * pow(1 + NSDecimalNumber(decimal: reinvest).doubleValue/100, years-offset) }
  }
  guard invested > 0, returned > 0 else { return nil }
  let rate = (pow(returned / invested, 1 / years) - 1) * 100
  return rate.isFinite ? rate : nil
}

private func parseScenarioDate(_ text: String) -> Date? {
  let parts = text.split(separator: "-").compactMap { Int($0) }
  guard parts.count == 3 else { return nil }
  var calendar = Calendar(identifier: .gregorian)
  calendar.timeZone = TimeZone(secondsFromGMT: 0)!
  return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
}
