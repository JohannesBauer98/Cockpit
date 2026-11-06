// SPDX-License-Identifier: EPL-1.0
// Bounded port of PP 0.90.0 InvestmentHeatmapWidget.
import Foundation

public struct InvestmentHeatmapYear: Sendable, Equatable {
  public let year: Int
  /// January through December. nil means the month lies outside the interval.
  public let months: [Int64?]
  public let total: Int64
  public let average: Int64?
}

public func calculateInvestmentHeatmap(
  _ document: PortfolioDocument, start: String, end: String,
  purchasesOnly: Bool, gross: Bool, average: Bool
) throws -> [InvestmentHeatmapYear] {
  let calendar = utcCalendar()
  guard start <= end, let from = parseDay(start), let through = parseDay(end),
    let startMonth = calendar.dateInterval(of: .month, for: from),
    let endMonth = calendar.dateInterval(of: .month, for: through),
    let firstAfterStart = calendar.date(byAdding: .day, value: 1, to: from),
    let lastDay = calendar.date(byAdding: .day, value: -1, to: endMonth.end)
  else { throw PortfolioCalculationError.unsupported("Der Zeitraum lässt sich nicht in Kalendermonate aufteilen.") }

  // PP uses (start,end]; a start on the last day of a month excludes that month.
  let firstDay = firstAfterStart == startMonth.end ? firstAfterStart : startMonth.start
  guard firstDay <= lastDay else { return [] }
  let firstYear = calendar.component(.year, from: firstDay)
  let lastYear = calendar.component(.year, from: lastDay)
  guard lastYear - firstYear <= 137 else {
    throw PortfolioCalculationError.unsupported("Der Zeitraum ist für die Investitionsübersicht zu lang.")
  }

  let interval = dayString(firstDay)...dayString(lastDay)
  let purchaseTypes: Set<String> = ["BUY", "DELIVERY_INBOUND"]
  let saleTypes: Set<String> = ["SELL", "DELIVERY_OUTBOUND"]
  let fx = try PortfolioFX(document)
  var monthly: [String: Decimal] = [:]
  for row in document.transactions where row.ownerType == "portfolio" {
    let day = localDay(row.date)
    let purchase = purchaseTypes.contains(row.type)
    guard interval.contains(day), purchase || (!purchasesOnly && saleTypes.contains(row.type)) else { continue }
    var amount = try decimal(row.amount)
    if gross {
      for unit in row.units where unit.type == "FEE" || unit.type == "TAX" {
        guard unit.currency == row.currency else {
          throw PortfolioCalculationError.unsupported("Gebühren oder Steuern am \(day) liegen nicht in Buchungswährung vor.")
        }
        let charge = try decimal(unit.amount)
        amount += purchase ? -charge : charge
      }
    }
    guard let converted = try fx.convert(
      decimalString(amount), from: row.currency, to: document.baseCurrency, date: day)
    else { throw PortfolioCalculationError.unsupported("Der Wechselkurs für \(row.currency) am \(day) fehlt.") }
    let cents = try decimal(converted) * 100
    monthly[String(day.prefix(7)), default: 0] += purchase ? cents : -cents
  }

  let firstMonth = String(interval.lowerBound.prefix(7))
  let lastMonth = String(interval.upperBound.prefix(7))
  func minorUnits(_ value: Decimal) throws -> Int64 {
    guard let amount = Int64(decimalString(value)) else {
      throw PortfolioCalculationError.unsupported("Die Investitionsübersicht überschreitet den gültigen Centbereich.")
    }
    return amount
  }
  return try (firstYear...lastYear).map { year in
    let months: [Int64?] = try (1...12).map { month in
      let key = String(format: "%04d-%02d", year, month)
      guard key >= firstMonth && key <= lastMonth else { return nil }
      return try minorUnits(monthly[key] ?? 0)
    }
    let values = months.compactMap { $0 }
    let sum = try minorUnits(values.reduce(Decimal.zero) { $0 + Decimal($1) })
    // The original Math.round ties toward positive infinity.
    let mean = average ? try minorUnits(rounded(Decimal(sum) / Decimal(values.count) + 0.5, scale: 0, mode: .down)) : nil
    return InvestmentHeatmapYear(year: year, months: months, total: sum, average: mean)
  }
}
