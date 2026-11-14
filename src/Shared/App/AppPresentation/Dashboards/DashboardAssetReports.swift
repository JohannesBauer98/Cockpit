import AppContracts
import Foundation
import PortfolioCore

extension DashboardReportCache {
  func taxonomyReport(
    _ widget: DashboardWidget, kind: DashboardWidgetKind, interval: DashboardInterval
  ) throws -> DashboardReportResult {
    let id = widget.configuration["TAXONOMY"] ?? document.taxonomies.first?.id
    guard let id else {
      return DashboardReportResult(report: .unavailable(L10n.text("Select a classification.")))
    }
    let options = OverviewOptions(date: interval.end, from: interval.end, costMethod: costMethod)
    let report = try calculateTaxonomyAllocation(document, taxonomyId: id, options: options)
    return DashboardReportResult(report: .allocation(report, kind: kind), warnings: report.warnings)
  }

  func tradeReport(
    _ widget: DashboardWidget, kind: DashboardWidgetKind, scope: DashboardScope,
    interval: DashboardInterval
  ) throws -> DashboardReportResult {
    guard let options = scope.options(interval, costMethod: costMethod), options.accountId == nil
    else {
      throw ViewInputError(
        L10n.text("Trading analysis is not yet available for this selection."))
    }
    let method = widget.configuration["COST_METHOD"] ?? "FIFO"
    guard kind != .tradeProfitLoss || method == "FIFO" else {
      throw ViewInputError(
        L10n.text("This cost basis method is not yet supported for closed trades."))
    }
    let result = try collectClosedTrades(document, options: options)
    let trades = result.trades
    let report: DashboardReport
    if kind == .tradeStatistics {
      let gains = trades.filter { ($0.profitLoss.flatMap(Double.init) ?? 0) > 0 }.count
      let counted = trades.filter { $0.profitLoss != nil }.count
      report = .rows([
        DashboardReportRow(
          title: L10n.text("Closed"),
          value: DashboardNumber(value: Double(trades.count), style: .count)
        ),
        DashboardReportRow(
          title: L10n.text("Profitable"),
          value: DashboardNumber(
            value: counted == trades.count ? Double(gains) : nil, style: .count)),
        DashboardReportRow(
          title: L10n.text("Without Profit"),
          value: DashboardNumber(
            value: counted == trades.count ? Double(trades.count - gains) : nil, style: .count)),
      ])
    } else if kind == .tradeProfitLoss {
      let amounts = trades.compactMap { $0.profitLoss.flatMap(Double.init) }
      let value = amounts.count == trades.count ? amounts.reduce(0, +) : nil
      report = .number(DashboardNumber(value: value, style: .currency(document.baseCurrency)))
    } else {
      let days = calculateAverageHoldingPeriod(result)
      let years = widget.configuration["METRIC"] == "YEAR"
      report = .number(
        DashboardNumber(value: days.map { years ? $0 / 365 : $0 }, style: years ? .years : .days))
    }
    return DashboardReportResult(report: report, warnings: result.warnings)
  }

  func securityReport(
    _ widget: DashboardWidget, kind: DashboardWidgetKind, interval: DashboardInterval
  ) -> DashboardReportResult {
    let selection = widget.configuration["DATA_SERIES"].flatMap(DashboardDataSeriesKind.parse)
    let security = selection.flatMap { match in document.securities.first { $0.id == match.value } }
    guard let security else {
      return DashboardReportResult(
        report: .unavailable(L10n.text("Select a security.", key: "booking.selectSecurity")))
    }
    let quotes = mergedQuotes(security)
    let latest = quotes.last(where: { $0.date <= interval.end }) ?? quotes.first
    guard let latest, let value = Double(latest.value) else {
      return DashboardReportResult(
        report: .unavailable(L10n.text("Quotes are missing for this security.")))
    }
    if kind == .latestPrice {
      return DashboardReportResult(
        report: .number(
          DashboardNumber(
            value: value, style: .quote(security.currency),
            detail: "\(security.name) · \(WorkbenchFormat.dayLabel(latest.date))")))
    }
    let values = quotes.filter { $0.date > interval.start && $0.date <= interval.end }.compactMap {
      Double($0.value)
    }
    let distance = values.max().flatMap { $0 > 0 ? (value / $0 - 1) * 100 : nil }
    return DashboardReportResult(
      report: .number(DashboardNumber(value: distance, style: .percentage, detail: security.name)))
  }


}
