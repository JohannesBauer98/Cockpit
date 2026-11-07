import ReferenceCases
@testable import VermoegenApp
import CoreGraphics
import CoreText
import Foundation
import PortfolioCore
import PortfolioIO
import PortfolioMarketData
import PortfolioPersistence

@MainActor func checkDashboardClientSeriesAgainstOriginal() throws {
  struct Golden: Decodable {
    struct Case: Decodable {
      struct Run: Decodable {
        let offsets: [Int]
        let minorUnits: [String]
      }
      let id: String
      let input: String
      let rates: String?
      let scope: String
      let entityId: String?
      let fromDate: String
      let endDate: String
      let firstDate: String
      let pointCount: Int
      let series: [String: Run]
    }
    let cases: [Case]
  }

  let reference = try JSONDecoder().decode(
    Golden.self,
    from: Data(contentsOf: ReferenceCase(id: "dashboards/dashboard-client-series").file("oracle/dashboard-client-series")))
  let names = DashboardClientSeries.allCases.filter { $0 != .dailyReturn }.map {
    $0.rawValue.uppercased()
  }
  let bars: Set<String> = [
    "TRANSFERALS", "DIVIDENDS", "INTEREST", "INTEREST_CHARGE", "EARNINGS", "FEES", "TAXES",
  ]
  try require(reference.cases.count == 7, "Seven original cases cover the asset chart")
  for sample in reference.cases {
    let interval = DashboardInterval(start: sample.fromDate, end: sample.endDate)
    var configuration = ["CLIENT_DATA_SERIES": names.joined(separator: ",")]
    switch (sample.scope, sample.entityId) {
    case ("client", nil): break
    case ("account", .some(let id)): configuration["DATA_SERIES"] = "Account" + id
    case ("portfolio", .some(let id)): configuration["DATA_SERIES"] = "Portfolio" + id
    case ("portfolioWithAccount", .some(let id)): configuration["DATA_SERIES"] = "[+]Portfolio" + id
    default: throw CheckFailure(description: "Unknown original scope \(sample.id)")
    }
    var document = try parsePortfolioXML(
      String(contentsOf: ReferenceCase.resolve("reference/" + sample.input), encoding: .utf8))
    if let rates = sample.rates {
      document.exchangeRates = try parseECBRates(
        Data(contentsOf: ReferenceCase.resolve("reference/" + rates)))
    }
    var cache = DashboardReportCache(document: document, costMethod: "fifo")
    let result = cache.evaluate(
      DashboardWidget(type: "CLIENT_DATA_SERIES_CHART", configuration: configuration),
      kind: .clientSeriesChart, interval: interval)
    guard case .chart(let chart, isReturn: false) = result.report,
      let first = WorkbenchFormat.day(sample.firstDate),
      Set(sample.series.keys) == Set(names), chart.series.map({ $0.id.uppercased() }) == names
    else { throw CheckFailure(description: "Original series are missing in \(sample.id)") }
    let dates = (0..<sample.pointCount).compactMap { offset in
      WorkbenchFormat.calendar.date(byAdding: .day, value: offset, to: first).map(WorkbenchFormat.iso)
    }
    for (name, actual) in zip(names, chart.series) {
      guard let expected = sample.series[name],
        expected.offsets.count == expected.minorUnits.count && expected.offsets.first == 0,
        expected.offsets.last.map({ $0 < dates.count }) == true,
        zip(expected.offsets, expected.offsets.dropFirst()).allSatisfy({ $0.0 < $0.1 }),
        actual.points.count == dates.count
      else { throw CheckFailure(description: "Invalid daily series \(sample.id)/\(name)") }
      var run = 0
      for (offset, point) in actual.points.enumerated() {
        if expected.offsets.indices.contains(run + 1), expected.offsets[run + 1] == offset {
          run += 1
        }
        guard let minorUnits = Double(expected.minorUnits[run]), point.id == dates[offset],
          abs(point.value * 100 - minorUnits) <= 1e-7
        else {
          throw CheckFailure(
            description: "PP difference for \(sample.id)/\(name)/\(dates[offset]) at \(point.value)")
        }
      }
      try require(actual.bar == bars.contains(name), "PP daily series \(sample.id)/\(name)")
    }

    if sample.id == "client-full" {
      let xml = """
        <client><version>70</version><settings><configurationSets>
        <entry><string>StatementOfAssetsHistoryView-PICKER</string><config-set><configurations>
        <config><uuid>interest-profile</uuid><name>Zinsen</name>
        <data>Client-interest,Client-interest_accumulated,Client-interest_charge,Client-earnings</data>
        </config></configurations></config-set></entry>
        </configurationSets></settings></client>
        """
      document.chartProfiles = try parsePortfolioXML(xml).chartProfiles
      var profileCache = DashboardReportCache(document: document, costMethod: "fifo")
      let profile = profileCache.evaluate(
        DashboardWidget(type: "ASSET_CHART", configuration: ["CONFIG_UUID": "interest-profile"]),
        kind: .assetChart, interval: interval)
      guard case .chart(let assetChart, isReturn: false) = profile.report else {
        throw CheckFailure(description: "The imported interest profile is missing")
      }
      let values = assetChart.series.compactMap { series in
        series.points.first(where: { $0.id == "2025-06-04" })?.value
      }
      try require(
        assetChart.series.map(\.id)
          == ["Client-interest", "Client-interest_accumulated", "Client-interest_charge", "Client-earnings"]
          && values == [-1, 2, 1, -1],
        "The imported asset profile preserves signs for interest charges, net totals, and income")
    }
  }
}

struct CheckDashboardClientSeriesAgainstOriginalScenario: ViewCheckSuite {
  static let name = "dashboards.dashboardclientseriesagainstoriginal"
  static func run() throws { try checkDashboardClientSeriesAgainstOriginal() }
}
