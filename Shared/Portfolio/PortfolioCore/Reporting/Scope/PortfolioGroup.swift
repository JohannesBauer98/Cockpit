import Foundation

/// A named, explicitly selected set of whole accounts and portfolios.
public struct PortfolioGroup: Codable, Sendable, Equatable, Identifiable {
  public var id: String
  public var name: String
  public var portfolioIds: [String]
  public var accountIds: [String]
  /// Untyped PP XML and legacy SQLite weights. A legacy shared weight applies to both members.
  public var weights: [String: Int]?
  public var accountWeights: [String: Int]?
  public var portfolioWeights: [String: Int]?

  public init(
    id: String, name: String, portfolioIds: [String], accountIds: [String],
    weights: [String: Int]? = nil, accountWeights: [String: Int]? = nil,
    portfolioWeights: [String: Int]? = nil
  ) {
    self.id = id
    self.name = name
    self.portfolioIds = portfolioIds
    self.accountIds = accountIds
    self.weights = weights
    self.accountWeights = accountWeights
    self.portfolioWeights = portfolioWeights
  }

  public func accountWeight(_ id: String) -> Int { accountWeights?[id] ?? weights?[id] ?? 10_000 }

  public func portfolioWeight(_ id: String) -> Int {
    portfolioWeights?[id] ?? weights?[id] ?? 10_000
  }

  public var hasValidWeights: Bool {
    let accounts = Set(accountIds), portfolios = Set(portfolioIds)
    func valid(_ values: [String: Int]?, members: Set<String>) -> Bool {
      values?.allSatisfy { members.contains($0.key) && (1...10_000).contains($0.value) } ?? true
    }
    return valid(weights, members: accounts.union(portfolios))
      && valid(accountWeights, members: accounts) && valid(portfolioWeights, members: portfolios)
  }
}

/// Build a calculation-only PP-style filtered client. The returned document is not
/// intended for saving or XML export; external cross-entries are converted to flows.
public func filteredPortfolioGroup(_ document: PortfolioDocument, group: PortfolioGroup) throws
  -> PortfolioDocument
{
  try validateIdentifiers(document)
  let portfolios = Set(group.portfolioIds)
  let accounts = Set(group.accountIds)
  guard portfolios.count == group.portfolioIds.count, accounts.count == group.accountIds.count,
    portfolios.isSubset(of: Set(document.portfolios.map(\.id))),
    accounts.isSubset(of: Set(document.accounts.map(\.id)))
  else {
    throw PortfolioCalculationError.unsupported(
      "Die Gruppe enthält doppelte oder fehlende Konten beziehungsweise Depots.")
  }
  let portfolioById = Dictionary(uniqueKeysWithValues: document.portfolios.map { ($0.id, $0) })
  guard group.hasValidWeights else {
    throw PortfolioCalculationError.unsupported(
      "Gruppengewicht ist ungültig oder gehört nicht zu einem Mitglied.")
  }
  if accounts.contains(where: { group.accountWeight($0) != 10_000 })
    || portfolios.contains(where: { group.portfolioWeight($0) != 10_000 })
  {
    return try weightedPortfolioGroup(document, group: group)
  }
  let selectedPortfolios = group.portfolioIds.compactMap { portfolioById[$0] }
  let used = Set(
    document.transactions.filter { $0.ownerType == "portfolio" && portfolios.contains($0.ownerId) }
      .compactMap(\.securityId))
  var byGroup: [String: [Transaction]] = [:]
  for t in document.transactions {
    if let id = t.crossEntryId { byGroup[id, default: []].append(t) }
  }
  func selected(_ t: Transaction) -> Bool {
    t.ownerType == "account" ? accounts.contains(t.ownerId) : portfolios.contains(t.ownerId)
  }
  var transactions = document.transactions.filter(selected).map { t -> Transaction in
    var copy = t
    let peer = t.crossEntryId.flatMap { byGroup[$0]?.first(where: { $0.id != t.id }) }
    let inside = peer.map(selected) ?? false
    if !inside { copy.crossEntryId = nil }
    if inside, let peer {
      if t.ownerType == "account", peer.ownerType == "portfolio", ["BUY", "SELL"].contains(t.type),
        t.type == peer.type
      {
        // PP's filter recreates the pair from its portfolio transaction.
        copy.date = peer.date
        copy.amount = peer.amount
        copy.currency = peer.currency
        copy.securityId = peer.securityId
        copy.note = peer.note
        copy.shares = "0"
        copy.units = []
      } else if t.ownerType == peer.ownerType, ["TRANSFER_IN", "TRANSFER_OUT"].contains(t.type) {
        let source = t.type == "TRANSFER_OUT" ? t : peer
        copy.date = source.date
        copy.note = source.note
        if t.ownerType == "portfolio" {
          copy.currency = source.currency
          copy.amount = source.amount
          copy.shares = source.shares
          copy.securityId = source.securityId
          copy.units = []
        } else {
          copy.shares = "0"
          if t.type == "TRANSFER_IN" { copy.units = [] }
        }
      }
    }
    if t.ownerType == "portfolio" && !inside {
      if ["BUY", "TRANSFER_IN"].contains(t.type) { copy.type = "DELIVERY_INBOUND" }
      if ["SELL", "TRANSFER_OUT"].contains(t.type) { copy.type = "DELIVERY_OUTBOUND" }
    }
    if t.ownerType == "account" {
      if !inside && ["BUY", "TRANSFER_OUT"].contains(t.type) {
        copy.type = "REMOVAL"
      } else if !inside && ["SELL", "TRANSFER_IN"].contains(t.type) {
        copy.type = "DEPOSIT"
      } else if let security = t.securityId, !used.contains(security) {
        if ["DIVIDENDS", "TAX_REFUND", "FEES_REFUND"].contains(t.type) {
          copy.type = "DEPOSIT"
        } else if ["TAXES", "FEES"].contains(t.type) {
          copy.type = "REMOVAL"
        }
      }
      if copy.type != t.type {
        copy.securityId = nil
        copy.units = []
      }
    }
    return copy
  }
  var referenceSecurities: [String: Set<String>] = [:]
  var usedSoFar: Set<String> = []
  for portfolio in selectedPortfolios {
    for t in document.transactions where t.ownerType == "portfolio" && t.ownerId == portfolio.id {
      if let sid = t.securityId { usedSoFar.insert(sid) }
    }
    guard let reference = portfolio.referenceAccountId, !accounts.contains(reference) else {
      continue
    }
    referenceSecurities[reference, default: []].formUnion(usedSoFar)
  }
  let syntheticAccounts = Set(referenceSecurities.keys)
  let existingIds = Set(document.transactions.map(\.id))
  for t in document.transactions
  where t.ownerType == "account"
    && referenceSecurities[t.ownerId]?.contains(t.securityId ?? "") == true
  {
    let withdrawal = ["DIVIDENDS", "TAX_REFUND", "FEES_REFUND"].contains(t.type)
    let deposit = ["TAXES", "FEES"].contains(t.type)
    if !withdrawal && !deposit { continue }
    var income = t
    income.crossEntryId = nil
    transactions.append(income)
    var offset = t
    var offsetId = t.id + ":group-offset"
    while existingIds.contains(offsetId) || transactions.contains(where: { $0.id == offsetId }) {
      offsetId += ":"
    }
    offset.id = offsetId
    offset.type = withdrawal ? "REMOVAL" : "DEPOSIT"
    offset.securityId = nil
    offset.units = []
    offset.crossEntryId = nil
    offset.sourcePath = nil
    transactions.append(offset)
  }
  var filtered = document
  filtered.accounts = document.accounts.filter {
    accounts.contains($0.id) || syntheticAccounts.contains($0.id)
  }
  filtered.portfolios = selectedPortfolios
  filtered.transactions = transactions
  filtered.rawXml = nil
  filtered.plans = []
  filtered.dashboards = []
  filtered.watchlists = []
  return filtered
}

public func calculateGroupOverview(
  _ document: PortfolioDocument, group: PortfolioGroup, options: OverviewOptions
) throws -> Overview {
  guard options.portfolioId == nil, options.accountId == nil else {
    throw PortfolioCalculationError.unsupported(
      "Ein Gruppenfilter kann nicht mit einem einzelnen Konto oder Depot kombiniert werden.")
  }
  let filtered = try filteredPortfolioGroup(document, group: group)
  var result = try calculateOverview(filtered, options: options)
  let selectedAccounts = Set(group.accountIds)
  result.balances.removeAll { !selectedAccounts.contains($0.accountId) }
  return result
}
