import ReferenceCases
import Foundation
import PortfolioCore
import PortfolioIO

func runInvestmentHeatmapChecks() throws -> Int {
  struct Original: Decodable {
    struct Scenario: Decodable {
      struct Row: Decodable {
        let label: String
        let values: [String?]
      }
      let id: String
      let input: String
      let fromDate: String
      let endDate: String
      let scope: String
      let earningType: String?
      let netGross: String?
      let layout: String?
      let headers: [String]
      let rates: [String: String]
      let rows: [Row]
    }
    let cases: [Scenario]
  }
  let source = try JSONDecoder().decode(Original.self, from: Data(
    contentsOf: ReferenceCase(id: "dashboards/dashboard-investment-heatmap").file("oracle/dashboard-investment-heatmap")))
  var count = 0
  for sample in source.cases {
    let xml = try String(contentsOf: ReferenceCase.resolve("reference/" + sample.input), encoding: .utf8)
    var document = try parsePortfolioXML(xml)
    document.exchangeRates = sample.rates.map { key, rate in
      let parts = key.split(separator: "|")
      return ExchangeRate(
        date: String(parts[0]), baseCurrency: String(parts[1]), currency: document.baseCurrency, rate: rate)
    }
    if sample.scope != "client", let portfolio = document.portfolios.first {
      if sample.scope == "portfolio" {
        document = try materializePortfolioReport(
          document, scope: .portfolio(portfolio.id, includeReferenceAccount: false))
      } else {
        document = try materializePortfolioReport(document, scope: .group(.init(
          id: "scope", name: "Gruppe", portfolioIds: [portfolio.id], accountIds: [],
          weights: [portfolio.id: 5000])))
      }
    }
    let average = sample.layout == "AVERAGE"
    let rows = try calculateInvestmentHeatmap(
      document, start: sample.fromDate, end: sample.endDate,
      purchasesOnly: sample.earningType == "INVESTMENTS", gross: sample.netGross == "GROSS",
      average: average)
    try require(rows.count == sample.rows.count && sample.headers.count == (average ? 14 : 13),
      "Investitionsmatrix-Form entspricht PP bei \(sample.id)")
    count += 1
    for (actual, expected) in zip(rows, sample.rows) {
      try require(String(actual.year) == expected.label, "Investitionsmatrix-Jahr \(sample.id)")
      count += 1
      let actualValues = actual.months + [actual.total] + (average ? [actual.average] : [])
      for (index, (actualValue, expectedValue)) in zip(actualValues, expected.values).enumerated() {
        try require(actualValue.map(String.init) == expectedValue,
          "Investitionsmatrix-Zelle \(index) in \(sample.id): \(String(describing: actualValue)), Original \(String(describing: expectedValue))")
        count += 1
      }
    }
  }

  let xml = try String(contentsOf: ReferenceCase(id: "payments/payment-fx").file("input/payment-fx"), encoding: .utf8)
  let noFX = try parsePortfolioXML(xml)
  do {
    _ = try calculateInvestmentHeatmap(
      noFX, start: "2025-01-15", end: "2025-02-01", purchasesOnly: false, gross: false, average: false)
    throw CheckFailure(description: "Fehlender Wechselkurs still übernommen")
  } catch is PortfolioCalculationError {
    count += 1
  }
  let smallSale = Transaction(
    id: "negative", ownerType: "portfolio", ownerId: "p", type: "DELIVERY_OUTBOUND",
    date: "2025-01-02T11:00:00", amount: "0.01", currency: "EUR", shares: "1")
  let testDocument = PortfolioDocument(transactions: [smallSale])
  let years = try calculateInvestmentHeatmap(
    testDocument, start: "2024-12-31", end: "2025-02-01",
    purchasesOnly: false, gross: false, average: true)
  try require(years.first?.average == 0 && years.first?.total == -1, "Negativer halber Cent rundet auf null")
  count += 1
  print("Investitionsheatmap: \(count) Prüfungen")
  return count
}

struct InvestmentHeatmapCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.xml.investmentheatmap"
  static func run() async throws -> Int { try runInvestmentHeatmapChecks() }
}
