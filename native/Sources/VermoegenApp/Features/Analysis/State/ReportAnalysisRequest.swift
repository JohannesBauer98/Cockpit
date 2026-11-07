import AppContracts
import AppInterface
import DesignSystem
import Foundation
import PortfolioCore

package func reportIncomeBookings(_ context: PortfolioReportContext) -> [Transaction] {
  let options = context.options
  return context.document.transactions.filter { row in
    let date = String(row.date.prefix(10))
    return row.ownerType == "account" && contains(row, in: context)
      && ["DIVIDENDS", "INTEREST", "INTEREST_CHARGE"].contains(row.type)
      && date <= options.date && options.from.map { date > $0 } != false
  }
}

package func renderPerformanceChartProfile(_ id: String, request: ReportAnalysisRequest) throws
  -> DashboardReportResult
{
  let context = try request.prepare()
  let options = reportOptionsWithStart(context)
  guard let from = options.from else {
    throw ViewInputError(L10n.text("The start of the reporting period is unknown."))
  }
  let scope = try request.scope.resolve(in: request.document)
  let document = try materializePortfolioReport(request.document, scope: scope)
  var cache = DashboardReportCache(
    document: document, costMethod: options.costMethod, original: request.document,
    reportScope: scope)
  let widget = DashboardWidget(type: "CHART", configuration: ["CONFIG_UUID": id])
  let overview = try calculateOverview(context.document, options: options)
  let interval = DashboardInterval(start: from, end: options.date)
  let chart = cache.renderProfile(
    DashboardChartRequest(widget: widget, from: from), overview: overview, interval: interval,
    benchmark: { try calculateBenchmark(context.document, securityId: $0, options: options) })
  return DashboardReportResult(report: .chart(chart, isReturn: true), warnings: overview.warnings)
}
