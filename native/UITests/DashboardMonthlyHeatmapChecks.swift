import ReferenceCases
@testable import VermoegenApp
import Foundation
import PortfolioCore
import PortfolioIO

private struct MonthlyHeatmapGolden: Decodable {
  struct Sample: Decodable {
    struct Row: Decodable {
      let label: String
      let values: [Double?]
    }
    let id: String
    let input: String
    let fromDate: String
    let endDate: String
    let periodCode: String
    let scope: String
    let primary: String?
    let baseline: String?
    let method: String?
    let layout: String?
    let headers: [String]
    let rows: [Row]
  }
  let cases: [Sample]
}

@MainActor
func checkDashboardMonthlyHeatmap() throws {
  typealias Config = DashboardMonthlyHeatmapConfiguration
  typealias Shared = DashboardYearlyHeatmapConfiguration
  
  let golden = try JSONDecoder().decode(
    MonthlyHeatmapGolden.self,
    from: Data(
      contentsOf: ReferenceCase(id: "dashboards/dashboard-monthly-heatmap").file("oracle/dashboard-monthly-heatmap")))
  let kind = DashboardWidgetKind.monthlyReturnHeatmap
  for sample in golden.cases {
    let document = try parsePortfolioXML(
      String(contentsOf: ReferenceCase.resolve(sample.input), encoding: .utf8))
    let scope: PortfolioReportScope
    if sample.scope == "weighted" {
      let accountIds = Array(document.accounts.prefix(2)).map(\.id)
      scope = .group(
        PortfolioGroup(
          id: "heatmap", name: "Gewichteter Bestand", portfolioIds: [], accountIds: accountIds,
          weights: [accountIds[0]: 5000, accountIds[1]: 7500]))
    } else {
      scope = .client
    }
    var cache = DashboardReportCache(
      document: try materializePortfolioReport(document, scope: scope), costMethod: "fifo",
      original: document, reportScope: scope)
    var widget = DashboardWidget(type: kind.rawValue)
    widget.configuration[Config.primaryKey] = sample.primary
    widget.configuration[Config.baselineKey] = sample.baseline
    widget.configuration[Config.operatorKey] = sample.method
    widget.configuration[Shared.layoutKey] = sample.layout
    widget.configuration["REPORTING_PERIOD"] = sample.periodCode
    guard let interval = DashboardInterval.parse(sample.periodCode, relativeTo: Date.now) else {
      throw CheckFailure(
        description: "Could not read the original reporting period for \(sample.id)")
    }
    try require(
      interval == .init(start: sample.fromDate, end: sample.endDate),
      "The imported interval keeps its original bounds for \(sample.id)")
    let result = cache.evaluate(widget, kind: kind, interval: interval)
    guard case .monthlyHeatmap(let matrix) = result.report else {
      throw CheckFailure(description: "Monats-Heatmap muss Berichtsdaten liefern: \(sample.id)")
    }
    let expectedColumns = sample.headers.enumerated().map { index, title in
      title == "Σ" ? "sum" : title == "s" ? "sd" : String(index + 1)
    }
    try require(
      matrix.columns.map(\.id) == expectedColumns, "Monthly columns and additions for \(sample.id)")
    let expectedRows = sample.rows.map { $0.label == "x̄ geom" ? "geom" : $0.label }
    try require(
      matrix.rows.map(\.id) == expectedRows, "Original years and average row for \(sample.id)")
    for (row, expected) in zip(matrix.rows, sample.rows) {
      try require(row.cells.count == expected.values.count, "Spaltenanzahl: \(sample.id)/\(row.id)")
      for (index, cells) in zip(row.cells, expected.values).enumerated() {
        let matches =
          cells.1.map { approximate(cells.0.number, $0 * 100) } ?? (cells.0 == .outsidePeriod)
        try require(
          matches,
          "\(sample.id)/\(row.id)/\(expectedColumns[index]): \(cells.0) vs. \(String(describing: cells.1))"
        )
      }
    }
  }

  var document = try parsePortfolioXML(
    String(
      contentsOf: ReferenceCase(id: "dashboards/dashboard-monthly-heatmap").file("input/dashboard-monthly-heatmap"), encoding: .utf8))
  let active = "Account" + document.accounts[0].id
  let reference = "Account" + document.accounts[1].id
  var widget = DashboardWidget(
    type: kind.rawValue,
    configuration: [
      Config.primaryKey: active, Config.baselineKey: reference,
      Config.operatorKey: Config.Operator.relative.rawValue,
      Shared.schemaKey: Shared.ColorSchema.blueGrayOrange.rawValue,
      "REPORTING_PERIOD": "F2024-02-29_2024-08-06", "HEIGHT": "NORMAL",
    ])
  Shared.set(.sum, enabled: true, in: &widget)
  Shared.set(.geometricMean, enabled: true, in: &widget)
  document.dashboards = [
    Dashboard(id: UUID().uuidString, name: "Monatsrenditen", columns: [.init(widgets: [widget])])
  ]
  let parsed = try parsePortfolioXML(exportPortfolioXML(document))
  guard let stored = parsed.dashboards.first?.columns.first?.widgets.first,
    let interval = stored.configuration["REPORTING_PERIOD"].flatMap({
      DashboardInterval.parse($0, relativeTo: Date(timeIntervalSince1970: 1_740_787_200))
    })
  else {
    throw CheckFailure(description: "An XML round trip lost the widget and reporting period")
  }
  try require(
    stored.configuration == widget.configuration,
    "An XML round trip preserves the selection and original serialized values")
  var cache = DashboardReportCache(document: parsed, costMethod: "fifo")
  let restored = cache.evaluate(stored, kind: kind, interval: interval)
  guard case .monthlyHeatmap(let matrix) = restored.report, let row = matrix.rows.first else {
    throw CheckFailure(description: "Imported monthly options must remain usable")
  }
  try require(
    matrix.schema == .blueGrayOrange && row.cells[4] == .outsidePeriod
      && approximate(row.cells[5].number, ((1.1 / 1.05) - 1) * 100),
    "The XML reporting period determines the relative monthly return and color scheme")
  try require(
    matrix.seriesDescription.contains(document.accounts[0].name)
      && matrix.seriesDescription.contains(document.accounts[1].name),
    "The view shows the primary and comparison series")

  let scope = PortfolioReportScope.account(document.accounts[0].id)
  var scoped = DashboardReportCache(
    document: try materializePortfolioReport(document, scope: scope), costMethod: "fifo",
    original: document, reportScope: scope)
  let excluded = scoped.evaluate(widget, kind: kind, interval: interval)
  guard case .monthlyHeatmap(let scopeMatrix) = excluded.report,
    let scopedRow = scopeMatrix.rows.first
  else {
    throw CheckFailure(
      description: "An unselected comparison series must leave the valid monthly row visible")
  }
  try require(
    scopedRow.cells[4] == .outsidePeriod && scopedRow.cells[5] == .unavailable
      && excluded.warnings.contains { $0.contains("Berichtsbereich") },
    "An excluded comparison leaves relative return blank")
  var unknown = widget
  unknown.configuration[Config.baselineKey] = "Client-PreTax-totals"
  unknown.configuration[Config.operatorKey] = "RELATIVE,UNBEKANNT"
  let imported = cache.evaluate(unknown, kind: kind, interval: interval)
  guard case .monthlyHeatmap(let unknownMatrix) = imported.report else {
    throw CheckFailure(
      description: "An unsupported comparison series must keep relative return unavailable")
  }
  try require(
    unknownMatrix.rows.first?.cells[5] == .unavailable && imported.warnings.count >= 2
      && !Config.calculation(unknown.configuration[Config.operatorKey]).valid,
    "Unsupported comparison series and calculation options remain marked")
  try require(
    Config.Operator.relative.apply(primary: 0, baseline: -100) == nil,
    "An unavailable comparison yields a finite relative result or no result")

  var foreign = document
  foreign.securities[0].currency = "USD"
  foreign.exchangeRates = []
  var missingFX = DashboardReportCache(document: foreign, costMethod: "fifo")
  var foreignWidget = widget
  foreignWidget.configuration[Config.baselineKey] = "[b]Security" + foreign.securities[0].id
  let fx = missingFX.evaluate(foreignWidget, kind: kind, interval: interval)
  guard case .monthlyHeatmap(let fxMatrix) = fx.report else {
    throw CheckFailure(
      description: "The monthly view must show the gap caused by missing benchmark FX")
  }
  try require(
    fxMatrix.rows.first?.cells[5] == .unavailable
      && fx.warnings.contains { $0.localizedCaseInsensitiveContains("Wechselkurs") },
    "Missing benchmark FX leaves the result blank with an explanation")
}
