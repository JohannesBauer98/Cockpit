import ReferenceCases
@testable import VermoegenApp
import CoreGraphics
import CoreText
import Foundation
import PortfolioCore
import PortfolioIO
import PortfolioMarketData
import PortfolioPersistence

@MainActor func checkDepotDetailsAgainstOriginal() throws {
  struct Original: Decodable {
    struct Record: Decodable {
      let shares: String
      let endValue: String
      let fifoCost: String
      let fifoGain: String
      let fifoGainRatio: String
      let movingAverageCost: String
      let movingAverageGain: String
      let movingAverageGainRatio: String
    }
    struct Provenance: Decodable {
      struct Options: Decodable { let portfolio: String }
      let options: Options
    }
    let date: String
    let baseCurrency: String
    let securityPerformance: [Record]
    let provenance: Provenance
  }

  func decimalString(_ scaled: String, divisor: Decimal = 100) -> String {
    NSDecimalNumber(decimal: Decimal(string: scaled)! / divisor).stringValue
  }

  for currency in ["eur", "fx"] {
    let suffix = currency == "fx" ? "-fx" : ""
    var document = try parsePortfolioXML(
      String(
        contentsOf: ReferenceCase.resolve("reference/transfer-in-before-out-next-day\(suffix).xml"),
        encoding: .utf8))
    if currency == "fx" {
      document.exchangeRates = try parseECBRates(
        Data(contentsOf: ReferenceCase(id: "payments/payment-short-long-fx-rates").file("input/payment-short-long-fx-rates")))
    }
    for stage in ["before", "after"] {
      for owner in ["source", "destination"] {
        let name = "\(currency)-\(stage)-\(owner)"
        let original = try JSONDecoder().decode(
          Original.self,
          from: Data(
            contentsOf: ReferenceCase.resolve("reference/transfer-depot-view-\(name).pp-0.90.0.json")))
        let ownerId = original.provenance.options.portfolio
        for method in ["fifo", "movingAverage"] {
          let report = try calculateLedgerDetail(
            .portfolio(ownerId), document: document,
            options: OverviewOptions(date: original.date, costMethod: method))
          guard report.positions.count == 1, let row = report.positions.first,
            let expected = original.securityPerformance.first
          else {
            throw CheckFailure(description: "Holding is missing from the PP comparison \(name)/\(method)")
          }
          let basis = method == "fifo" ? expected.fifoCost : expected.movingAverageCost
          let gain = method == "fifo" ? expected.fifoGain : expected.movingAverageGain
          let ratio = method == "fifo" ? expected.fifoGainRatio : expected.movingAverageGainRatio
          let percent = Double(ratio)! * 100
          let matchesPercentage =
            percent.isFinite
            ? row.metrics.gainPercent.map { abs($0 - percent) < 1e-9 } == true
            : row.metrics.gainPercent == nil && row.gainPercentText == "—"
              && row.gainPercentHelp?.contains("Einstand von 0") == true
          try require(
            report.overview.baseCurrency == original.baseCurrency
              && report.overview.securitiesValue == decimalString(expected.endValue)
              && row.holding.portfolioId == ownerId
              && row.holding.shares == decimalString(expected.shares, divisor: 100_000_000)
              && row.metrics.value == decimalString(expected.endValue)
              && row.metrics.costBasis == decimalString(basis)
              && row.metrics.gain == decimalString(gain) && matchesPercentage,
            "Portfolio details match PP holding values after the transfer \(name)/\(method)")
          if method == "fifo" {
            let balances = try calculateLedgerBalances(document: document, date: original.date)
            try require(
              balances.portfolioValues[ownerId] == decimalString(expected.endValue),
              "Listed portfolio value matches PP after the transfer \(name)")
          }
          if name == "fx-after-source" && method == "fifo" {
            try require(
              row.holding.gain == "0" && row.metrics.gain == "0.01"
                && row.gainPercentText.contains("0,0024000384"),
              "The EUR-cent gain appears with a percentage even when the USD gain rounds to zero")
          }
        }
      }
    }
  }
}

struct CheckDepotDetailsAgainstOriginalScenario: ViewCheckSuite {
  static let name = "accounts.depotdetailsagainstoriginal"
  static func run() throws { try checkDepotDetailsAgainstOriginal() }
}
