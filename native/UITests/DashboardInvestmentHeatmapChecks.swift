import ReferenceCases
@testable import VermoegenApp
import Foundation
import PortfolioCore
import PortfolioIO

@MainActor
func runInvestmentHeatmapViewChecks() throws -> Int {
  let kind = DashboardWidgetKind.investmentsHeatmap
  let path = ReferenceCase(id: "dashboards/dashboard-investment-transfer").file("input/dashboard-investment-transfer").path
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
  else { throw CheckFailure(description: "An XML round trip lost the investment widget and reporting period") }
  try require(imported.configuration == configuration && kind.unsupportedKeys(configuration).isEmpty,
    "The investment widget preserves PP filters, calculation options, and the average setting")
  try require(interval.start == "2024-06-30" && interval.end == "2024-08-01",
    "The dashboard passes the imported period to the monthly calculation")
  var cache = DashboardReportCache(document: restored, costMethod: "fifo")
  let result = cache.evaluate(imported, kind: kind, interval: interval)
  guard case .investmentHeatmap(let rows, let currency, let average) = result.report else {
    throw CheckFailure(description: "The investment matrix is missing after an XML round trip")
  }
  try require(currency == "EUR" && average && rows.count == 1 && rows[0].months.count == 12,
    "The investment report shows a year row with 12 months and an average")
  try require(rows[0].year == 2024 && rows[0].months[5] == nil && rows[0].months[6] == 12345
    && rows[0].months[7] == 0 && rows[0].total == 12345 && rows[0].average == 6173,
    "The PP portfolio filter treats an external transfer as a delivery and preserves month-end, zero, and average values")
  var full = imported
  full.configuration.removeValue(forKey: "CLIENT_FILTER")
  full.configuration.removeValue(forKey: "LAYOUT")
  guard case .investmentHeatmap(let fullRows, _, false) =
    cache.evaluate(full, kind: kind, interval: interval).report
  else { throw CheckFailure(description: "The complete investment report is missing") }
  try require(fullRows.first?.total == 0 && fullRows.first?.average == nil,
    "The client-wide report excludes internal transfers and respects the disabled average")

  var unknown = imported
  unknown.configuration["LAYOUT"] = "AVERAGE,UNBEKANNT"
  guard case .unavailable = cache.evaluate(unknown, kind: kind, interval: interval).report else {
    throw CheckFailure(description: "An unknown investment layout must leave values unavailable")
  }
  let hidden = PortfolioReportScope.portfolio(restored.portfolios[1].id, includeReferenceAccount: false)
  var scoped = DashboardReportCache(
    document: try materializePortfolioReport(restored, scope: hidden),
    costMethod: "fifo", original: restored, reportScope: hidden)
  let excluded = scoped.evaluate(imported, kind: kind, interval: interval)
  guard case .unavailable(let reason) = excluded.report else {
    throw CheckFailure(description: "The investment widget must exclude a filtered portfolio")
  }
  try require(reason.contains("Berichtsbereich"),
    "An explanation identifies a portfolio outside the reporting scope")
  return 11
}

struct InvestmentHeatmapViewChecksScenario: ViewCheckSuite {
  static let name = "session.investmentheatmapviewchecks"
  static func run() throws { count += try runInvestmentHeatmapViewChecks() }
}
