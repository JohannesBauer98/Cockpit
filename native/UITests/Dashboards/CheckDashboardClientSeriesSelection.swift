import ReferenceCases
@testable import VermoegenApp
import CoreGraphics
import CoreText
import Foundation
import PortfolioCore
import PortfolioIO
import PortfolioMarketData
import PortfolioPersistence

@MainActor func checkDashboardClientSeriesSelection() throws {
  struct OriginalSelection: Decodable {
    struct Widget: Decodable {
      let label: String
      let hasSelection: Bool
      let stored: String?
      let loaded: [String]
    }
    let options: [String]
    let widgets: [Widget]
  }
  let originalSelection = try JSONDecoder().decode(
    OriginalSelection.self,
    from: Data(contentsOf: ReferenceCase(id: "dashboards/dashboard-series-selection").file("oracle/dashboard-series-selection"))
  )
  let expectedNames = originalSelection.options
  let options = DashboardClientSeriesSelection.options
  let key = DashboardClientSeriesSelection.key
  let defaults: [DashboardClientSeries] = [.totals, .investedCapital, .delta]
  try require(
    expectedNames.count == 19 && options.map(\.configurationName) == expectedNames
      && Set(options.map(\.selectionLabel)).count == expectedNames.count,
    "The 19 chart options have unique labels and follow the original order")
  let interval = DashboardInterval(start: "2024-12-31", end: "2025-06-30")
  let source = try String(contentsOf: ReferenceCase(id: "dashboards/dashboard-reorder").file("input/dashboard-reorder"), encoding: .utf8)
  let chartSource = source
    .replacingOccurrences(of: "type=\"TOTAL_SUM\"", with: "type=\"CLIENT_DATA_SERIES_CHART\"")
    .replacingOccurrences(
      of: "<string>PERIOD</string><string>1Y</string>",
      with: "<string>REPORTING_PERIOD</string><string>L1Y0</string>")
  var document = try parsePortfolioXML(chartSource)
  let original = document.dashboards[0]
  let originalWidget = original.columns[0].widgets[0]
  let ledger = try parsePortfolioXML(
    String(contentsOf: ReferenceCase(id: "payments/payments-charges").file("input/payments-charges"), encoding: .utf8))
  var cache = DashboardReportCache(document: ledger, costMethod: "fifo")
  func rendered(_ widget: DashboardWidget) throws -> DashboardChartOutput {
    let result = cache.evaluate(widget, kind: .clientSeriesChart, interval: interval)
    if case .unavailable(let reason) = result.report { throw CheckFailure(description: reason) }
    guard case .chart(let chart, isReturn: false) = result.report else {
      throw CheckFailure(description: "The configured series is missing from the dashboard renderer")
    }
    return chart
  }
  var draft = original
  var chosen = originalWidget
  try require(
    originalWidget.sourcePath != nil
      && DashboardClientSeriesSelection(chosen.configuration[key]).editorSeries == defaults,
    "An imported widget without a selection starts with the three default series")
  for option in defaults {
    DashboardClientSeriesSelection.set(option, enabled: false, in: &chosen)
  }
  let empty = DashboardClientSeriesSelection(chosen.configuration[key])
  let emptyChart = try rendered(chosen)
  try require(
    empty.code == "" && empty.editorSeries.isEmpty
      && emptyChart.series.map(\.id) == defaults.map(\.rawValue),
    "Deselecting the last series saves an explicit empty selection and a fresh renderer uses the default")
  var emptyWidget = original.columns[0].widgets[1]
  for option in defaults {
    DashboardClientSeriesSelection.set(option, enabled: false, in: &emptyWidget)
  }
  for option in options.reversed() {
    DashboardClientSeriesSelection.set(option, enabled: true, in: &chosen)
  }
  try require(
    chosen.configuration[key] == expectedNames.joined(separator: ","),
    "Selections are stored in original EnumSet order regardless of click order")
  DashboardClientSeriesSelection.set(.dailyReturn, enabled: true, in: &chosen)
  let allChart = try rendered(chosen)
  try require(
    allChart.series.map(\.id) == options.map(\.rawValue)
      && allChart.series.map(\.label) == options.map(\.selectionLabel),
    "The renderer receives all stored options except daily return")
  for option in options where ![.dividends, .accumulatedDividends, .fees].contains(option) {
    DashboardClientSeriesSelection.set(option, enabled: false, in: &chosen)
  }
  let selectedChart = try rendered(chosen)
  try require(
    selectedChart.series.map(\.id) == ["dividends", "dividends_accumulated", "fees"]
      && selectedChart.series[0].points.first(where: { $0.id == "2025-06-01" })?.value == 12.34
      && selectedChart.series[2].points.first(where: { $0.id == "2025-06-02" })?.value == 1.23,
    "A subset renders the actual dividend and fee values in separate series")
  try require(
    chosen.sourcePath == originalWidget.sourcePath
      && chosen.configuration.filter { $0.key != key } == originalWidget.configuration,
    "Selection changes only CLIENT_DATA_SERIES")
  var reset = DashboardWidget(
    type: chosen.type, label: "Reset", configuration: [key: "", "HEIGHT": "BIGGER"])
  DashboardClientSeriesSelection.reset(in: &reset)
  let resetChart = try rendered(reset)
  try require(
    reset.configuration == ["HEIGHT": "BIGGER"]
      && resetChart.series.map(\.id) == defaults.map(\.rawValue),
    "Reset removes only the custom setting and restores the default")
  var mixed = original.columns[1].widgets[0]
  mixed.configuration[key] = "FEES,TOTALS,FEES,FUTURE_SERIES,TAXES"
  let untouched = mixed
  DashboardClientSeriesSelection.set(.interest, enabled: true, in: &mixed)
  DashboardClientSeriesSelection.reset(in: &mixed)
  let mixedChart = try rendered(mixed)
  try require(
    mixed == untouched && mixedChart.series.map(\.id) == ["totals", "fees"]
      && !mixedChart.warnings.isEmpty,
    "An unknown entry is preserved and blocks loading as in PP")
  let unsupported = DashboardClientSeriesSelection("DELTA_PERCENTAGE,DIVIDENDS")
  let importedOrder = DashboardClientSeriesSelection("TAXES,TOTALS,TAXES,")
  try require(
    !unsupported.isEditable && unsupported.chartSeries == defaults
      && importedOrder.isEditable && importedOrder.chartSeries == [.totals, .taxes],
    "An unknown first value selects the default and valid EnumSet values are sorted")

  draft.columns[0].widgets[0] = chosen
  draft.columns[0].widgets[1] = emptyWidget
  draft.columns[1].widgets[0] = mixed
  draft.columns[1].widgets.append(reset)
  try updateDashboardDraft(draft, original: original, in: &document)
  let xml = try exportPortfolioXML(document)
  let reread = try parsePortfolioXML(xml)
  let widgets = reread.dashboards[0].columns.flatMap(\.widgets)
  try require(
    widgets.map { $0.configuration[key] } == [
      "DIVIDENDS,DIVIDENDS_ACCUMULATED,FEES", "", mixed.configuration[key], nil,
    ]
      && widgets[0].configuration["REPORTING_PERIOD"] == "L1Y0"
      && widgets[3].configuration["HEIGHT"] == "BIGGER",
    "The XML round trip preserves canonical selections, explicit emptiness, unknown values, and reset")
  try require(
    widgets[0].sourcePath == originalWidget.sourcePath
      && xml.contains("<unknownData marker=\"A\">alpha</unknownData>")
      && xml.contains("extension=\"keep-config\"") && xml.contains("reference=\"../unknownData[1]\""),
    "Original nodes, unrelated configuration, and XML reference are preserved")
  let xmlChart = try rendered(widgets[0])
  try require(
    xmlChart.series.map(\.id) == selectedChart.series.map(\.id),
    "Reimported XML renders the same subset")
  try require(widgets.count == originalSelection.widgets.count, "Four original PP cases are present in the XML export")
  for (widget, sample) in zip(widgets, originalSelection.widgets) {
    let chart = try rendered(widget)
    try require(
      widget.label == sample.label && widget.configuration[key] == sample.stored
        && (widget.configuration[key] != nil) == sample.hasSelection
        && chart.series.map { $0.id.uppercased() } == sample.loaded,
      "XML configuration and selected series match PP AspectConfig")
  }
  if let path = ProcessInfo.processInfo.environment["PP_DASHBOARD_SELECTION_XML_OUTPUT"] {
    // The preservation fixture contains future XML fields that PP 0.90.0 rejects.
    // Reuse the exact typed editor output in a second, schema-compatible export.
    var compatible = ledger
    let columns = draft.columns.map { column in
      DashboardColumn(
        weight: column.weight,
        widgets: column.widgets.map { widget in
          DashboardWidget(type: widget.type, label: widget.label, configuration: widget.configuration)
        })
    }
    let dashboard = Dashboard(id: draft.id, name: draft.name, columns: columns)
    try updateDashboardDraft(dashboard, original: nil, in: &compatible)
    try exportPortfolioXML(compatible).write(toFile: path, atomically: true, encoding: .utf8)
  }
}

struct CheckDashboardClientSeriesSelectionScenario: ViewCheckSuite {
  static let name = "dashboards.dashboardclientseriesselection"
  static func run() throws { try checkDashboardClientSeriesSelection() }
}
