import ReferenceCases
import Foundation
import PortfolioCore
import PortfolioIO

func runTypedGroupWeightChecks() throws -> Int {
  let sharedID = "same"
  let group = PortfolioGroup(
    id: "g", name: "Getrennte Gewichte", portfolioIds: [sharedID], accountIds: [sharedID],
    accountWeights: [sharedID: 2500], portfolioWeights: [sharedID: 7500])
  let account = Account(id: sharedID, name: "Konto", currency: "EUR")
  let portfolio = Portfolio(id: sharedID, name: "Depot", referenceAccountId: sharedID)
  let security = Security(id: "s", name: "Beispiel", currency: "EUR",
    prices: [Price(date: "2025-01-01", value: "10")])
  var document = PortfolioDocument(
    securities: [security], accounts: [account], portfolios: [portfolio], transactions: [
      Transaction(id: "cash", ownerType: "account", ownerId: sharedID, type: "DEPOSIT",
        date: "2025-01-01", amount: "100", currency: "EUR", shares: "0"),
      Transaction(id: "shares", ownerType: "portfolio", ownerId: sharedID, type: "DELIVERY_INBOUND",
        date: "2025-01-01", amount: "40", currency: "EUR", shares: "4", securityId: security.id),
    ], portfolioGroups: [group])
  let options = OverviewOptions(date: "2025-01-02", from: "2024-12-31")
  let overview = try calculateGroupOverview(document, group: group, options: options)
  try require(overview.balances.first?.balance == "25" && overview.holdings.first?.shares == "3"
    && overview.totalValue == "55", "Typed 25% cash and 75% security weights apply independently")
  let oldJSON = #"{"id":"legacy","name":"Alt","portfolioIds":["same"],"accountIds":["same"],"weights":{"same":5000}}"#
  let legacy = try JSONDecoder().decode(PortfolioGroup.self, from: Data(oldJSON.utf8))
  let legacyOverview = try calculateGroupOverview(document, group: legacy, options: options)
  try require(legacyOverview.balances.first?.balance == "50" && legacyOverview.holdings.first?.shares == "2",
    "An already stored legacy weight retains its previous effect on both owners")
  var invalid = group
  invalid.accountWeights = [sharedID: 0]
  try require(!invalid.hasValidWeights, "Out-of-range typed weights are rejected")
  invalid.accountWeights = ["wrong-kind": 10000]
  try require(!invalid.hasValidWeights, "Weights belong to selected members of the specified type")
  try validatePortfolioGroupReferences(document)
  try validatePortfolioXMLMutation(document)
  do {
    _ = try exportPortfolioXML(document)
    throw CheckFailure(description: "A typed same-ID group must not be written to PP XML")
  } catch let error as PortfolioIOError {
    try require(error.localizedDescription.contains(group.name), "XML rejection identifies the group")
  }
  document.portfolioGroups?[0].portfolioIds = []
  document.portfolioGroups?[0].portfolioWeights = nil
  do {
    _ = try exportPortfolioXML(document)
    throw CheckFailure(description: "An account-only group with a shared owner ID is still guarded")
  } catch let error as PortfolioIOError {
    try require(error.localizedDescription.contains(group.name), "An untyped PP group cannot select by owner kind")
  }
  let canonicalSource = try String(contentsOf: ReferenceCase(id: "scopes/portfolio-groups").file("input/portfolio-groups"), encoding: .utf8)
  var representable = try parsePortfolioXML(canonicalSource)
  let accountId = representable.accounts[0].id
  let depotId = representable.portfolios[0].id
  representable.portfolioGroups?[0].accountWeights = [accountId: 2500]
  representable.portfolioGroups?[0].portfolioWeights = [depotId: 7500]
  let reloaded = try parsePortfolioXML(exportPortfolioXML(representable))
  try require(reloaded.portfolioGroups?[0].accountWeight(accountId) == 2500
    && reloaded.portfolioGroups?[0].portfolioWeight(depotId) == 7500,
    "Representable typed weights use the independently established PP UUID:weight format")
  let collisionXML = canonicalSource.replacingOccurrences(of: depotId, with: accountId)
  do {
    _ = try parsePortfolioXML(collisionXML)
    throw CheckFailure(description: "Public PP XML import must keep strict UUID validation")
  } catch let error as PortfolioIOError {
    try require(error.localizedDescription.contains("Doppelte Objekt-ID"), "Public XML rejects duplicate IDs")
  }
  return 8
}

struct TypedGroupWeightCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.xml.typedgroupweight"
  static func run() async throws -> Int { try runTypedGroupWeightChecks() }
}
