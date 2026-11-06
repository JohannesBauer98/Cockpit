import Foundation
import PortfolioCore

struct DashboardNumber: Sendable {
  enum Style: Sendable {
    case currency(String)
    case percentage, ratio, rate, days, years, count
    case quote(String)
    case text(String)
  }
  var value: Double?
  let style: Style
  var detail: String? = nil
}

struct DashboardReportRow: Identifiable, Sendable {
  var id: String { title }
  let title: String
  let value: DashboardNumber
  var securityId: String? = nil
}

enum DashboardReport: Sendable {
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

struct DashboardPeriodPoint: Identifiable, Sendable {
  var id: String { label }
  let label: String
  let date: String
  let value: Double
}

struct DashboardSlice: Identifiable, Sendable {
  let id: String
  let name: String
  let value: Double
  var color: UInt32? = nil
}

struct DashboardEarningsMonth: Identifiable, Sendable {
  var id: String { month }
  let month: String
  let total: Double?
  let rows: [DashboardReportRow]
  let hasHiddenRows: Bool
}

struct DashboardReportResult: Sendable {
  let report: DashboardReport
  var warnings: [String] = []
}

enum DashboardScope: Hashable, Sendable {
  case client
  case account(String)
  case portfolio(String, includeAccount: Bool)
  case security(String)
  case benchmark(String)

  static func resolve(_ id: String?) -> Self? {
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

  func options(_ interval: DashboardInterval, costMethod: String) -> OverviewOptions? {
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

struct DashboardScopeSnapshot: Sendable {
  let overview: Overview?
  let security: SecurityPerformance?
  let benchmark: BenchmarkResult?

  var currency: String {
    overview?.baseCurrency ?? security?.currency ?? benchmark?.currency ?? "EUR"
  }
  var timeline: [TimelinePoint] { overview?.timeline ?? security?.timeline ?? [] }
  var twr: Double? { overview?.twr ?? security?.twr ?? benchmark?.changePercent }
  var irr: Double? { overview?.irr ?? security?.irr }
  var warnings: [String] { overview?.warnings ?? security?.warnings ?? benchmark?.warnings ?? [] }
}

struct DashboardReportCache {
  private struct Key: Hashable {
    let scope: DashboardScope
    let interval: DashboardInterval
  }
  private var snapshots: [Key: DashboardScopeSnapshot] = [:]
  let document: PortfolioDocument
  let costMethod: String
  let chartCatalog: DashboardChartCatalog
  let riskFreeRate: Double?
  private let exchange: PortfolioFX?
  private let visibleAccounts: Set<String>
  private let visiblePortfolios: Set<String>
  private let referenceAccounts: [String: String]
  let sourceDocument: PortfolioDocument
  let hiddenSecurities: Set<String>
  let hiddenPortfolios: Set<String>

  init(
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

  mutating func snapshot(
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
        throw ViewInputError(L10n.text("Das Wertpapier der Datenreihe fehlt."))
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
      throw ViewInputError(L10n.text("Diese Datenreihe wird noch nicht ausgewertet."))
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

  mutating func evaluate(
    _ widget: DashboardWidget, kind: DashboardWidgetKind, interval: DashboardInterval
  ) -> DashboardReportResult {
    let unknown = kind.unsupportedKeys(widget.configuration)
    if !unknown.isEmpty {
      return DashboardReportResult(
        report: .unavailable(
          L10n.text(
            "Optionen aus Portfolio Performance werden noch nicht ausgewertet: %@.",
            unknown.joined(separator: ", "))
        ))
    }
    if kind == .returnChart, let raw = widget.configuration["AGGREGATION"], !raw.isEmpty,
      DashboardChartAggregation(rawValue: raw) == nil
    {
      return DashboardReportResult(
        report: .unavailable(
          L10n.text("Diese importierte zeitliche Gruppierung wird noch nicht ausgewertet."))
      )
    }
    do {
      if kind == .website {
        guard let raw = widget.configuration["URL"], let url = URL(string: raw),
          ["https", "http"].contains(url.scheme?.lowercased() ?? ""), url.host != nil,
          url.user == nil, url.password == nil
        else {
          return DashboardReportResult(
            report: .unavailable(L10n.text("Hinterlege eine gültige Webadresse.")))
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
          report: .unavailable(L10n.text("Die ausgewählte Datenreihe wird noch nicht ausgewertet."))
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
            L10n.text("Für dieses Diagramm wird eine Portfoliobewertung benötigt."))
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
            L10n.text("Für die Beitragsrechnung wird eine Konto- oder Depotdatenreihe benötigt."))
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
          report: .chart(drawdownChart(series.timeline), isReturn: true), warnings: series.warnings)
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
        report: .unavailable(L10n.text("Dieses Element wird noch nicht ausgewertet.")))
    } catch {
      return DashboardReportResult(report: .unavailable(error.localizedDescription))
    }
  }

  mutating func renderProfile(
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

  private let riskKinds: Set<DashboardWidgetKind> = [
    .maxDrawdown, .currentDrawdown, .drawdownDuration, .volatility, .annualVolatility,
    .semiVolatility, .sharpe,
  ]

  private func numberReport(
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
        detail: L10n.text("Risikofreier Zinssatz %@", WorkbenchFormat.percent(riskFreeRate)))
    case .tradeTurnover:
      number = DashboardNumber(
        value: series.overview.flatMap { calculateDashboardRiskMetrics($0).turnoverPercent },
        style: .percentage)
    default: return nil
    }
    return number
  }

  private func periodicReport(
    _ widget: DashboardWidget, kind: DashboardWidgetKind, series: DashboardScopeSnapshot
  ) -> DashboardReport? {
    let rows = series.timeline
    switch kind {
    case .monthlyTransfers:
      var last = rows.first?.invested
      let changes = rows.dropFirst().compactMap { point -> (String, Double)? in
        defer { last = point.invested }
        return last.map { (point.date, point.invested - $0) }
      }
      return .heatmap(sumPeriods(changes, period: .month), style: .currency(series.currency))
    case .monthlyEarnings, .quarterlyEarnings, .yearlyEarnings, .earningsHeatmap, .taxesHeatmap,
      .feesHeatmap:
      let gross = widget.configuration["NET_GROSS"] == "GROSS"
      let earningsType = widget.configuration["EARNING_TYPE"]
      let values = rows.dropFirst().compactMap { point -> (String, Double)? in
        let value: Double? =
          switch (kind, earningsType) {
          case (.taxesHeatmap, _): point.taxes
          case (.feesHeatmap, _): point.fees
          case (_, "DIVIDENDS"): gross ? point.dividendsGross : point.dividendsNet
          case (_, "INTEREST"): gross ? point.interestGross : point.interestNet
          default: gross ? point.earningsGross : point.earningsNet
          }
        return value.map { (point.date, $0) }
      }
      let period: DashboardBucket =
        kind == .yearlyEarnings ? .year : kind == .quarterlyEarnings ? .quarter : .month
      let data = sumPeriods(values, period: period)
      if [.monthlyEarnings, .quarterlyEarnings, .yearlyEarnings].contains(kind) {
        return .chart(periodChart(data, title: kind.label), isReturn: false)
      }
      return .heatmap(data, style: .currency(series.currency))
    default: return nil
    }
  }

  private mutating func yearlyHeatmapReport(
    _ widget: DashboardWidget, interval: DashboardInterval
  ) throws -> DashboardReportResult {
    typealias Config = DashboardYearlyHeatmapConfiguration
    typealias Matrix = DashboardYearlyHeatmap
    guard let years = interval.calendarYears() else {
      return DashboardReportResult(
        report: .unavailable(L10n.text("Der Zeitraum lässt sich nicht in Kalenderjahre aufteilen."))
      )
    }
    let requested = Config.series(widget.configuration[Config.seriesKey])
    let ornament = Config.ornaments(widget.configuration[Config.layoutKey])
    let known = Dictionary(
      uniqueKeysWithValues: Config.options(sourceDocument).map { ($0.id, $0.title) })
    let rawSchema = widget.configuration[Config.schemaKey]
    let schema = rawSchema.flatMap(Config.ColorSchema.init(rawValue:)) ?? .greenYellowRed
    var warnings: Set<String> = []
    if !ornament.valid {
      warnings.insert(L10n.text("Ein importierter Jahreszusatz ist unbekannt."))
    }
    if let rawSchema, !rawSchema.isEmpty, Config.ColorSchema(rawValue: rawSchema) == nil {
      warnings.insert(
        L10n.text(
          "Das importierte Farbschema ist unbekannt. Das Standardfarbschema wird verwendet."))
    }
    var series: [(column: Matrix.Column, scope: DashboardScope?)] = []
    for entry in requested where !entry.id.isEmpty {
      let label = known[entry.id] ?? entry.id
      let scope = known[entry.id] == nil ? nil : resolvedSeries(entry.id)
      if scope == nil {
        warnings.insert(L10n.text("Die Datenreihe „%@“ kann nicht bewertet werden.", label))
      }
      series.append((.init(id: entry.id, title: label), scope))
    }
    if series.isEmpty { warnings.insert(L10n.text("Das Widget enthält keine lesbare Datenreihe.")) }

    var rows: [Matrix.Row] = []
    for year in years {
      try Task.checkCancellation()
      let period = DashboardInterval.calendarYears(year, year)
      let values = try yearlyHeatmapValues(series, period: period, warnings: &warnings)
      rows.append(.init(id: String(year), title: String(year), values: values))
    }
    let standardDeviation =
      ornament.values.contains(.standardDeviation)
      ? series.indices.map { index -> Double? in
        let values = rows.compactMap { $0.values[index] }
        guard !values.isEmpty, values.count == rows.count else { return nil }
        let mean = values.reduce(0, +) / Double(values.count)
        let deviation = sqrt(values.map { pow($0 - mean, 2) }.reduce(0, +) / Double(values.count))
        return deviation.isFinite ? deviation : nil
      } : []
    if ornament.values.contains(.sum), let first = years.first, let last = years.last {
      let period = DashboardInterval.calendarYears(first, last)
      let values = try yearlyHeatmapValues(series, period: period, warnings: &warnings)
      rows.append(.init(id: "sum", title: L10n.text("Gesamt"), values: values))
    }
    if ornament.values.contains(.standardDeviation), !years.isEmpty {
      rows.append(
        .init(id: "sd", title: L10n.text("Standardabweichung"), values: standardDeviation))
    }
    var columns = series.map(\.column)
    if ornament.values.contains(.geometricMean) {
      columns.append(.init(id: "geom", title: L10n.text("Geometrisches Mittel")))
      rows = rows.map { row in
        let values = row.values.compactMap { $0 }
        var mean: Double?
        if !values.isEmpty, values.count == row.values.count {
          let factor = values.reduce(1.0) { $0 * (1 + $1 / 100) }
          let computed = (pow(factor, 1 / Double(values.count)) - 1) * 100
          if computed.isFinite { mean = computed }
        }
        return .init(id: row.id, title: row.title, values: row.values + [mean])
      }
    }
    return DashboardReportResult(
      report: .yearlyHeatmap(.init(columns: columns, rows: rows, schema: schema)),
      warnings: warnings.sorted())
  }

  private mutating func yearlyHeatmapValues(
    _ series: [(column: DashboardYearlyHeatmap.Column, scope: DashboardScope?)],
    period: DashboardInterval, warnings: inout Set<String>
  ) throws -> [Double?] {
    var calculated: [DashboardScope: Double?] = [:]
    return try series.map { entry in
      guard let scope = entry.scope else { return nil }
      if let cached = calculated[scope] { return cached }
      let value = try yearlyHeatmapValue(
        scope, label: entry.column.title, period: period, warnings: &warnings)
      calculated.updateValue(value, forKey: scope)
      return value
    }
  }

  private mutating func yearlyHeatmapValue(
    _ scope: DashboardScope, label: String, period: DashboardInterval, warnings: inout Set<String>
  ) throws -> Double? {
    try Task.checkCancellation()
    do {
      // A matrix only needs scalar values; keep long daily timelines out of the shared cache.
      let value = try snapshot(scope, interval: period, retainTimeline: false)
      if value.twr == nil, !hasScopeHistory(scope, through: period.end) { return 0 }
      warnings.formUnion(value.warnings.map { "\(label) · \($0)" })
      if let twr = value.twr, twr.isFinite { return twr }
      if value.warnings.isEmpty {
        warnings.insert(L10n.text("%@ · Die Rendite ist für einen Zeitraum offen.", label))
      }
      return nil
    } catch {
      try Task.checkCancellation()
      warnings.insert("\(label) · \(error.localizedDescription)")
      return nil
    }
  }

  func hasScopeHistory(_ scope: DashboardScope, through end: String) -> Bool {
    if case .benchmark = scope { return true }
    return document.transactions.contains { row in
      guard String(row.date.prefix(10)) <= end else { return false }
      switch scope {
      case .client: return true
      case .account(let id): return row.ownerType == "account" && row.ownerId == id
      case .portfolio(let id, let withAccount):
        return (row.ownerType == "portfolio" && row.ownerId == id)
          || (withAccount && row.ownerType == "account" && row.ownerId == referenceAccounts[id])
      case .security(let id): return row.securityId == id
      case .benchmark: return true
      }
    }
  }

  private func taxonomyReport(
    _ widget: DashboardWidget, kind: DashboardWidgetKind, interval: DashboardInterval
  ) throws -> DashboardReportResult {
    let id = widget.configuration["TAXONOMY"] ?? document.taxonomies.first?.id
    guard let id else {
      return DashboardReportResult(report: .unavailable(L10n.text("Wähle eine Klassifizierung.")))
    }
    let options = OverviewOptions(date: interval.end, from: interval.end, costMethod: costMethod)
    let report = try calculateTaxonomyAllocation(document, taxonomyId: id, options: options)
    return DashboardReportResult(report: .allocation(report, kind: kind), warnings: report.warnings)
  }

  private func tradeReport(
    _ widget: DashboardWidget, kind: DashboardWidgetKind, scope: DashboardScope,
    interval: DashboardInterval
  ) throws -> DashboardReportResult {
    guard let options = scope.options(interval, costMethod: costMethod), options.accountId == nil
    else {
      throw ViewInputError(
        L10n.text("Die Handelsauswertung dieser Auswahl ist noch nicht verfügbar."))
    }
    let method = widget.configuration["COST_METHOD"] ?? "FIFO"
    guard kind != .tradeProfitLoss || method == "FIFO" else {
      throw ViewInputError(
        L10n.text("Diese Einstandsmethode wird für abgeschlossene Trades noch nicht ausgewertet."))
    }
    let result = try collectClosedTrades(document, options: options)
    let trades = result.trades
    let report: DashboardReport
    if kind == .tradeStatistics {
      let gains = trades.filter { ($0.profitLoss.flatMap(Double.init) ?? 0) > 0 }.count
      let counted = trades.filter { $0.profitLoss != nil }.count
      report = .rows([
        DashboardReportRow(
          title: L10n.text("Abgeschlossen"),
          value: DashboardNumber(value: Double(trades.count), style: .count)
        ),
        DashboardReportRow(
          title: L10n.text("Mit Gewinn"),
          value: DashboardNumber(
            value: counted == trades.count ? Double(gains) : nil, style: .count)),
        DashboardReportRow(
          title: L10n.text("Ohne Gewinn"),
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

  private func securityReport(
    _ widget: DashboardWidget, kind: DashboardWidgetKind, interval: DashboardInterval
  ) -> DashboardReportResult {
    let selection = widget.configuration["DATA_SERIES"].flatMap(DashboardDataSeriesKind.parse)
    let security = selection.flatMap { match in document.securities.first { $0.id == match.value } }
    guard let security else {
      return DashboardReportResult(report: .unavailable(L10n.text("Wähle ein Wertpapier.")))
    }
    let quotes = mergedQuotes(security)
    let latest = quotes.last(where: { $0.date <= interval.end }) ?? quotes.first
    guard let latest, let value = Double(latest.value) else {
      return DashboardReportResult(
        report: .unavailable(L10n.text("Für dieses Wertpapier fehlen Kurse.")))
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

  private func earningsList(
    _ widget: DashboardWidget, scope: DashboardScope, interval: DashboardInterval
  ) -> DashboardReportResult {
    guard let accounts = earningsAccounts(for: scope) else {
      return DashboardReportResult(
        report: .unavailable(L10n.text("Diese Ertragsdatenreihe wird noch nicht ausgewertet.")))
    }
    let names = ledgerNames(document)
    let types = earningTypes(widget)
    let gross = widget.configuration["NET_GROSS"] == "GROSS"
    let rows = document.transactions.filter { row in
      let day = String(row.date.prefix(10))
      return row.ownerType == "account" && accounts.contains(row.ownerId)
        && types.contains(row.type) && day > interval.start && day <= interval.end
    }.sorted { $0.date > $1.date }
    var warnings: [String] = []
    var rowsByMonth: [String: [DashboardReportRow]] = [:]
    var sums: [String: Decimal] = [:]
    var unknown: Set<String> = []
    var monthsWithHiddenRows: Set<String> = []
    for row in rows {
      let day = String(row.date.prefix(10))
      let month = String(day.prefix(7))
      let subject =
        row.securityId.flatMap { names[$0] } ?? names[row.ownerId] ?? bookingLabel(row.type)
      let debit = row.type == "INTEREST_CHARGE"
      let converted: Decimal?
      if let net = WorkbenchFormat.decimal(row.amount) {
        if let charges = gross ? transactionDeductions(row) : 0 {
          let raw = gross ? net + (debit ? -charges : charges) : net
          converted = convertedMoney(debit ? -raw : raw, currency: row.currency, day: day)
        } else {
          converted = nil
          warnings.append(
            L10n.text(
              "Gebühren- oder Steuereinheiten für %@ am %@ sind nicht in der Buchungswährung bewertbar.",
              subject, day)
          )
        }
      } else {
        converted = nil
      }
      if let converted {
        sums[month, default: 0] += converted
      } else {
        unknown.insert(month)
        warnings.append(
          L10n.text("Buchungswert in %@ am %@ ist nicht bewertbar.", row.currency, day))
      }
      if row.securityId.map(hiddenSecurities.contains) == true {
        monthsWithHiddenRows.insert(month)
        continue
      }
      rowsByMonth[month, default: []].append(
        DashboardReportRow(
          title: "\(WorkbenchFormat.dayLabel(row.date)) · \(subject)",
          value: DashboardNumber(
            value: converted.map { NSDecimalNumber(decimal: $0).doubleValue },
            style: .currency(document.baseCurrency))))
    }
    let months = Set(sums.keys).union(unknown).sorted(by: >).map { month in
      DashboardEarningsMonth(
        month: month,
        total: unknown.contains(month)
          ? nil : NSDecimalNumber(decimal: sums[month] ?? 0).doubleValue,
        rows: rowsByMonth[month] ?? [], hasHiddenRows: monthsWithHiddenRows.contains(month))
    }
    let total =
      unknown.isEmpty ? NSDecimalNumber(decimal: sums.values.reduce(0, +)).doubleValue : nil
    return DashboardReportResult(
      report: .earnings(
        months, currency: document.baseCurrency, total: total,
        layout: widget.configuration["LAYOUT"] ?? "EXPAND_CURRENT_MONTH",
        currentMonth: String(WorkbenchFormat.iso(Date.now).prefix(7))), warnings: warnings)
  }

  func convertedMoney(_ value: Decimal, currency: String, day: String) -> Decimal? {
    if value == 0 || currency == document.baseCurrency { return value }
    guard let raw = try? exchange?.rate(from: currency, to: document.baseCurrency, date: day),
      let rate = WorkbenchFormat.decimal(raw)
    else { return nil }
    return dashboardCent(value * rate)
  }

  func configuredScope(_ widget: DashboardWidget) -> DashboardScope? {
    let filter = WorkbenchFormat.trimmed(widget.configuration["CLIENT_FILTER"] ?? "")
    if !filter.isEmpty { return defaultFilter(filter) }
    return resolvedSeries(widget.configuration["DATA_SERIES"])
  }

  private func checkMembership(_ scope: DashboardScope) throws {
    switch scope {
    case .account(let id) where !visibleAccounts.contains(id):
      throw ViewInputError(
        L10n.text("Das Konto der Datenreihe liegt außerhalb des Berichtsbereichs oder fehlt."))
    case .portfolio(let id, let includeAccount):
      guard visiblePortfolios.contains(id) else {
        throw ViewInputError(
          L10n.text("Das Depot der Datenreihe liegt außerhalb des Berichtsbereichs oder fehlt."))
      }
      if includeAccount, let account = referenceAccounts[id], !visibleAccounts.contains(account) {
        throw ViewInputError(
          L10n.text(
            "Das Verrechnungskonto der Datenreihe liegt außerhalb des Berichtsbereichs oder fehlt.")
        )
      }
    default: break
    }
  }

  func resolvedSeries(_ id: String?) -> DashboardScope? {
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
          L10n.text("Für die Vermögensverteilung wird ein Konto oder Depot benötigt.")))
    }
    var values: [String: (String, Decimal)] = [:]
    var warnings = snapshot.warnings
    for row in overview.balances {
      guard let balance = WorkbenchFormat.decimal(row.balance), balance > 0 else { continue }
      if let value = convertedMoney(balance, currency: row.currency, day: interval.end) {
        values[row.accountId] = (row.name, value)
      } else {
        warnings.append(L10n.text("%@: Der Wechselkurs fehlt.", row.name))
      }
    }
    for holding in overview.holdings
    where !hiddenSecurities.contains(holding.securityId)
      && holding.portfolioId.map(hiddenPortfolios.contains) != true {
      guard let balance = WorkbenchFormat.decimal(holding.value), balance > 0 else { continue }
      if let value = convertedMoney(balance, currency: holding.currency, day: interval.end) {
        values[holding.securityId] = (holding.name, (values[holding.securityId]?.1 ?? 0) + value)
      } else {
        warnings.append(L10n.text("%@: Der Wechselkurs fehlt.", holding.name))
      }
    }
    let slices = values.map { id, value in
      DashboardSlice(id: id, name: value.0, value: NSDecimalNumber(decimal: value.1).doubleValue)
    }.sorted { $0.value > $1.value }
    return DashboardReportResult(
      report: .pie(slices, currency: overview.baseCurrency), warnings: warnings)
  }

  private func topReturnReport(
    _ widget: DashboardWidget, scope: DashboardScope, interval: DashboardInterval
  ) throws -> DashboardReportResult {
    guard let options = scope.options(interval, costMethod: costMethod), options.accountId == nil
    else {
      return DashboardReportResult(
        report: .unavailable(
          L10n.text("Für diese Auswahl werden keine Wertpapierrenditen berechnet.")))
    }
    let records = try calculateSecurityPerformance(document, options: options)
    let count = dashboardContributorCount(widget)
    let visible = records.filter { !hiddenSecurities.contains($0.securityId) }
    let rows = visible.filter { $0.twr != nil }
      .sorted { ($0.twr ?? 0) > ($1.twr ?? 0) }.prefix(count)
    return DashboardReportResult(
      report: .rows(
        rows.map { item in
          DashboardReportRow(
            title: item.name, value: DashboardNumber(value: item.twr, style: .percentage))
        }), warnings: visible.flatMap { $0.warnings })
  }

  private func fireReport(
    _ widget: DashboardWidget, series: DashboardScopeSnapshot, interval: DashboardInterval
  ) -> DashboardReportResult {
    let endValue =
      series.overview?.totalValue.flatMap(Double.init)
      ?? series.security?.endValue.flatMap(Double.init)
    let target = widget.configuration["FIRE_NUMBER"].flatMap(Double.init).map { $0 / 100 }
    let savings = widget.configuration["FIRE_MONTHLY_SAVINGS"].flatMap(Double.init).map { $0 / 100 }
    let returns = widget.configuration["FIRE_RETURNS"].flatMap(Double.init)
    let years = endValue.flatMap { value in
      target.flatMap { target in
        savings.flatMap { savings in
          returns.map {
            fireYears(current: value, target: target, savings: savings, annualReturn: $0)
          }
        }
      }
    }
    let date: String? = years.flatMap { years in
      guard years > 0, years < 50 - 0.01 / 12,
        let base = WorkbenchFormat.day(interval.end),
        let goal = WorkbenchFormat.calendar.date(
          byAdding: .day, value: Int((years * 365.25).rounded()), to: base)
      else { return nil }
      return WorkbenchFormat.dayLabel(WorkbenchFormat.iso(goal))
    }
    let detail =
      date
      ?? (years.map { $0 >= 50 ? L10n.text("Zieldatum außerhalb des 50-Jahres-Horizonts") : nil }
        ?? nil)
    return DashboardReportResult(
      report: .rows([
        DashboardReportRow(
          title: L10n.text("Aktuelles Vermögen"),
          value: DashboardNumber(value: endValue, style: .currency(series.currency))),
        DashboardReportRow(
          title: L10n.text("Zielvermögen"),
          value: DashboardNumber(value: target, style: .currency(series.currency))),
        DashboardReportRow(
          title: L10n.text("Monatliche Sparrate"),
          value: DashboardNumber(value: savings, style: .currency(series.currency))),
        DashboardReportRow(
          title: L10n.text("Angenommene Jahresrendite"),
          value: DashboardNumber(value: returns.map { $0 * 100 }, style: .percentage)),
        DashboardReportRow(
          title: L10n.text("Rechnerisch bis zum Ziel"),
          value: DashboardNumber(value: years, style: .years, detail: detail)),
      ]), warnings: series.warnings)
  }

  private mutating func ratioReport(
    _ widget: DashboardWidget, scope: DashboardScope, interval: DashboardInterval
  ) throws -> DashboardReportResult {
    guard let other = resolvedSeries(widget.configuration["SECONDARY_DATA_SERIES"]) else {
      return DashboardReportResult(
        report: .unavailable(L10n.text("Die Vergleichsdatenreihe wird noch nicht ausgewertet.")))
    }
    let end = DashboardInterval(start: interval.end, end: interval.end)
    let numerator = try snapshot(scope, interval: end)
    let denominator = try snapshot(other, interval: end)
    let lhs =
      numerator.overview?.totalValue.flatMap(Double.init)
      ?? numerator.security?.endValue.flatMap(Double.init)
    let rhs =
      denominator.overview?.totalValue.flatMap(Double.init)
      ?? denominator.security?.endValue.flatMap(Double.init)
    let result = lhs.flatMap { value in rhs.flatMap { $0 != 0 ? value / $0 * 100 : nil } }
    return DashboardReportResult(
      report: .number(DashboardNumber(value: result, style: .percentage)),
      warnings: numerator.warnings + denominator.warnings)
  }

  private func exchangeRateReport(_ widget: DashboardWidget, interval: DashboardInterval) throws
    -> DashboardReportResult
  {
    let pair = widget.configuration["EXCHANGE_RATE_SERIES"] ?? "EUR/USD"
    let parts = pair.split(separator: "/").map(String.init)
    guard parts.count == 2, parts.allSatisfy({ $0.count == 3 }) else {
      throw ViewInputError(L10n.text("Das Währungspaar ist ungültig."))
    }
    let raw = try exchangeRate(document, from: parts[0], to: parts[1], date: interval.end)
    let warnings = raw == nil ? [L10n.text("Für %@ fehlt zum Stichtag ein Wechselkurs.", pair)] : []
    return DashboardReportResult(
      report: .number(DashboardNumber(value: raw.flatMap(Double.init), style: .rate, detail: pair)),
      warnings: warnings)
  }

  func scopeName(_ scope: DashboardScope) -> String {
    switch scope {
    case .client: "Portfolio"
    case .portfolio(let id, let include):
      (document.portfolios.first { $0.id == id }?.name ?? L10n.text("Depot"))
        + (include ? L10n.text(" + Konto") : "")
    case .account(let id): document.accounts.first { $0.id == id }?.name ?? L10n.text("Konto")
    case .security(let id), .benchmark(let id):
      document.securities.first { $0.id == id }?.name ?? L10n.text("Wertpapier")
    }
  }

  private func activityReport(
    _ widget: DashboardWidget, scope: DashboardScope, interval: DashboardInterval
  ) -> DashboardReportResult {
    guard let options = scope.options(interval, costMethod: costMethod), options.accountId == nil
    else {
      return DashboardReportResult(
        report: .unavailable(
          L10n.text("Die Handelsaktivität wird für diese Auswahl noch nicht berechnet.")))
    }
    let aggregation = widget.configuration["AGGREGATION"] ?? "COUNT"
    let yearly = aggregation.hasSuffix("_BY_YEAR")
    let asSum = aggregation.hasPrefix("SUM")
    let types: [String] =
      switch widget.configuration["TRANSACTION_FILTER"] {
      case "BUYS_ONLY": ["BUY"]
      case "SELLS_ONLY": ["SELL"]
      case "ALL_INBOUND": ["BUY", "DELIVERY_INBOUND"]
      case "ALL_OUTBOUND": ["SELL", "DELIVERY_OUTBOUND"]
      default: ["BUY", "DELIVERY_INBOUND", "SELL", "DELIVERY_OUTBOUND"]
      }
    var warnings: [String] = []
    let chartSeries = types.enumerated().map { position, type in
      let rows = document.transactions.filter { row in
        row.ownerType == "portfolio" && row.type == type
          && (options.portfolioId == nil || row.ownerId == options.portfolioId)
          && String(row.date.prefix(10)) > interval.start
          && String(row.date.prefix(10)) <= interval.end
      }
      let values = rows.compactMap { row -> (String, Double)? in
        let day = String(row.date.prefix(10))
        if !asSum { return (day, 1) }
        guard let amount = WorkbenchFormat.decimal(row.amount),
          let converted = convertedMoney(amount, currency: row.currency, day: day)
        else {
          warnings.append(
            L10n.text(
              "Der Wechselkurs %@/%@ am %@ fehlt.", row.currency, document.baseCurrency, day))
          return nil
        }
        return (day, NSDecimalNumber(decimal: converted).doubleValue)
      }
      let periods = sumPeriods(values, period: yearly ? .year : .month)
      let points = periods.compactMap { point in
        WorkbenchFormat.day(point.date).map {
          DashboardChartOutput.Point(id: point.label, date: $0, value: point.value)
        }
      }
      return DashboardChartOutput.Series(
        id: type, label: bookingLabel(type), points: points,
        color: [0x267b68, 0x71ad9a, 0xc38441, 0xd5a46f][position], width: 1.5,
        bar: true)
    }
    if asSum && !warnings.isEmpty {
      return DashboardReportResult(
        report: .unavailable(
          L10n.text("Einige Handelsbeträge sind für dieses Diagramm nicht bewertbar.")),
        warnings: warnings)
    }
    return DashboardReportResult(
      report: .chart(
        DashboardChartOutput(series: chartSeries, warnings: warnings, usesCountValues: !asSum),
        isReturn: false)
    )
  }

  private func eventsReport(
    _ widget: DashboardWidget, kind: DashboardWidgetKind, interval: DashboardInterval
  ) -> DashboardReportResult {
    let types = Set(
      (widget.configuration["EVENT_TYPE"] ?? "").split(separator: ",").map(String.init))
    let descending = widget.configuration["SORT_DIRECTION"] == "DESCENDING"
    var events: [(security: Security, event: SecurityEvent)] = []
    for security in document.securities where !hiddenSecurities.contains(security.id) {
      for event in security.events ?? []
      where event.date > interval.start && event.date <= interval.end {
        if kind == .dividendEvents && event.type != "DIVIDEND_PAYMENT" { continue }
        if !types.isEmpty && !types.contains(event.type) { continue }
        events.append((security, event))
      }
    }
    events.sort { descending ? $0.event.date > $1.event.date : $0.event.date < $1.event.date }
    let rows = events.prefix(100)
    return DashboardReportResult(
      report: .rows(
        rows.map { security, event in
          DashboardReportRow(
            title: "\(WorkbenchFormat.dayLabel(event.date)) · \(security.name)",
            value: DashboardNumber(
              value: event.amount.flatMap(Double.init),
              style: .quote(event.currency ?? security.currency),
              detail: event.details ?? event.type))
        }))
  }

}

private enum DashboardBucket { case month, quarter, year }

func annualized(_ value: Double?, from: String, to: String) -> Double? {
  guard let value, let first = WorkbenchFormat.day(from), let last = WorkbenchFormat.day(to),
    let days = WorkbenchFormat.calendar.dateComponents([.day], from: first, to: last).day, days > 0,
    value >= -100
  else { return nil }
  let result = (pow(1 + value / 100, 365 / Double(days)) - 1) * 100
  return result.isFinite ? result : nil
}

func currentDrawdown(_ timeline: [TimelinePoint]) -> Double? {
  let returns = timeline.compactMap(\.returnPercent)
  guard let peak = returns.max(), let current = returns.last else { return nil }
  return peak > 0 ? (current - peak) / (1 + peak / 100) : 0
}

private func drawdownChart(_ timeline: [TimelinePoint]) -> DashboardChartOutput {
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

private func sumPeriods(_ points: [(String, Double)], period: DashboardBucket)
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

private func periodChart(_ periods: [DashboardPeriodPoint], title: String) -> DashboardChartOutput {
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

func attributionRows(_ attribution: PerformanceAttribution) -> [DashboardReportRow] {
  [
    (L10n.text("Anfangswert"), attribution.startValue),
    (L10n.text("Endwert"), attribution.endValue),
    (L10n.text("Nettozuflüsse"), attribution.netExternalFlows),
    (L10n.text("Bruttoerträge"), attribution.earningsGross),
    (L10n.text("Gebühren"), attribution.fees), (L10n.text("Steuern"), attribution.taxes),
    (L10n.text("Realisierte Kursgewinne"), attribution.realizedGain),
    (L10n.text("Unrealisierte Kursgewinne"), attribution.unrealizedGain),
    (L10n.text("Währungseffekt"), attribution.currencyGain),
  ].map { title, value in
    DashboardReportRow(
      title: title,
      value: DashboardNumber(
        value: value.flatMap(Double.init), style: .currency(attribution.currency)))
  }
}

func portfolioCostRate(_ report: PerformanceAttribution, tax: Bool) -> DashboardNumber {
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

func fireYears(current: Double, target: Double, savings: Double, annualReturn: Double) -> Double {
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
