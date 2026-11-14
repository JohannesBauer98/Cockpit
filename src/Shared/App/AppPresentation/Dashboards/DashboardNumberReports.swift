import AppContracts
import Foundation
import PortfolioCore

extension DashboardReportCache {
  func numberReport(
    _ kind: DashboardWidgetKind, series: DashboardScopeSnapshot, interval: DashboardInterval
  ) -> DashboardNumber? {
    let timeline = series.timeline
    let start = timeline.first
    let end = timeline.last
    let currency = series.currency
    let money = DashboardNumber.Style.currency(currency)
    let risk = riskKinds.contains(kind) ? calculateRisk(timeline) : nil
    let number: DashboardNumber
    switch kind {
    case .totalSum:
      number = DashboardNumber(
        value: series.overview?.totalValue.flatMap(Double.init)
          ?? series.security?.endValue.flatMap(Double.init), style: money)
    case .ttwr: number = DashboardNumber(value: series.twr, style: .percentage)
    case .ttwrAnnualized:
      number = DashboardNumber(
        value: series.benchmark?.annualizedReturnPercent
          ?? annualized(series.twr, from: interval.start, to: interval.end), style: .percentage)
    case .irr: number = DashboardNumber(value: series.irr, style: .percentage)
    case .absoluteChange:
      number = DashboardNumber(
        value: start.flatMap { first in end.map { $0.value - first.value } }, style: money)
    case .delta: number = DashboardNumber(value: end.map { $0.value - $0.invested }, style: money)
    case .absoluteDelta:
      number = DashboardNumber(
        value: end.flatMap { point in point.absoluteInvested.map { point.value - $0 } },
        style: money)
    case .investedCapital: number = DashboardNumber(value: end?.invested, style: money)
    case .absoluteInvestedCapital:
      number = DashboardNumber(value: end?.absoluteInvested, style: money)
    case .savings:
      number = DashboardNumber(
        value: start.flatMap { first in end.map { $0.invested - first.invested } }, style: money)
    case .allTimeHigh:
      number = DashboardNumber(value: timeline.map(\.value).max().map { max(0, $0) }, style: money)
    case .maxDrawdown: number = DashboardNumber(value: risk?.maxDrawdownPercent, style: .percentage)
    case .currentDrawdown:
      number = DashboardNumber(value: currentDrawdown(timeline), style: .percentage)
    case .drawdownDuration:
      number = DashboardNumber(value: risk?.longestDrawdownDays.map(Double.init), style: .days)
    case .volatility:
      number = DashboardNumber(value: risk?.periodVolatilityPercent, style: .percentage)
    case .annualVolatility:
      number = DashboardNumber(value: risk?.annualizedVolatilityPercent, style: .percentage)
    case .semiVolatility:
      number = DashboardNumber(value: risk?.downsideDeviationPercent, style: .percentage)
    case .sharpe:
      let value = riskFreeRate.flatMap { rate in
        series.irr.flatMap { irr in
          risk?.annualizedVolatilityPercent.flatMap { $0 > 0 ? (irr - rate) / $0 : nil }
        }
      }
      number = DashboardNumber(
        value: value, style: .ratio,
        detail: L10n.text("Risk-free rate %@", WorkbenchFormat.percent(riskFreeRate)))
    case .tradeTurnover:
      number = DashboardNumber(
        value: series.overview.flatMap { calculateDashboardRiskMetrics($0).turnoverPercent },
        style: .percentage)
    default: return nil
    }
    return number
  }


}
