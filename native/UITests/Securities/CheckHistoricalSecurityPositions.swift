import ReferenceCases
@testable import VermoegenApp
import CoreGraphics
import CoreText
import Foundation
import PortfolioCore
import PortfolioIO
import PortfolioMarketData
import PortfolioPersistence

@MainActor func checkHistoricalSecurityPositions() throws {
  struct OriginalLots: Decodable {
    struct Lot: Decodable {
      let portfolioId: String
      let currency: String
      let net: String
    }
    let date: String
    let baseCurrency: String
    let fifoLots: [Lot]
  }

  let fixture = "reference/transfer-in-before-out-fx"
  var document = try parsePortfolioXML(String(contentsOf: ReferenceCase.resolve(fixture + ".xml"), encoding: .utf8))
  let original = try JSONDecoder().decode(
    OriginalLots.self, from: Data(contentsOf: ReferenceCase.resolve(fixture + "-lots.pp-0.90.0.json")))
  let securityId = document.securities[0].id
  document.exchangeRates = [
    ExchangeRate(date: "2023-12-29", baseCurrency: "EUR", currency: "USD", rate: "1.2"),
    ExchangeRate(date: original.date, baseCurrency: "EUR", currency: "USD", rate: "2"),
  ]
  let positions = try securityLedgerPositions(
    securityId, document: document, date: original.date, costMethod: "fifo")
  let expected = Dictionary(
    uniqueKeysWithValues: original.fifoLots.filter { $0.currency == original.baseCurrency }.map {
      let amount = NSDecimalNumber(decimal: Decimal(string: $0.net)! / 100).stringValue
      return ($0.portfolioId, WorkbenchFormat.money(amount, $0.currency))
    })
  let actual = Dictionary(
    uniqueKeysWithValues: positions.holdings.compactMap { holding in
      holding.portfolioId.map { ($0, positions.historicalCostText(holding)) }
    })
  try require(
    positions.showsHistoricalCost && positions.reportCurrency == original.baseCurrency
      && actual == expected
      && actual.count == 2 && positions.holdings.allSatisfy { $0.costBasis == "500" },
    "Portfolio details show PP FIFO basis in EUR alongside USD using the historical exchange rate")

  document.exchangeRates?.removeFirst()
  let unavailable = try securityLedgerPositions(
    securityId, document: document, date: original.date, costMethod: "fifo")
  try require(
    unavailable.showsHistoricalCost && unavailable.holdings.count == 2
      && unavailable.holdings.allSatisfy { unavailable.historicalCostText($0) == "Offen" },
    "A cutoff-date rate cannot replace a missing historical rate in portfolio details")

  document.baseCurrency = "USD"
  let matching = try securityLedgerPositions(
    securityId, document: document, date: original.date, costMethod: "fifo")
  try require(
    matching.reportCurrency == "USD" && matching.holdings.count == 2
      && !matching.showsHistoricalCost,
    "Portfolio details omit the extra cost basis column when currencies match")
}

struct CheckHistoricalSecurityPositionsScenario: ViewCheckSuite {
  static let name = "securities.historicalsecuritypositions"
  static func run() throws { try checkHistoricalSecurityPositions() }
}
