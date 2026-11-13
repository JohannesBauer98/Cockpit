import AppContracts
import Foundation
import PortfolioCore

package struct ReportAnalysisRequest: Sendable {
  package let document: PortfolioDocument
  package let scope: ReportScopeSelection
  package let options: OverviewOptions

  package func prepare() throws -> PortfolioReportContext {
    try scope.prepare(in: document, options: options)
  }

  package init(document: PortfolioDocument, scope: ReportScopeSelection, options: OverviewOptions) {
    self.document = document
    self.scope = scope
    self.options = options
  }
}

package func reportOptionsWithStart(_ context: PortfolioReportContext) -> OverviewOptions {
  var options = context.options
  guard options.from == nil else { return options }
  let first = context.document.transactions.lazy.filter {
    contains($0, in: context)
  }
  .map { String($0.date.prefix(10)) }.filter { $0 <= options.date }.min()
  if let day = WorkbenchFormat.day(first ?? options.date) {
    options.from = WorkbenchFormat.calendar.date(byAdding: .day, value: -1, to: day)
      .map(WorkbenchFormat.iso)
  }
  return options
}

package func originalReportBooking(_ row: Transaction, in document: PortfolioDocument)
  -> Transaction?
{
  document.transactions.first { $0.id == row.id }
}

package func contains(_ row: Transaction, in context: PortfolioReportContext)
  -> Bool
{
  if let account = context.options.accountId {
    return row.ownerType == "account" && row.ownerId == account
  }
  if let portfolio = context.options.portfolioId {
    if row.ownerType == "portfolio" { return row.ownerId == portfolio }
    return context.options.includeReferenceAccount
      && row.ownerId == context.document.portfolios.first { $0.id == portfolio }?.referenceAccountId
  }
  return true
}

package func calculateReport<Value: Sendable>(_ work: @escaping @Sendable () throws -> Value)
  async throws
  -> Value
{
  let task = Task.detached(priority: .userInitiated, operation: work)
  return try await withTaskCancellationHandler {
    let value = try await task.value
    try Task.checkCancellation()
    return value
  } onCancel: {
    task.cancel()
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

/// Render an unsaved profile against the active report without changing the stored document.
package func renderChartProfilePreview(_ profile: ChartProfile, request: ReportAnalysisRequest)
  throws -> DashboardReportResult
{
  var source = request.document
  source.chartProfiles = [profile]
  let draft = ReportAnalysisRequest(document: source, scope: request.scope, options: request.options)
  if profile.set.isReturn {
    return try renderPerformanceChartProfile(profile.id, request: draft)
  }
  let context = try draft.prepare()
  let options = reportOptionsWithStart(context)
  guard let from = options.from else {
    throw ViewInputError(L10n.text("The start of the reporting period is unknown."))
  }
  let scope = try draft.scope.resolve(in: source)
  let document = try materializePortfolioReport(source, scope: scope)
  var cache = DashboardReportCache(
    document: document, costMethod: options.costMethod, original: source, reportScope: scope)
  let widget = DashboardWidget(
    type: DashboardWidgetKind.assetChart.rawValue, configuration: ["CONFIG_UUID": profile.id])
  return cache.evaluate(
    widget, kind: .assetChart, interval: DashboardInterval(start: from, end: options.date))
}

package func valuationWarnings(_ overview: Overview?) -> [String] {
  (overview?.warnings ?? [])
    + (overview?.holdings.flatMap { holding in holding.warnings.map { "\(holding.name): \($0)" } }
      ?? [])
}

package func reportIncomeBookings(_ context: PortfolioReportContext) -> [Transaction] {
  let options = context.options
  return context.document.transactions.filter { row in
    let date = String(row.date.prefix(10))
    return row.ownerType == "account" && contains(row, in: context)
      && ["DIVIDENDS", "INTEREST", "INTEREST_CHARGE"].contains(row.type)
      && date <= options.date && options.from.map { date > $0 } != false
  }
}
