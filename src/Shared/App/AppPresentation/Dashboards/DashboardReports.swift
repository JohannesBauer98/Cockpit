import AppContracts
import Foundation
import PortfolioCore

package struct DashboardReportCache {
  private struct Key: Hashable {
    let scope: DashboardScope
    let interval: DashboardInterval
  }
  private var snapshots: [Key: DashboardScopeSnapshot] = [:]
  package let document: PortfolioDocument
  package let costMethod: String
  package let chartCatalog: DashboardChartCatalog
  package let riskFreeRate: Double?
  private let exchange: PortfolioFX?
  private let visibleAccounts: Set<String>
  private let visiblePortfolios: Set<String>
  let referenceAccounts: [String: String]
  package let sourceDocument: PortfolioDocument
  package let hiddenSecurities: Set<String>
  package let hiddenPortfolios: Set<String>

  package init(
    document: PortfolioDocument, costMethod: String, original: PortfolioDocument? = nil,
    reportScope: PortfolioReportScope = .client, hiddenSecurities: Set<String> = [],
    hiddenPortfolios: Set<String> = []
  ) {
    self.document = document
    self.costMethod = costMethod
    self.hiddenSecurities = hiddenSecurities
    self.hiddenPortfolios = hiddenPortfolios
    let original = original ?? document
    sourceDocument = original
    chartCatalog = DashboardChartCatalog(original.chartProfiles)
    riskFreeRate = riskFreeRatePercent(document)
    exchange = try? PortfolioFX(document)
    visibleAccounts = Set(
      original.accounts.map(\.id).filter {
        reportScopeContainsAccount($0, document: original, scope: reportScope)
      })
    visiblePortfolios = Set(
      original.portfolios.map(\.id).filter {
        reportScopeContainsPortfolio($0, document: original, scope: reportScope)
      })
    referenceAccounts = Dictionary(
      original.portfolios.compactMap { portfolio in
        portfolio.referenceAccountId.map { (portfolio.id, $0) }
      }, uniquingKeysWith: { first, _ in first })
  }

  package mutating func snapshot(
    _ scope: DashboardScope, interval: DashboardInterval, retainTimeline: Bool = true
  ) throws -> DashboardScopeSnapshot {
    let key = Key(scope: scope, interval: interval)
    if let cached = snapshots[key] { return cached }
    let overview: Overview?
    let security: SecurityPerformance?
    let benchmark: BenchmarkResult?
    if let options = scope.options(interval, costMethod: costMethod) {
      try checkMembership(scope)
      var value = try calculateOverview(document, options: options)
      value.balances.removeAll { !visibleAccounts.contains($0.accountId) }
      overview = value
      security = nil
      benchmark = nil
    } else if case .security(let id) = scope {
      guard let match = document.securities.first(where: { $0.id == id }) else {
        throw ViewInputError(L10n.text("The security for this data series is missing."))
      }
      var scoped = document
      scoped.securities = [match]
      let options = OverviewOptions(
        date: interval.end, from: interval.start, costMethod: costMethod)
      overview = nil
      security = try calculateSecurityPerformance(scoped, options: options).first
      benchmark = nil
    } else if case .benchmark(let id) = scope {
      overview = nil
      security = nil
      benchmark = try calculateBenchmark(
        document, securityId: id, from: interval.start, date: interval.end)
    } else {
      throw ViewInputError(L10n.text("This data series is not yet supported."))
    }
    let snapshot = DashboardScopeSnapshot(
      overview: overview, security: security, benchmark: benchmark)
    if retainTimeline { snapshots[key] = snapshot }
    return snapshot
  }

  private func openingPayments(
    for scope: DashboardScope, interval: DashboardInterval, timeline: [TimelinePoint]
  ) -> () throws -> [TimelinePoint] {
    let document = document
    let options = scope.options(interval, costMethod: costMethod)
    return {
      guard let options else { return timeline }
      return try dashboardTimelineWithOpeningDay(document, options: options, timeline: timeline)
    }
  }

  package mutating func evaluate(
    _ widget: DashboardWidget, kind: DashboardWidgetKind, interval: DashboardInterval
  ) -> DashboardReportResult {
    let unknown = kind.unsupportedKeys(widget.configuration)
    if !unknown.isEmpty {
      return DashboardReportResult(
        report: .unavailable(
          L10n.text(
            "The following Portfolio Performance options are not yet supported: %@.",
            unknown.joined(separator: ", "))
        ))
    }
    if kind == .returnChart, let raw = widget.configuration["AGGREGATION"], !raw.isEmpty,
      DashboardChartAggregation(rawValue: raw) == nil
    {
      return DashboardReportResult(
        report: .unavailable(
          L10n.text("This imported time grouping is not yet supported."))
      )
    }
    do {
      if kind == .website {
        guard let raw = widget.configuration["URL"], let url = URL(string: raw),
          ["https", "http"].contains(url.scheme?.lowercased() ?? ""), url.host != nil,
          url.user == nil, url.password == nil
        else {
          return DashboardReportResult(
            report: .unavailable(L10n.text("Enter a valid web address.")))
        }
        return DashboardReportResult(report: .website(url))
      }
      if kind == .limitExceeded || kind == .followUp {
        return attributeReport(widget, kind: kind, date: interval.end)
      }
      if kind.requiresSecurity { return securityReport(widget, kind: kind, interval: interval) }
      if kind == .yearlyReturnHeatmap { return try yearlyHeatmapReport(widget, interval: interval) }
      if kind == .monthlyReturnHeatmap {
        return try monthlyHeatmapReport(widget, interval: interval)
      }
      guard let scope = configuredScope(widget) else {
        return DashboardReportResult(
          report: .unavailable(L10n.text("The selected data series is not yet supported."))
        )
      }
      try checkMembership(scope)
      if kind == .earningsByTaxonomy {
        return earningsTaxonomyReport(widget, scope: scope, interval: interval)
      }
      if kind.acceptsTaxonomy { return try taxonomyReport(widget, kind: kind, interval: interval) }
      if kind == .exchangeRate { return try exchangeRateReport(widget, interval: interval) }
      if kind == .investmentsHeatmap {
        return try investmentHeatmap(widget, scope: scope, interval: interval)
      }
      if kind == .dividendEvents {
        return try dividendReport(widget, scope: scope, today: interval.end)
      }
      if kind == .topContributors {
        return try contributionReport(widget, scope: scope, interval: interval)
      }
      if kind == .ratio { return try ratioReport(widget, scope: scope, interval: interval) }
      if kind == .activityChart { return activityReport(widget, scope: scope, interval: interval) }
      if kind == .holdingsChart { return try holdingsReport(scope, interval: interval) }
      if kind == .topContributorsReturn {
        return try topReturnReport(widget, scope: scope, interval: interval)
      }
      if kind.isTradeWidget {
        return try tradeReport(widget, kind: kind, scope: scope, interval: interval)
      }
      if kind == .earnings { return earningsList(widget, scope: scope, interval: interval) }
      if kind == .eventList {
        return eventsReport(widget, kind: kind, interval: interval)
      }
      let series = try snapshot(scope, interval: interval)
      if kind == .fire { return fireReport(widget, series: series, interval: interval) }
      if kind == .clientSeriesChart {
        let chart = configuredClientChart(
          widget.configuration[DashboardClientSeriesSelection.key], timeline: series.timeline,
          openingPayments: openingPayments(
            for: scope, interval: interval, timeline: series.timeline))
        return DashboardReportResult(
          report: .chart(chart, isReturn: false), warnings: series.warnings)
      }
      if kind == .returnChart || kind == .assetChart {
        guard let overview = series.overview else {
          throw ViewInputError(
            L10n.text("This chart requires a portfolio valuation."))
        }
        let request = DashboardChartRequest(widget: widget, from: interval.start)
        let payments =
          request.isReturn
          ? nil : openingPayments(for: scope, interval: interval, timeline: overview.timeline)
        let chart = renderProfile(
          request, overview: overview, interval: interval,
          openingPayments: payments)
        return DashboardReportResult(
          report: .chart(chart, isReturn: request.isReturn), warnings: series.warnings)
      }
      if [.calculation, .taxRate, .feeRate].contains(kind) {
        let selected = widget.configuration["COST_METHOD"]
        let method =
          selected == "MOVING_AVERAGE" ? "movingAverage" : selected == "FIFO" ? "fifo" : costMethod
        guard let options = scope.options(interval, costMethod: method) else {
          throw ViewInputError(
            L10n.text("Calculating contributions requires an account or portfolio data series."))
        }
        let result = try calculateAttribution(document, options: options)
        if kind == .calculation {
          return DashboardReportResult(
            report: .rows(attributionRows(result)), warnings: result.warnings)
        }
        return DashboardReportResult(
          report: .number(portfolioCostRate(result, tax: kind == .taxRate)),
          warnings: result.warnings)
      }
      if kind == .drawdownChart {
        return DashboardReportResult(
          report: .chart(drawdownChart(series.timeline), isReturn: true),
          warnings: series.warnings)
      }
      if let periodReport = periodicReport(widget, kind: kind, series: series) {
        return DashboardReportResult(report: periodReport, warnings: series.warnings)
      }
      if let metric = numberReport(kind, series: series, interval: interval) {
        let riskWarnings = riskKinds.contains(kind) ? calculateRisk(series.timeline).warnings : []
        return DashboardReportResult(
          report: .number(metric), warnings: series.warnings + riskWarnings)
      }
      return DashboardReportResult(
        report: .unavailable(L10n.text("This element is not yet supported.")))
    } catch {
      return DashboardReportResult(report: .unavailable(error.localizedDescription))
    }
  }

  package mutating func renderProfile(
    _ request: DashboardChartRequest, overview: Overview, interval: DashboardInterval,
    openingPayments: (() throws -> [TimelinePoint])? = nil,
    benchmark: ((String) throws -> BenchmarkResult)? = nil
  ) -> DashboardChartOutput {
    let catalog = chartCatalog
    let snapshotDocument = document
    return catalog.render(
      request, document: snapshotDocument, overview: overview, openingPayments: openingPayments,
      benchmark: benchmark
    ) { id in
      guard let scope = resolvedSeries(id), scope != .client else { return nil }
      let item = try snapshot(scope, interval: interval)
      return DashboardScopedLine(
        label: scopeName(scope),
        points: item.timeline.compactMap { point in
          if request.isReturn { return point.returnPercent.map { (point.date, $0) } }
          return (point.date, point.value)
        }, warnings: item.warnings)
    }
  }

  var riskKinds: Set<DashboardWidgetKind> { [
    .maxDrawdown, .currentDrawdown, .drawdownDuration, .volatility, .annualVolatility,
    .semiVolatility, .sharpe,
  ] }

  package func convertedMoney(_ value: Decimal, currency: String, day: String) -> Decimal? {
    if value == 0 || currency == document.baseCurrency { return value }
    guard let raw = try? exchange?.rate(from: currency, to: document.baseCurrency, date: day),
      let rate = WorkbenchFormat.decimal(raw)
    else { return nil }
    return dashboardCent(value * rate)
  }

  package func configuredScope(_ widget: DashboardWidget) -> DashboardScope? {
    let filter = WorkbenchFormat.trimmed(widget.configuration["CLIENT_FILTER"] ?? "")
    if !filter.isEmpty { return defaultFilter(filter) }
    return resolvedSeries(widget.configuration["DATA_SERIES"])
  }

  private func checkMembership(_ scope: DashboardScope) throws {
    switch scope {
    case .account(let id) where !visibleAccounts.contains(id):
      throw ViewInputError(
        L10n.text("The account for this data series is outside the report scope or missing."))
    case .portfolio(let id, let includeAccount):
      guard visiblePortfolios.contains(id) else {
        throw ViewInputError(
          L10n.text("The portfolio for this data series is outside the report scope or missing."))
      }
      if includeAccount, let account = referenceAccounts[id], !visibleAccounts.contains(account) {
        throw ViewInputError(
          L10n.text(
            "The reference account for this data series is outside the report scope or missing.")
        )
      }
    default: break
    }
  }

  package func resolvedSeries(_ id: String?) -> DashboardScope? {
    if let id, let parsed = DashboardDataSeriesKind.parse(id), parsed.kind == .clientFilter {
      return defaultFilter(parsed.value)
    }
    return DashboardScope.resolve(id)
  }

  private func defaultFilter(_ id: String) -> DashboardScope? {
    let values = id.split(separator: ",").map(String.init)
    guard let portfolio = values.first else { return nil }
    if values.count == 1 { return .portfolio(portfolio, includeAccount: false) }
    if values.count == 2 && values[1] == referenceAccounts[portfolio] {
      return .portfolio(portfolio, includeAccount: true)
    }
    return nil
  }

  private mutating func holdingsReport(_ scope: DashboardScope, interval: DashboardInterval) throws
    -> DashboardReportResult
  {
    let end = DashboardInterval(start: interval.end, end: interval.end)
    let snapshot = try snapshot(scope, interval: end)
    guard let overview = snapshot.overview else {
      return DashboardReportResult(
        report: .unavailable(
          L10n.text("Asset allocation requires an account or portfolio.")))
    }
    var values: [String: (String, Decimal)] = [:]
    var warnings = snapshot.warnings
    for row in overview.balances {
      guard let balance = WorkbenchFormat.decimal(row.balance), balance > 0 else { continue }
      if let value = convertedMoney(balance, currency: row.currency, day: interval.end) {
        values[row.accountId] = (row.name, value)
      } else {
        warnings.append(L10n.text("%@: The exchange rate is missing.", row.name))
      }
    }
    for holding in overview.holdings
    where !hiddenSecurities.contains(holding.securityId)
      && holding.portfolioId.map(hiddenPortfolios.contains) != true
    {
      guard let balance = WorkbenchFormat.decimal(holding.value), balance > 0 else { continue }
      if let value = convertedMoney(balance, currency: holding.currency, day: interval.end) {
        values[holding.securityId] = (holding.name, (values[holding.securityId]?.1 ?? 0) + value)
      } else {
        warnings.append(L10n.text("%@: The exchange rate is missing.", holding.name))
      }
    }
    let slices = values.map { id, value in
      DashboardSlice(id: id, name: value.0, value: NSDecimalNumber(decimal: value.1).doubleValue)
    }.sorted { $0.value > $1.value }
    return DashboardReportResult(
      report: .pie(slices, currency: overview.baseCurrency), warnings: warnings)
  }


}
