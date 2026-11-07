import ReferenceCases
@testable import VermoegenApp
import CoreGraphics
import CoreText
import Foundation
import PortfolioCore
import PortfolioIO
import PortfolioMarketData
import PortfolioPersistence

private struct RebalancingViewGolden: Decodable {
  struct Scenario: Decodable {
    struct Item: Decodable {
      let id: String
      let change: String
      let exact: Bool
      let ambiguous: Bool
    }
    let amount: String
    let items: [Item]
  }
  let rebalanceDate: String
  let rebalance: [Scenario]
}

@MainActor func checkRebalancingView() throws {
  func golden(_ name: String) throws -> RebalancingViewGolden {
    try JSONDecoder().decode(
      RebalancingViewGolden.self,
      from: Data(
        contentsOf: ReferenceCase.resolve("reference/\(name).pp-0.90.0.json")))
  }
  func referenceDocument(_ name: String) throws -> PortfolioDocument {
    try parsePortfolioXML(String(contentsOf: ReferenceCase.resolve("reference/\(name).xml"), encoding: .utf8))
  }
  var original = try referenceDocument("synthetic")
  let stockId = original.securities[0].id
  let cashId = original.accounts[0].id
  let stocks = Classification(
    id: "stocks", name: "Aktien", weight: "2000",
    assignments: [ClassificationAssignment(vehicleId: stockId, weight: "5000")])
  let cash = Classification(
    id: "cash", name: "Geld", weight: "4000",
    assignments: [ClassificationAssignment(vehicleId: cashId, weight: "10000")])
  let other = Classification(
    id: "other", name: "Weitere Aktien", weight: "4000",
    assignments: [ClassificationAssignment(vehicleId: stockId, weight: "5000")])
  let taxonomy = Taxonomy(
    id: "rebalancing", name: "Ziel",
    root: Classification(
      id: "root", name: "Vermögen", children: [stocks, cash, other]))
  original.taxonomies = [taxonomy]
  let included = assignedRebalancingVehicles(taxonomy.root)
  try require(
    included == [stockId, cashId],
    "Overlapping assignments appear once in the asset selection")

  var draft = RebalancingDraft()
  let withoutFlow = try draft.signedAmount()
  try require(withoutFlow == "0", "Rebalancing with no cash flow remains a calculation")
  draft.direction = .withdrawal
  draft.amount = "100,00"
  let amount = try draft.signedAmount()
  let inexact = try golden("rebalance-inexact")
  let proposal = try draft.method.calculate(
    document: original, taxonomyId: taxonomy.id,
    options: OverviewOptions(date: inexact.rebalanceDate, from: inexact.rebalanceDate),
    amount: amount, included: included)
  guard let expected = inexact.rebalance.first(where: { $0.amount == "-10000" }),
    let stock = proposal.items.first(where: { $0.id == stockId })
  else { throw CheckFailure(description: "PP withdrawal proposal is missing") }
  try require(
    amount == "-100" && proposal.items.count == expected.items.count
      && expected.items.allSatisfy { item in
        proposal.items.contains {
          $0.id == item.id && $0.exact == item.exact && $0.ambiguous == item.ambiguous
            && WorkbenchFormat.decimal($0.change).map { $0 * 100 }
              == WorkbenchFormat.decimal(item.change)
        }
      }
      && rebalancingSolutionLabel(stock) == "Eindeutig · Zielabweichung"
      && proposal.warnings.contains { $0.contains("Cent abweichen") },
    "General withdrawal shows original amounts, deviation from target, and a warning about overlapping weights"
  )

  var parentDocument = try referenceDocument("rebalance-multiple")
  let parentAsset = parentDocument.accounts[1].id
  var directStocks = stocks
  directStocks.weight = "6000"
  directStocks.assignments[0].weight = "10000"
  let parent = Taxonomy(
    id: taxonomy.id, name: taxonomy.name,
    root: Classification(
      id: taxonomy.root.id, name: taxonomy.root.name, children: [directStocks, cash],
      assignments: [ClassificationAssignment(vehicleId: parentAsset, weight: "10000")]))
  parentDocument.taxonomies = [parent]
  let originalParent = try golden("rebalance-parent")
  let parentOptions = OverviewOptions(
    date: originalParent.rebalanceDate, from: originalParent.rebalanceDate)
  let nested = try RebalancingMethod.general.calculate(
    document: parentDocument, taxonomyId: parent.id, options: parentOptions, amount: "0",
    included: assignedRebalancingVehicles(parent.root))
  guard let firstAmbiguous = nested.items.first(where: \.ambiguous) else {
    throw CheckFailure(description: "Ambiguous proposal is missing")
  }
  var bothFlags = firstAmbiguous
  bothFlags.exact = false
  try require(
    nested.items.count == 3 && rebalancingSolutionLabel(bothFlags) == "Mehrdeutig · Zielabweichung"
      && nested.warnings.contains { $0.contains("Cent abweichen") },
    "Direct parent assignment, ambiguity, and deviation from target remain visible")
  let excludedParent = Result {
    try RebalancingMethod.general.calculate(
      document: parentDocument, taxonomyId: parent.id, options: parentOptions, amount: "0",
      included: [stockId, cashId])
  }
  if case .failure = excludedParent {
    try require(true, "No proposal is generated for a deselected directly assigned asset")
  } else {
    throw CheckFailure(description: "The proposal included a deselected parent asset")
  }
}

struct CheckRebalancingViewScenario: ViewCheckSuite {
  static let name = "allocation.rebalancingview"
  static func run() throws { try checkRebalancingView() }
}
