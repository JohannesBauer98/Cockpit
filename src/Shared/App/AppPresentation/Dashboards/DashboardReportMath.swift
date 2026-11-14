import AppContracts
import Foundation
import PortfolioCore

package enum DashboardBucket { case month, quarter, year }

package func annualized(_ value: Double?, from: String, to: String) -> Double? {
  guard let value, let first = WorkbenchFormat.day(from), let last = WorkbenchFormat.day(to),
    let days = WorkbenchFormat.calendar.dateComponents([.day], from: first, to: last).day, days > 0,
    value >= -100
  else { return nil }
  let result = (pow(1 + value / 100, 365 / Double(days)) - 1) * 100
  return result.isFinite ? result : nil
}

package func currentDrawdown(_ timeline: [TimelinePoint]) -> Double? {
  let returns = timeline.compactMap(\.returnPercent)
  guard let peak = returns.max(), let current = returns.last else { return nil }
  return peak > 0 ? (current - peak) / (1 + peak / 100) : 0
}

package func drawdownChart(_ timeline: [TimelinePoint]) -> DashboardChartOutput {
  var peak = -Double.infinity
  let points = timeline.compactMap { point -> DashboardChartOutput.Point? in
    guard let value = point.returnPercent, let date = WorkbenchFormat.day(point.date) else {
      return nil
    }
    peak = max(peak, value)
    let drawdown = peak > -100 ? (value - peak) / (1 + peak / 100) : 0
    return DashboardChartOutput.Point(id: point.date, date: date, value: drawdown)
  }
  return DashboardChartOutput(
    series: [
      DashboardChartOutput.Series(
        id: "drawdown", label: "Drawdown", points: points, color: 0xa4483e, width: 1.6,
        bar: false)
    ], warnings: [])
}

package func sumPeriods(
  _ points: [(String, Double)], period: DashboardBucket
)
  -> [DashboardPeriodPoint]
{
  var buckets: [String: (date: String, value: Double)] = [:]
  for (date, amount) in points {
    let year = String(date.prefix(4))
    let label =
      switch period {
      case .year: year
      case .month: String(date.prefix(7))
      case .quarter: year + " Q" + String(((Int(date.dropFirst(5).prefix(2)) ?? 1) - 1) / 3 + 1)
      }
    let anchor: String =
      switch period {
      case .month: label + "-01"
      case .year: year + "-01-01"
      case .quarter: date
      }
    buckets[label] = (date: anchor, value: (buckets[label]?.value ?? 0) + amount)
  }
  return buckets.keys.sorted().compactMap { key in
    buckets[key].map { DashboardPeriodPoint(label: key, date: $0.date, value: $0.value) }
  }
}

package func periodChart(_ periods: [DashboardPeriodPoint], title: String)
  -> DashboardChartOutput
{
  let points = periods.compactMap { point in
    WorkbenchFormat.day(point.date).map {
      DashboardChartOutput.Point(id: point.label, date: $0, value: point.value)
    }
  }
  return DashboardChartOutput(
    series: [
      DashboardChartOutput.Series(
        id: title, label: title, points: points, color: nil, width: 1.5, bar: true)
    ], warnings: [])
}

package func attributionRows(_ attribution: PerformanceAttribution) -> [DashboardReportRow] {
  [
    (L10n.text("Opening Value"), attribution.startValue),
    (L10n.text("Closing Value"), attribution.endValue),
    (L10n.text("Net Inflows"), attribution.netExternalFlows),
    (L10n.text("Gross Income"), attribution.earningsGross),
    (L10n.text("Fees"), attribution.fees), (L10n.text("Taxes"), attribution.taxes),
    (L10n.text("Realised Capital Gains"), attribution.realizedGain),
    (L10n.text("Unrealised Capital Gains"), attribution.unrealizedGain),
    (L10n.text("Currency Effect"), attribution.currencyGain),
  ].map { title, value in
    DashboardReportRow(
      title: title,
      value: DashboardNumber(
        value: value.flatMap(Double.init), style: .currency(attribution.currency)))
  }
}

package func portfolioCostRate(_ report: PerformanceAttribution, tax: Bool) -> DashboardNumber {
  let cost = (tax ? report.taxes : report.fees).flatMap(Double.init)
  guard let cost, let realized = report.realizedGain.flatMap(Double.init),
    let unrealized = report.unrealizedGain.flatMap(Double.init),
    let earnings = report.earningsGross.flatMap(Double.init),
    let fees = report.fees.flatMap(Double.init)
  else { return DashboardNumber(value: nil, style: .percentage) }
  let denominator = realized + unrealized + earnings - (tax ? fees : 0)
  if denominator == 0 { return DashboardNumber(value: .infinity, style: .percentage) }
  if denominator < 0 || cost < 0 {
    return DashboardNumber(value: cost, style: .currency(report.currency))
  }
  return DashboardNumber(value: cost / denominator * 100, style: .percentage)
}

package func fireYears(current: Double, target: Double, savings: Double, annualReturn: Double)
  -> Double
{
  if current >= target { return 0 }
  if savings < 0 { return .infinity }
  let monthly = pow(1 + annualReturn, 1.0 / 12.0) - 1
  if savings == 0 {
    guard current > 0, monthly > 0 else { return .infinity }
    return log(target / current) / log(1 + monthly) / 12
  }
  if monthly <= 0 { return (target - current) / (savings * 12) }
  guard monthly.isFinite else { return .nan }
  var low = 0.0
  var high = 50.0 * 12
  while high - low > 0.01 {
    let mid = (low + high) / 2
    let power = pow(1 + monthly, mid)
    let projected = current * power + savings * ((power - 1) / monthly)
    if projected < target { low = mid } else { high = mid }
  }
  return (low + high) / 24
}
