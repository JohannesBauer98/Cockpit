import ReferenceCases
@testable import VermoegenApp
import Foundation
import PortfolioCore
import PortfolioIO

private struct YearlyHeatmapGolden: Decodable {
  struct Sample: Decodable {
    struct Row: Decodable {
      let label: String
      let values: [Double]
    }
    let id: String
    let input: String
    let fromDate: String
    let endDate: String
    let scope: String
    let wire: String?
    let layout: String?
    let seriesIds: [String]
    let rows: [Row]
  }
  let cases: [Sample]
}

@MainActor
func checkDashboardYearlyHeatmap() throws {
  typealias Config = DashboardYearlyHeatmapConfiguration
  
  let golden = try JSONDecoder().decode(
    YearlyHeatmapGolden.self,
    from: Data(
      contentsOf: ReferenceCase(id: "dashboards/dashboard-yearly-heatmap").file("oracle/dashboard-yearly-heatmap")))
  let kind = DashboardWidgetKind.yearlyReturnHeatmap
  for sample in golden.cases {
    let document = try parsePortfolioXML(
      String(contentsOf: ReferenceCase.resolve(sample.input), encoding: .utf8)
    )
    let scope: PortfolioReportScope
    if sample.scope == "weighted" {
      let account = document.accounts[0].id
      let portfolio = document.portfolios[0].id
      scope = .group(
        PortfolioGroup(
          id: "heatmap", name: "Gewichteter Bestand", portfolioIds: [portfolio],
          accountIds: [account], weights: [portfolio: 5000, account: 7500]))
    } else {
      scope = .client
    }
    let materialized = try materializePortfolioReport(document, scope: scope)
    var cache = DashboardReportCache(
      document: materialized, costMethod: "fifo", original: document, reportScope: scope)
    var widget = DashboardWidget(type: kind.rawValue)
    widget.configuration[Config.seriesKey] = sample.wire
    widget.configuration[Config.layoutKey] = sample.layout
    let result = cache.evaluate(
      widget, kind: kind, interval: .init(start: sample.fromDate, end: sample.endDate))
    guard case .yearlyHeatmap(let matrix) = result.report else {
      throw CheckFailure(
        description: "Jahres-Heatmap muss echte Berichtsdaten liefern: \(sample.id)")
    }
    let expectedColumns = sample.seriesIds + (sample.layout == nil ? [] : ["geom"])
    try require(matrix.columns.map(\.id) == expectedColumns, "Originalreihenfolge: \(sample.id)")
    let expectedRows = sample.rows.map {
      $0.label == "Σ" ? "sum" : $0.label == "s" ? "sd" : $0.label
    }
    try require(matrix.rows.map(\.id) == expectedRows, "Original calendar and additions for \(sample.id)")
    for (row, expected) in zip(matrix.rows, sample.rows) {
      try require(
        row.values.count == expected.values.count, "Spaltenanzahl: \(sample.id)/\(row.id)")
      for (index, values) in zip(row.values, expected.values).enumerated() {
        if sample.id == "benchmark-no-history" {
          try require(
            values.1 == 0 && values.0 == nil && !result.warnings.isEmpty,
            "A benchmark with unavailable prices remains blank and shows an explanation")
          continue
        }
        try require(
          approximate(values.0, values.1 * 100),
          "\(sample.id)/\(row.id)/\(expectedColumns[index]): \(String(describing: values.0)) vs. \(values.1 * 100)"
        )
      }
    }
  }

  var document = try parsePortfolioXML(
    String(contentsOf: ReferenceCase(id: "payments/payments-charges").file("input/payments-charges"), encoding: .utf8)
  )
  let account = document.accounts[0]
  let portfolio = document.portfolios[0]
  let clientRaw = "Client-totals;#123456;DOT;true;4;false;#654321"
  var widget = DashboardWidget(
    type: kind.rawValue, configuration: [Config.seriesKey: clientRaw, "CUSTOM": "unverändert"])
  Config.add("Account" + account.id, to: &widget, document: document)
  Config.move(1, offset: -1, in: &widget, document: document)
  Config.set(.standardDeviation, enabled: true, in: &widget)
  Config.set(.sum, enabled: true, in: &widget)
  widget.configuration[Config.schemaKey] = Config.ColorSchema.blueGrayOrange.rawValue
  let saved = widget.configuration
  let ordered = Config.series(saved[Config.seriesKey])
  try require(
    ordered.map(\.id) == ["Account" + account.id, "Client-totals"] && ordered[1].raw == clientRaw,
    "Editing a series preserves its original style")
  try require(
    saved[Config.layoutKey] == "SUM,STANDARD_DEVIATION", "Additional columns retain the original enum order")
  document.dashboards = [
    Dashboard(id: UUID().uuidString, name: "Kalenderjahre", columns: [.init(widgets: [widget])])
  ]
  let xml = try exportPortfolioXML(document)
  let roundTrip = try parsePortfolioXML(xml)
  guard let restored = roundTrip.dashboards.first?.columns.first?.widgets.first else {
    throw CheckFailure(description: "Heatmap-Widget ging im XML-Rundlauf verloren")
  }
  try require(
    restored.configuration == saved, "XML preserves series, additional columns, color scheme, and unrelated options")
  var repeated = widget
  repeated.configuration[Config.seriesKey] = clientRaw + "," + clientRaw
  let repeatedBefore = repeated
  Config.remove(1, from: &repeated, document: document)
  try require(
    repeated == repeatedBefore, "Imported duplicate series remain protected in the editor")
  var unknown = widget
  unknown.configuration[Config.seriesKey] = clientRaw + ",[custom]nicht-unterstützt"
  unknown.configuration[Config.layoutKey] = "SUM,UNKNOWN,GEOMETRIC_MEAN"
  let before = unknown
  Config.remove(1, from: &unknown, document: document)
  Config.set(.standardDeviation, enabled: true, in: &unknown)
  try require(
    unknown == before,
    "Unknown series and additions are protected against lossy edits")

  let scope = PortfolioReportScope.account(account.id)
  var scoped = DashboardReportCache(
    document: try materializePortfolioReport(document, scope: scope), costMethod: "fifo",
    original: document, reportScope: scope)
  let result = scoped.evaluate(
    .init(
      type: kind.rawValue,
      configuration: [
        Config.seriesKey: "Portfolio" + portfolio.id + ",Account" + account.id,
        Config.layoutKey: "SUM,GEOMETRIC_MEAN",
        Config.schemaKey: Config.ColorSchema.blueGrayOrange.rawValue,
      ]),
    kind: kind, interval: .init(start: "2024-12-31", end: "2025-06-15"))
  guard case .yearlyHeatmap(let matrix) = result.report, let year = matrix.rows.first else {
    throw CheckFailure(description: "Missing partial result for the limited reporting scope")
  }
  try require(
    year.values[0] == nil && year.values[1] != nil && year.values[2] == nil,
    "An excluded portfolio series stays blank in the geometric mean")
  try require(
    matrix.columns[0].title.contains(portfolio.name) && !result.warnings.isEmpty,
    "A scoped series keeps its name and explains missing values")
  try require(matrix.schema == .blueGrayOrange, "Farbschema gelangt bis zum Renderer")
  try require(
    Config.ColorSchema.blueGrayOrange.rgb(-7, background: 0xffffff) == 0xb36e3a
      && Config.ColorSchema.blueGrayOrange.rgb(0, background: 0xffffff) == 0xdddddd
      && Config.ColorSchema.blueGrayOrange.rgb(7, background: 0xffffff) == 0x2a6999,
    "Blue, gray, and orange use the original anchors and a ±7 percentage point range")

  typealias Schema = Config.ColorSchema
  try require(
    Schema.usesDarkText(on: Schema.greenWhiteRed.rgb(-10, background: 0xffffff)),
    "Black has higher contrast than white on saturated red")
  try require(
    Schema.usesDarkText(on: Schema.greenYellowRed.rgb(-10, background: 0x292929)),
    "The default red also uses dark text")
  try require(
    Schema.usesDarkText(on: 0xffffff) && !Schema.usesDarkText(on: 0x000000),
    "White and black surfaces use contrasting text colors")
  try require(
    !Schema.usesDarkText(on: 0x757575) && Schema.usesDarkText(on: 0x767676),
    "Grays at the sRGB contrast threshold switch between white and black")

  document.securities[0].currency = "USD"
  document.exchangeRates = []
  var missingFX = DashboardReportCache(document: document, costMethod: "fifo")
  let noRate = missingFX.evaluate(
    .init(
      type: kind.rawValue,
      configuration: [
        Config.seriesKey: "Client-totals,Account" + account.id,
        Config.layoutKey: "SUM,STANDARD_DEVIATION,GEOMETRIC_MEAN",
      ]),
    kind: kind, interval: .init(start: "2024-12-31", end: "2025-06-15"))
  guard case .yearlyHeatmap(let fxMatrix) = noRate.report else {
    throw CheckFailure(description: "A missing exchange rate must leave the heatmap visible")
  }
  try require(
    fxMatrix.rows.allSatisfy { $0.values[0] == nil && $0.values[1] != nil && $0.values[2] == nil },
    "A missing exchange rate leaves the total, dispersion, and mean blank")
  try require(
    noRate.warnings.contains {
      $0.contains("USD") || $0.localizedCaseInsensitiveContains("Wechselkurs")
    },
    "Missing currency data has an explanation")
}
