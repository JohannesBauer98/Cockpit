import AppContracts
import Foundation
import PortfolioCore

extension DashboardReportCache {
  func periodicReport(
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
      return .heatmap(
        sumPeriods(changes, period: .month), style: .currency(series.currency))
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

  mutating func yearlyHeatmapReport(
    _ widget: DashboardWidget, interval: DashboardInterval
  ) throws -> DashboardReportResult {
    typealias Config = DashboardYearlyHeatmapConfiguration
    typealias Matrix = DashboardYearlyHeatmap
    guard let years = interval.calendarYears() else {
      return DashboardReportResult(
        report: .unavailable(L10n.text("The period cannot be divided into calendar years."))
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
      warnings.insert(L10n.text("An imported annual summary option is unknown."))
    }
    if let rawSchema, !rawSchema.isEmpty, Config.ColorSchema(rawValue: rawSchema) == nil {
      warnings.insert(
        L10n.text(
          "The imported colour scheme is unknown. The default colour scheme is used."))
    }
    var series: [(column: Matrix.Column, scope: DashboardScope?)] = []
    for entry in requested where !entry.id.isEmpty {
      let label = known[entry.id] ?? entry.id
      let scope = known[entry.id] == nil ? nil : resolvedSeries(entry.id)
      if scope == nil {
        warnings.insert(L10n.text("The data series “%@” could not be valued.", label))
      }
      series.append((.init(id: entry.id, title: label), scope))
    }
    if series.isEmpty {
      warnings.insert(L10n.text("The widget does not contain a readable data series."))
    }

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
      rows.append(.init(id: "sum", title: L10n.text("Total"), values: values))
    }
    if ornament.values.contains(.standardDeviation), !years.isEmpty {
      rows.append(
        .init(id: "sd", title: L10n.text("Standard Deviation"), values: standardDeviation))
    }
    var columns = series.map(\.column)
    if ornament.values.contains(.geometricMean) {
      columns.append(.init(id: "geom", title: L10n.text("Geometric Mean")))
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

  mutating func yearlyHeatmapValues(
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

  mutating func yearlyHeatmapValue(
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
        warnings.insert(L10n.text("%@ · Return is unavailable for one period.", label))
      }
      return nil
    } catch {
      try Task.checkCancellation()
      warnings.insert("\(label) · \(error.localizedDescription)")
      return nil
    }
  }

  package func hasScopeHistory(_ scope: DashboardScope, through end: String) -> Bool {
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


}
