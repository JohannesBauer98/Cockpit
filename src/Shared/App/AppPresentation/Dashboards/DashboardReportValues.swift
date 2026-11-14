import AppContracts
import Foundation
import PortfolioCore

package struct DashboardNumber: Sendable {
  package enum Style: Sendable {
    case currency(String)
    case percentage, ratio, rate, days, years, count
    case quote(String)
    case text(String)
  }
  package var value: Double?
  package let style: Style
  package var detail: String? = nil

  package init(value: Double? = nil, style: Style, detail: String? = nil) {
    self.value = value
    self.style = style
    self.detail = detail
  }
}

package struct DashboardReportRow: Identifiable, Sendable {
  package var id: String { title }
  package let title: String
  package let value: DashboardNumber
  package var securityId: String? = nil

  package init(title: String, value: DashboardNumber, securityId: String? = nil) {
    self.title = title
    self.value = value
    self.securityId = securityId
  }
}

package enum DashboardReport: Sendable {
  case number(DashboardNumber)
  case rows([DashboardReportRow])
  case chart(DashboardChartOutput, isReturn: Bool)
  case heatmap([DashboardPeriodPoint], style: DashboardNumber.Style)
  case yearlyHeatmap(DashboardYearlyHeatmap)
  case monthlyHeatmap(DashboardMonthlyHeatmap)
  case investmentHeatmap([InvestmentHeatmapYear], currency: String, showAverage: Bool)
  case allocation(TaxonomyAllocation, kind: DashboardWidgetKind)
  case pie([DashboardSlice], currency: String)
  case earnings(
    [DashboardEarningsMonth], currency: String, total: Double?, layout: String, currentMonth: String
  )
  case website(URL)
  case unavailable(String)
}

package struct DashboardPeriodPoint: Identifiable, Sendable {
  package var id: String { label }
  package let label: String
  package let date: String
  package let value: Double

  package init(label: String, date: String, value: Double) {
    self.label = label
    self.date = date
    self.value = value
  }
}

package struct DashboardSlice: Identifiable, Sendable {
  package let id: String
  package let name: String
  package let value: Double
  package var color: UInt32? = nil

  package init(id: String, name: String, value: Double, color: UInt32? = nil) {
    self.id = id
    self.name = name
    self.value = value
    self.color = color
  }
}

package struct DashboardEarningsMonth: Identifiable, Sendable {
  package var id: String { month }
  package let month: String
  package let total: Double?
  package let rows: [DashboardReportRow]
  package let hasHiddenRows: Bool

  package init(month: String, total: Double? = nil, rows: [DashboardReportRow], hasHiddenRows: Bool)
  {
    self.month = month
    self.total = total
    self.rows = rows
    self.hasHiddenRows = hasHiddenRows
  }
}

package struct DashboardReportResult: Sendable {
  package let report: DashboardReport
  package var warnings: [String] = []

  package init(report: DashboardReport, warnings: [String] = []) {
    self.report = report
    self.warnings = warnings
  }
}

package enum DashboardScope: Hashable, Sendable {
  case client
  case account(String)
  case portfolio(String, includeAccount: Bool)
  case security(String)
  case benchmark(String)

  package static func resolve(_ id: String?) -> Self? {
    guard let id, !id.isEmpty else { return .client }
    guard let series = DashboardDataSeriesKind.parse(id) else { return nil }
    switch series.kind {
    case .client: return series.value == "totals" ? .client : nil
    case .account: return .account(series.value)
    case .portfolio: return .portfolio(series.value, includeAccount: false)
    case .portfolioWithAccount: return .portfolio(series.value, includeAccount: true)
    case .security: return .security(series.value)
    case .securityBenchmark: return .benchmark(series.value)
    default: return nil
    }
  }

  package func options(_ interval: DashboardInterval, costMethod: String) -> OverviewOptions? {
    switch self {
    case .client:
      return OverviewOptions(date: interval.end, from: interval.start, costMethod: costMethod)
    case .account(let id):
      return OverviewOptions(
        date: interval.end, from: interval.start, accountId: id, costMethod: costMethod)
    case .portfolio(let id, let includeAccount):
      return OverviewOptions(
        date: interval.end, from: interval.start, portfolioId: id, costMethod: costMethod,
        includeReferenceAccount: includeAccount)
    default: return nil
    }
  }
}

package struct DashboardScopeSnapshot: Sendable {
  package let overview: Overview?
  package let security: SecurityPerformance?
  package let benchmark: BenchmarkResult?

  package var currency: String {
    overview?.baseCurrency ?? security?.currency ?? benchmark?.currency ?? "EUR"
  }
  package var timeline: [TimelinePoint] { overview?.timeline ?? security?.timeline ?? [] }
  package var twr: Double? { overview?.twr ?? security?.twr ?? benchmark?.changePercent }
  package var irr: Double? { overview?.irr ?? security?.irr }
  package var warnings: [String] {
    overview?.warnings ?? security?.warnings ?? benchmark?.warnings ?? []
  }

  package init(
    overview: Overview? = nil, security: SecurityPerformance? = nil,
    benchmark: BenchmarkResult? = nil
  ) {
    self.overview = overview
    self.security = security
    self.benchmark = benchmark
  }
}
