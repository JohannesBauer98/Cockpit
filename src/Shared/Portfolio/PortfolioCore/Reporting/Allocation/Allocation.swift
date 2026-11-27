import Foundation

public struct CategoryAllocation: Codable, Sendable, Equatable, Identifiable {
  public var id: String { categoryId }
  public var categoryId: String
  public var name: String
  public var depth: Int
  public var actualValue: String?
  public var targetValue: String?
  public var difference: String?
  public var actualPercent: Double?
  public var targetPercent: Double?
}
public struct TaxonomyAllocation: Codable, Sendable, Equatable {
  public var currency: String
  public var totalValue: String?
  public var items: [CategoryAllocation]
  public var warnings: [String]
  fileprivate var storedUnassignedPositions: [UnassignedTaxonomyPosition]?
  public var unassignedPositions: [UnassignedTaxonomyPosition] { storedUnassignedPositions ?? [] }
  public var unassignedValue: String?

  private enum CodingKeys: String, CodingKey {
    case currency, totalValue, items, warnings, unassignedValue
    case storedUnassignedPositions = "unassignedPositions"
  }
}

public struct UnassignedTaxonomyPosition: Codable, Sendable, Equatable, Identifiable {
  public enum Kind: String, Codable, Sendable { case account, security }

  public let id: String
  public let name: String
  public let kind: Kind
  /// The unassigned proportion of the position, in hundredths of a percent.
  public let remainingWeight: String
  /// Value of that proportion in the report currency, if the position can be valued.
  public let value: String?
}

func taxonomyVehicleValues(
  _ document: PortfolioDocument, options: OverviewOptions, overview: Overview, rates: RateBook,
  currency: String
) throws -> [String: Decimal?] {
  var vehicles: [String: Decimal?] = [:]
  for account in overview.balances {
    let amount = try decimal(account.balance)
    if amount == 0 {
      vehicles[account.accountId] = 0
    } else if let r = rates.rate(account.currency, currency, options.date) {
      vehicles[account.accountId] = halfDown(amount * r, scale: 2)
    } else {
      vehicles[account.accountId] = .some(nil)
    }
  }
  var lastBySecurity: [String: Transaction] = [:]
  for t in document.transactions
  where t.ownerType == "portfolio" && localDay(t.date) <= options.date
    && (options.portfolioId == nil || t.ownerId == options.portfolioId)
  {
    guard let sid = t.securityId else { continue }
    if let old = lastBySecurity[sid] {
      if try isLaterTransaction(t, old) { lastBySecurity[sid] = t }
    } else {
      lastBySecurity[sid] = t
    }
  }
  let securities = Dictionary(uniqueKeysWithValues: document.securities.map { ($0.id, $0) })
  var grouped: [String: (String, Decimal, String?)] = [:]
  for h in overview.holdings {
    let q = try decimal(h.shares)
    if var row = grouped[h.securityId] {
      row.1 += q
      grouped[h.securityId] = row
    } else {
      guard let s = securities[h.securityId] else { continue }
      let (price, _) = try valuationQuote(
        s, options.date, last: lastBySecurity[h.securityId], rates: rates)
      grouped[h.securityId] = (h.currency, q, price?.value)
    }
  }
  for (id, row) in grouped {
    if let price = row.2, let rate = rates.rate(row.0, currency, options.date) {
      vehicles[id] = halfDown(rounded(row.1 * (try decimal(price))) * rate, scale: 2)
    } else {
      vehicles[id] = .some(nil)
    }
  }
  return vehicles
}

/// Target weights are relative to each parent; actual assignments are weighted fractions of each vehicle.
public func calculateTaxonomyAllocation(
  _ document: PortfolioDocument, taxonomyId: String, options: OverviewOptions
) throws -> TaxonomyAllocation {
  guard let taxonomy = document.taxonomies.first(where: { $0.id == taxonomyId }) else {
    throw PortfolioCalculationError.unsupported("Taxonomie nicht gefunden.")
  }
  let overview = try calculateOverview(document, options: options)
  return try calculateTaxonomyAllocation(document, taxonomy: taxonomy, options: options, overview: overview,
    rates: RateBook(document.exchangeRates ?? []))
}

func calculateTaxonomyAllocation(_ document: PortfolioDocument, taxonomy: Taxonomy, options: OverviewOptions,
  overview: Overview, rates: RateBook
) throws -> TaxonomyAllocation {
  let currency = options.currency ?? document.baseCurrency
  var warnings = overview.warnings
  let vehicles = try taxonomyVehicleValues(
    document, options: options, overview: overview,
    rates: rates, currency: currency)
  var weights: [String: Decimal] = [:]
  let total = try overview.totalValue.map(decimal)
  var seen: Set<String> = []
  var items: [CategoryAllocation] = []
  var directActual: [String: Decimal?] = [:]
  var itemIndices: [String: Int] = [:]
  func visit(_ node: Classification, _ depth: Int, _ targetFraction: Decimal?) throws -> Decimal? {
    guard !node.id.isEmpty, seen.insert(node.id).inserted else {
      throw PortfolioCalculationError.unsupported("Taxonomie enthält doppelte Klassifikations-IDs.")
    }
    let index = items.count
    itemIndices[node.id] = index
    items.append(
      CategoryAllocation(
        categoryId: node.id, name: node.name, depth: depth, actualValue: nil, targetValue: nil,
        difference: nil, actualPercent: nil,
        targetPercent: targetFraction.map { asDouble($0 * 100) }))
    var actual: Decimal = 0
    var known = true
    for assignment in node.assignments {
      let weight = try decimal(assignment.weight)
      guard weight >= 0 else {
        throw PortfolioCalculationError.unsupported("Negative Zuordnungsgewichtung.")
      }
      weights[assignment.vehicleId, default: 0] += weight
      if let wrapped = vehicles[assignment.vehicleId] {
        if let value = wrapped { actual += rounded(value * weight / 10000) } else { known = false }
      } else if document.securities.contains(where: { $0.id == assignment.vehicleId })
        || document.accounts.contains(where: { $0.id == assignment.vehicleId })
      {
        continue
      } else {
        known = false
        warnings.append("Klassifikationsobjekt \(assignment.vehicleId) fehlt.")
      }
    }
    directActual[node.id] = .some(known ? actual : nil)
    var sumWeights: Decimal = 0
    var allWeights = true
    for child in node.children {
      let fraction: Decimal?
      if let w = child.weight {
        let weight = try decimal(w)
        if weight < 0 { throw PortfolioCalculationError.unsupported("Negative Zielgewichtung.") }
        sumWeights += weight
        fraction = targetFraction.map { $0 * weight / 10000 }
      } else {
        allWeights = false
        fraction = nil
        warnings.append("Zielgewicht für \(child.name) fehlt.")
      }
      if let v = try visit(child, depth + 1, fraction) { actual += v } else { known = false }
    }
    if !node.children.isEmpty && allWeights && sumWeights != 10000 {
      warnings.append("Die Zielgewichte unter \(node.name) ergeben nicht 100 %.")
    }
    let actualValue: Decimal? = known ? actual : nil
    let target: Decimal? =
      if let total, let targetFraction { rounded(total * targetFraction) } else { nil }
    let diff: Decimal? = if let actualValue, let target { actualValue - target } else { nil }
    items[index].actualValue = actualValue.map(decimalString)
    items[index].targetValue = target.map(decimalString)
    items[index].difference = diff.map(decimalString)
    items[index].actualPercent = actualValue.flatMap { a in
      total.flatMap { $0 == 0 ? nil : asDouble(a / $0 * 100) }
    }
    return actualValue
  }
  let rootActual = try visit(taxonomy.root, 0, 1)
  // PP distributes only assigned capital and removes a parent's direct assignments
  // before allocating the remainder to its children, rounding each level in cents.
  func applyTargets(_ node: Classification, _ target: Decimal?) throws {
    guard let index = itemIndices[node.id] else { return }
    items[index].targetValue = target.map(decimalString)
    items[index].targetPercent = target.flatMap { t in
      rootActual.flatMap { $0 == 0 ? nil : asDouble(t / $0 * 100) }
    }
    let actual = try items[index].actualValue.map(decimal)
    items[index].difference =
      if let actual, let target { decimalString(actual - target) } else { nil }
    let direct = directActual[node.id] ?? nil
    for child in node.children {
      let childTarget: Decimal?
      if let target, let direct, let weight = child.weight {
        childTarget = rounded((target - direct) * (try decimal(weight)) / 10000)
      } else {
        childTarget = nil
      }
      try applyTargets(child, childTarget)
    }
  }
  try applyTargets(taxonomy.root, rootActual)
  for (id, weight) in weights where weight > 10000 {
    warnings.append("Klassifikationszuordnungen für \(id) überschreiten 100 %.")
  }
  if vehicles.contains(where: { key, value in (value ?? 0) != 0 && (weights[key] ?? 0) < 10000 }) {
    warnings.append("Einige Wertpapiere oder Konten sind nur teilweise zugeordnet.")
  }
  var unassigned: [UnassignedTaxonomyPosition] = []
  var unassignedValue: Decimal? = 0
  func addUnassigned(_ id: String, name: String, kind: UnassignedTaxonomyPosition.Kind) {
    let remaining = 10000 - (weights[id] ?? 0)
    guard remaining > 0, let position = vehicles[id], position != .some(0) else { return }
    let amount = position.map { rounded($0 * remaining / 10000) }
    unassigned.append(UnassignedTaxonomyPosition(id: id, name: name, kind: kind,
      remainingWeight: decimalString(remaining), value: amount.map(decimalString)))
    unassignedValue = amount.flatMap { value in unassignedValue.map { $0 + value } }
  }
  for account in overview.balances { addUnassigned(account.accountId, name: account.name, kind: .account) }
  var reportedSecurities: Set<String> = []
  for holding in overview.holdings where reportedSecurities.insert(holding.securityId).inserted {
    addUnassigned(holding.securityId, name: holding.name, kind: .security)
  }
  return TaxonomyAllocation(
    currency: currency, totalValue: overview.totalValue, items: items,
    warnings: Array(Set(warnings)).sorted(), storedUnassignedPositions: unassigned,
    unassignedValue: unassignedValue.map(decimalString))
}
