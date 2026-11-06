import Foundation
import PortfolioCore

extension DashboardReportCache {
  mutating func monthlyHeatmapReport(
    _ widget: DashboardWidget, interval: DashboardInterval
  ) throws -> DashboardReportResult {
    typealias Config = DashboardMonthlyHeatmapConfiguration
    typealias Shared = DashboardYearlyHeatmapConfiguration
    guard interval.start <= interval.end, let period = interval.completeMonths() else {
      return .init(
        report: .unavailable(
          L10n.text("Der Zeitraum lässt sich nicht in Kalendermonate aufteilen.")))
    }
    guard let startDay = WorkbenchFormat.day(period.start),
      let endDay = WorkbenchFormat.day(period.end),
      let span = WorkbenchFormat.calendar.dateComponents([.day], from: startDay, to: endDay).day,
      (0...50_000).contains(span)
    else {
      return .init(
        report: .unavailable(L10n.text("Der Zeitraum ist für die Monatsberechnung zu lang.")))
    }
    let today = WorkbenchFormat.iso(Date.now)
    let end = min(period.end, today)
    let fallback = DashboardInterval(start: min(period.start, end), end: end)
    let primaryId = widget.configuration[Config.primaryKey]
    guard let primaryScope = resolvedSeries(primaryId) else {
      return .init(
        report: .unavailable(L10n.text("Die ausgewählte Datenreihe wird noch nicht ausgewertet.")))
    }
    let baselineId = widget.configuration[Config.baselineKey].flatMap { $0.isEmpty ? nil : $0 }
    let baselineScope = baselineId.flatMap(resolvedSeries)
    let labels = Dictionary(
      Shared.options(sourceDocument).map { ($0.id, $0.title) },
      uniquingKeysWith: { first, _ in first })
    let primaryLabel = labels[primaryId ?? "Client-totals"] ?? scopeName(primaryScope)
    let baselineLabel = baselineId.map { labels[$0] ?? $0 }
    var warnings: Set<String> = []
    let primary = try monthlyHeatmapIndex(
      scope: primaryScope, period: period, fallback: fallback, label: primaryLabel,
      warnings: &warnings)
    let baseline: DashboardMonthlyHeatmapIndex?
    if let baselineId {
      if let baselineScope {
        do {
          baseline = try monthlyHeatmapIndex(
            scope: baselineScope, period: period, fallback: fallback,
            label: baselineLabel ?? baselineId, warnings: &warnings)
        } catch {
          try Task.checkCancellation()
          warnings.insert(
            L10n.text(
              "Vergleichsreihe „%@“ · %@", baselineLabel ?? baselineId, error.localizedDescription))
          baseline = .init(points: [], fallback: fallback, knownZero: false)
        }
      } else {
        warnings.insert(
          L10n.text("Die importierte Vergleichsreihe „%@“ wird noch nicht ausgewertet.", baselineId)
        )
        baseline = .init(points: [], fallback: fallback, knownZero: false)
      }
    } else {
      baseline = nil
    }

    let layout = Shared.ornaments(widget.configuration[Shared.layoutKey])
    let calculation = Config.calculation(widget.configuration[Config.operatorKey])
    let rawSchema = widget.configuration[Shared.schemaKey]
    let schema = rawSchema.flatMap(Shared.ColorSchema.init(rawValue:)) ?? .greenYellowRed
    if !layout.valid { warnings.insert(L10n.text("Ein importierter Monatszusatz ist unbekannt.")) }
    if baseline != nil, !calculation.valid {
      warnings.insert(
        L10n.text(
          "Die importierte Vergleichsmethode bleibt unverändert. Angezeigt wird „%@“.",
          calculation.value.title)
      )
    }
    if let rawSchema, !rawSchema.isEmpty, Shared.ColorSchema(rawValue: rawSchema) == nil {
      warnings.insert(
        L10n.text(
          "Das importierte Farbschema ist unbekannt. Das Standardfarbschema wird verwendet."))
    }

    let first = baseline != nil && primary.isAvailable ? primary.firstHolding : primary.actual.start
    let actual = DashboardInterval(start: first, end: primary.actual.end)
    let description =
      baselineLabel.map {
        L10n.text("%@ · Vergleich mit %@ · %@", primaryLabel, $0, calculation.value.title)
      } ?? primaryLabel
    let matrix = buildMonthlyHeatmap(
      primary: primary, baseline: baseline, actual: actual, layout: layout.values,
      method: calculation.value, schema: schema, description: description)
    if matrix.rows.contains(where: { $0.cells.contains(.unavailable) }) && warnings.isEmpty {
      warnings.insert(
        L10n.text("Mindestens eine Rendite oder Vergleichskennzahl ist für den Zeitraum offen."))
    }
    return .init(report: .monthlyHeatmap(matrix), warnings: warnings.sorted())
  }

  private mutating func monthlyHeatmapIndex(
    scope: DashboardScope, period: DashboardInterval, fallback: DashboardInterval,
    label: String, warnings: inout Set<String>
  ) throws -> DashboardMonthlyHeatmapIndex {
    let snapshot = try snapshot(scope, interval: period)
    let points: [(date: String, value: Double, returnPercent: Double?)]
    if let benchmark = snapshot.benchmark {
      points = benchmark.timeline.map { ($0.date, $0.value, $0.returnPercent) }
    } else {
      points = snapshot.timeline.map { ($0.date, $0.value, $0.returnPercent) }
    }
    let knownZero = points.isEmpty && !hasScopeHistory(scope, through: fallback.end)
    if !knownZero {
      warnings.formUnion(snapshot.warnings.map { "\(label) · \($0)" })
    }
    return .init(points: points, fallback: fallback, knownZero: knownZero)
  }
}

private func buildMonthlyHeatmap(
  primary: DashboardMonthlyHeatmapIndex, baseline: DashboardMonthlyHeatmapIndex?,
  actual: DashboardInterval, layout: Set<DashboardYearlyHeatmapConfiguration.Ornament>,
  method: DashboardMonthlyHeatmapConfiguration.Operator,
  schema: DashboardYearlyHeatmapConfiguration.ColorSchema, description: String
) -> DashboardMonthlyHeatmap {
  typealias Matrix = DashboardMonthlyHeatmap
  let months = [
    "Jan", "Feb", L10n.text("Mär"), "Apr", L10n.text("Mai"), "Jun", "Jul", "Aug", "Sep",
    L10n.text("Okt"), "Nov", L10n.text("Dez"),
  ]
  var columns = months.enumerated().map { index, name in
    Matrix.Column(id: String(index + 1), title: name, help: name)
  }
  if layout.contains(.sum) {
    columns.append(.init(id: "sum", title: "Σ", help: L10n.text("Gesamtrendite")))
  }
  if layout.contains(.standardDeviation) {
    columns.append(
      .init(id: "sd", title: "s", help: L10n.text("Standardabweichung der Monatswerte")))
  }

  func value(_ period: DashboardInterval) -> Matrix.Cell {
    guard let result = primary.performance(period) else { return .unavailable }
    guard let baseline else { return .init(result) }
    let comparison = DashboardInterval(start: max(period.start, actual.start), end: period.end)
    guard let reference = baseline.performance(comparison) else { return .unavailable }
    return .init(method.apply(primary: result, baseline: reference))
  }

  var rows = actual.heatmapYears().map { year in
    var cells = (1...12).map { month -> Matrix.Cell in
      guard let period = DashboardInterval.heatmapMonth(year: year, month: month),
        actual.intersectsHeatmapPeriod(period)
      else { return .outsidePeriod }
      return value(period)
    }
    let deviation =
      layout.contains(.standardDeviation) ? monthlyHeatmapStandardDeviation(cells) : nil
    if layout.contains(.sum) { cells.append(value(.calendarYears(year, year))) }
    if let deviation { cells.append(deviation) }
    return Matrix.Row(id: String(year), title: String(year), cells: cells)
  }

  if layout.contains(.geometricMean) {
    let means = columns.indices.map { index in
      monthlyHeatmapGeometricMean(rows.map { $0.cells[index] })
    }
    rows.append(.init(id: "geom", title: "x̄ geom", cells: means))
  }
  return .init(columns: columns, rows: rows, seriesDescription: description, schema: schema)
}
