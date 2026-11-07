import ReferenceCases
@testable import VermoegenApp
import CoreGraphics
import CoreText
import Foundation
import PortfolioCore
import PortfolioIO
import PortfolioMarketData
import PortfolioPersistence

@MainActor func checkDashboardOpeningPayments() throws {
  struct Golden: Decodable {
    struct Sample: Decodable {
      let dates: [String]
      let series: [String: [Int]]
      let start: String
      let scope: String
    }
    let cases: [Sample]
  }
  let original = try JSONDecoder().decode(
    Golden.self,
    from: Data(contentsOf: ReferenceCase(id: "dashboards/dashboard-opening-series").file("oracle/dashboard-opening-series")))
  try require(original.cases.count == 6, "Six PP cases cover payment values at the start of the reporting interval")
  let names = DashboardClientSeries.allCases.filter { $0 != .dailyReturn }.map { $0.rawValue }
  let widget = DashboardWidget(
    type: "CLIENT_DATA_SERIES_CHART",
    configuration: ["CLIENT_DATA_SERIES": names.map { $0.uppercased() }.joined(separator: ",")])

  func compare(
    _ output: DashboardReportResult, sample: Golden.Sample, prefix: String, label: String
  ) throws {
    guard case .chart(let chart, isReturn: false) = output.report else {
      throw CheckFailure(description: "The opening-day chart is missing for \(label)")
    }
    try require(chart.series.map(\.id) == names.map { prefix + $0 }, "PP series for \(label)")
    for (name, line) in zip(names, chart.series) {
      guard let expected = sample.series[name.uppercased()] else {
        throw CheckFailure(description: "Original series \(name) is missing")
      }
      try require(
        line.points.map(\.id) == sample.dates
          && expected.count == sample.dates.count
          && zip(line.points, expected).allSatisfy { abs($0.0.value * 100 - Double($0.1)) <= 1e-7 },
        "PP daily points for \(label)/\(name)")
    }
  }

  for sample in original.cases {
    let isFX = sample.scope == "fx"
    let filename = isFX ? "payment-fx-gross.xml" : "payments-charges.xml"
    var document = try parsePortfolioXML(
      String(contentsOf: ReferenceCase.resolve("reference/" + filename), encoding: .utf8))
    if isFX {
      document.exchangeRates = try parseECBRates(
        Data(contentsOf: ReferenceCase(id: "payments/payment-rates").file("input/payment-rates")))
    }
    guard let end = sample.dates.last else {
      throw CheckFailure(description: "The original reporting period is missing")
    }
    let interval = DashboardInterval(start: sample.start, end: end)
    let scope: PortfolioReportScope
    var scopedWidget = widget
    switch sample.scope {
    case "account":
      let id = "22222222-2222-4222-8222-222222222222"
      scope = .account(id)
      scopedWidget.configuration["DATA_SERIES"] = "Account" + id
    case "portfolio":
      let id = "33333333-3333-4333-8333-333333333333"
      scope = .portfolio(id, includeReferenceAccount: false)
      scopedWidget.configuration["DATA_SERIES"] = "Portfolio" + id
    default:
      scope = .client
    }
    let label = "\(sample.scope)/\(sample.start)"
    let xml = """
      <client><version>70</version><settings><configurationSets>
      <entry><string>StatementOfAssetsHistoryView-PICKER</string><config-set><configurations>
      <config><uuid>payments</uuid><name>Zahlungen</name>
      <data>\(names.map { "Client-" + $0 }.joined(separator: ","))</data></config>
      <config><uuid>totals</uuid><name>Vermögen</name><data>Client-totals</data></config>
      </configurations></config-set></entry>
      </configurationSets></settings></client>
      """
    document.chartProfiles = try parsePortfolioXML(xml).chartProfiles
    var cache = DashboardReportCache(document: document, costMethod: "fifo")
    let chart = cache.evaluate(scopedWidget, kind: .clientSeriesChart, interval: interval)
    try compare(chart, sample: sample, prefix: "", label: label)

    let scopedDocument = try materializePortfolioReport(document, scope: scope)
    var materialized = DashboardReportCache(
      document: scopedDocument, costMethod: "fifo", original: document, reportScope: scope)
    let snapshot = try materialized.snapshot(.client, interval: interval)
    let profile = materialized.evaluate(
      DashboardWidget(type: "ASSET_CHART", configuration: ["CONFIG_UUID": "payments"]),
      kind: .assetChart, interval: interval)
    try compare(profile, sample: sample, prefix: "Client-", label: label + "/Profil")
    let returnChart = materialized.evaluate(
      DashboardWidget(type: "CHART"), kind: .returnChart, interval: interval)
    let after = try materialized.snapshot(.client, interval: interval)
    guard case .chart(let returns, isReturn: true) = returnChart.report else {
      throw CheckFailure(description: "The return chart is missing for \(label)")
    }
    try require(
      snapshot.timeline == after.timeline && after.timeline.first?.inbound == 0
        && returns.series.first?.points.first?.value == snapshot.timeline.first?.returnPercent,
      "The return anchor and shared report snapshot stay separate from the payment chart for \(label)")
  }

  let euro = Account(id: "opening-eur", name: "EUR", currency: "EUR")
  let dollar = Account(id: "opening-usd", name: "USD", currency: "USD")
  let start = "2025-06-04"
  let end = "2025-06-05"
  let missingFX = PortfolioDocument(
    accounts: [euro, dollar],
    transactions: [
      Transaction(
        id: "opening-usd-in", ownerType: "account", ownerId: dollar.id, type: "DEPOSIT",
        date: start, amount: "10", currency: "USD", shares: "0"),
      Transaction(
        id: "opening-usd-out", ownerType: "account", ownerId: dollar.id, type: "REMOVAL",
        date: start, amount: "10", currency: "USD", shares: "0"),
      Transaction(
        id: "opening-eur-in", ownerType: "account", ownerId: euro.id, type: "DEPOSIT",
        date: end, amount: "5", currency: "EUR", shares: "0"),
    ])
  var missing = DashboardReportCache(document: missingFX, costMethod: "fifo")
  let range = DashboardInterval(start: start, end: end)
  let output = missing.evaluate(widget, kind: .clientSeriesChart, interval: range)
  guard case .chart(let incomplete, isReturn: false) = output.report else {
    throw CheckFailure(description: "The chart with missing opening-day FX is missing")
  }
  let transfers = incomplete.series.first { $0.id == "transferals" }
  let accumulated = incomplete.series.first { $0.id == "transferals_accumulated" }
  try require(
    transfers?.points.map(\.id) == [end] && transfers?.points.first?.value == 5
      && accumulated?.points.isEmpty == true
      && incomplete.warnings.contains { $0.contains("Wechselkurse") },
    "A missing opening-day rate is visible and the cumulative series does not start with partial values")

  let group = PortfolioGroup(
    id: "opening-group", name: "Halbes Konto", portfolioIds: [], accountIds: [euro.id],
    weights: [euro.id: 5000])
  let groupScope = PortfolioReportScope.group(group)
  let groupDocument = try materializePortfolioReport(missingFX, scope: groupScope)
  var weighted = DashboardReportCache(
    document: groupDocument, costMethod: "fifo", original: missingFX, reportScope: groupScope)
  let groupResult = weighted.evaluate(
    widget, kind: .clientSeriesChart, interval: DashboardInterval(start: end, end: end))
  guard case .chart(let groupChart, isReturn: false) = groupResult.report else {
    throw CheckFailure(description: "The weighted opening-day chart is missing")
  }
  try require(
    groupChart.series.first { $0.id == "transferals" }?.points.first?.value == 2.5
      && groupChart.series.first { $0.id == "transferals_accumulated" }?.points.first?.value == 2.5,
    "The opening-day inflow applies the document weights once")
}

struct CheckDashboardOpeningPaymentsScenario: ViewCheckSuite {
  static let name = "dashboards.dashboardopeningpayments"
  static func run() throws { try checkDashboardOpeningPayments() }
}
