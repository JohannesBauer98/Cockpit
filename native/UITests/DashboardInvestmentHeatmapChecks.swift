import Foundation
import PortfolioCore
import PortfolioIO

@MainActor
func runInvestmentHeatmapViewChecks() throws -> Int {
  let kind = DashboardWidgetKind.investmentsHeatmap
  let path = "reference/dashboard-investment-transfer.xml"
  var document = try parsePortfolioXML(String(contentsOfFile: path, encoding: .utf8))
  let target = document.portfolios[0].id
  let configuration = [
    "CLIENT_FILTER": target, "EARNING_TYPE": "INVESTMENTS", "NET_GROSS": "GROSS",
    "LAYOUT": "AVERAGE", "REPORTING_PERIOD": "F2024-06-30_2024-08-01",
  ]
  let widget = DashboardWidget(type: kind.rawValue, configuration: configuration)
  document.dashboards = [
    Dashboard(id: "heatmap", name: "Investitionen", columns: [.init(widgets: [widget])]),
  ]
  let restored = try parsePortfolioXML(exportPortfolioXML(document))
  guard let imported = restored.dashboards.first?.columns.first?.widgets.first,
    let period = imported.configuration["REPORTING_PERIOD"],
    let interval = DashboardInterval.parse(period, relativeTo: Date.now)
  else { throw CheckFailure(description: "Investitionswidget und Zeitraum fehlen nach XML-Rundlauf") }
  try require(imported.configuration == configuration && kind.unsupportedKeys(configuration).isEmpty,
    "Investitionswidget erhält PP-Filter, Rechenoptionen und Durchschnitt")
  try require(interval.start == "2024-06-30" && interval.end == "2024-08-01",
    "Die Dashboardroute reicht den importierten Zeitraum an die Monatsberechnung durch")
  var cache = DashboardReportCache(document: restored, costMethod: "fifo")
  let result = cache.evaluate(imported, kind: kind, interval: interval)
  guard case .investmentHeatmap(let rows, let currency, let average) = result.report else {
    throw CheckFailure(description: "Investitionsmatrix fehlt nach XML-Rundlauf")
  }
  try require(currency == "EUR" && average && rows.count == 1 && rows[0].months.count == 12,
    "Investitionsbericht liefert Jahreszeile mit 12 Monaten und aktiviertem Durchschnitt")
  try require(rows[0].year == 2024 && rows[0].months[5] == nil && rows[0].months[6] == 12345
    && rows[0].months[7] == 0 && rows[0].total == 12345 && rows[0].average == 6173,
    "PP-Depotfilter behandelt externen Übertrag als Einlieferung; Monatsende, Null und Durchschnitt")
  var full = imported
  full.configuration.removeValue(forKey: "CLIENT_FILTER")
  full.configuration.removeValue(forKey: "LAYOUT")
  guard case .investmentHeatmap(let fullRows, _, false) =
    cache.evaluate(full, kind: kind, interval: interval).report
  else { throw CheckFailure(description: "Vollständiger Investitionsbericht fehlt") }
  try require(fullRows.first?.total == 0 && fullRows.first?.average == nil,
    "Mandantenweite Investitionsübersicht ignoriert internen Depotübertrag und deaktivierten Durchschnitt")

  var unknown = imported
  unknown.configuration["LAYOUT"] = "AVERAGE,UNBEKANNT"
  guard case .unavailable = cache.evaluate(unknown, kind: kind, interval: interval).report else {
    throw CheckFailure(description: "Unbekanntes Investitionslayout darf keine scheinbar gültigen Werte anzeigen")
  }
  let hidden = PortfolioReportScope.portfolio(restored.portfolios[1].id, includeReferenceAccount: false)
  var scoped = DashboardReportCache(
    document: try materializePortfolioReport(restored, scope: hidden),
    costMethod: "fifo", original: restored, reportScope: hidden)
  let excluded = scoped.evaluate(imported, kind: kind, interval: interval)
  guard case .unavailable(let reason) = excluded.report else {
    throw CheckFailure(description: "Investitionswidget darf gefiltertes Depot nicht erneut einbeziehen")
  }
  try require(reason.contains("Berichtsbereich"),
    "Außerhalb des Berichtsbereichs liegendes Depot wird erklärt")
  return 11
}
