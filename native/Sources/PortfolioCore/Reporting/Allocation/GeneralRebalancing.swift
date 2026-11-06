import Foundation

/// Builds PP's taxonomy constraints and solves them using the Commons SVD and
/// fixed-sum algorithm. PP's arbitrary HashSet order can change which inexact
/// asset receives a rounding remainder; such results carry an explicit warning.
public func calculateGeneralRebalancing(
  _ document: PortfolioDocument, taxonomyId: String, options: OverviewOptions,
  amountToInvest: String, includedVehicleIds: Set<String>
) throws -> SimpleRebalancing {
  guard let taxonomy = document.taxonomies.first(where: { $0.id == taxonomyId }) else {
    throw PortfolioCalculationError.unsupported("Taxonomie nicht gefunden.")
  }
  let amount = try decimal(amountToInvest)
  guard amount == rounded(amount), abs(amount) <= Decimal(90_071_992_547_409) else {
    throw PortfolioCalculationError.unsupported(
      "Anlagebetrag muss im unterstützten Centbereich liegen.")
  }
  func cents(_ value: Decimal) throws -> Int64 {
    let n = value * 100
    guard n == rounded(n, scale: 0), abs(n) <= Decimal(9_007_199_254_740_991) else {
      throw PortfolioCalculationError.unsupported(
        "Umschichtung überschreitet den unterstützten Centbereich.")
    }
    return NSDecimalNumber(decimal: n).int64Value
  }
  func add(_ a: Int64, _ b: Int64) throws -> Int64 {
    let (sum, overflow) = a.addingReportingOverflow(b)
    guard !overflow else {
      throw PortfolioCalculationError.unsupported("Umschichtungsbetrag ist zu groß.")
    }
    return sum
  }
  let allocation = try calculateTaxonomyAllocation(
    document, taxonomyId: taxonomyId, options: options)
  let rows = Dictionary(uniqueKeysWithValues: allocation.items.map { ($0.categoryId, $0) })
  var names: [String: String] = [:]
  for (id, name) in document.securities.map({ ($0.id, $0.name) })
    + document.accounts.map({ ($0.id, $0.name) })
  {
    guard names[id] == nil else {
      throw PortfolioCalculationError.unsupported("Anlageobjekte haben doppelte IDs.")
    }
    names[id] = name
  }
  guard includedVehicleIds.isSubset(of: Set(names.keys)) else {
    throw PortfolioCalculationError.unsupported("Eine ausgewählte Anlage fehlt.")
  }
  func weight(_ text: String) throws -> Double {
    let value = try decimal(text)
    guard value == rounded(value, scale: 0), value >= 0, value <= 10000 else {
      throw PortfolioCalculationError.unsupported("Ungültiges Klassifikationsgewicht.")
    }
    return asDouble(value) / 10000
  }
  func rowDifference(_ node: Classification) throws -> Int64 {
    guard let row = rows[node.id], let target = row.targetValue, let actual = row.actualValue else {
      throw PortfolioCalculationError.unsupported("Klassifikation ist nicht vollständig bewertet.")
    }
    return try cents(decimal(target) - decimal(actual))
  }
  func canRebalance(_ node: Classification) -> Bool {
    node.assignments.contains { includedVehicleIds.contains($0.vehicleId) }
      || node.children.contains(where: canRebalance)
  }
  func descendants(_ node: Classification) -> Set<String> {
    var ids = Set(node.assignments.map(\.vehicleId))
    for child in node.children { ids.formUnion(descendants(child)) }
    return ids
  }
  var constraints: [LinearRebalancingConstraint] = []
  var classificationInexact: Set<String> = []
  func visit(
    _ node: Classification, ancestors: [String: Double], unbalanced: Int64,
    contribution: Int64, isRoot: Bool
  ) throws {
    if Task<Never, Never>.isCancelled { throw CancellationError() }
    let nodeWeight = isRoot ? 1 : try weight(node.weight ?? "")
    var accumulated = ancestors.mapValues { $0 * nodeWeight }
    for assignment in node.assignments {
      guard names[assignment.vehicleId] != nil else {
        throw PortfolioCalculationError.unsupported("Klassifikationsobjekt fehlt.")
      }
      accumulated[assignment.vehicleId, default: 0] += try weight(assignment.weight)
    }
    let active = node.children.filter(canRebalance)
    var unbalancedSum = unbalanced
    for child in node.children where !canRebalance(child) {
      unbalancedSum = try add(unbalancedSum, rowDifference(child))
    }
    var totalWeight = 0.0
    for child in active { totalWeight += try weight(child.weight ?? "") }
    if !active.isEmpty && totalWeight <= 0 {
      throw PortfolioCalculationError.unsupported("Aktive Zielgewichte ergeben null.")
    }
    for child in active {
      let ratio = try weight(child.weight ?? "") / totalWeight
      try visit(
        child, ancestors: accumulated,
        unbalanced: ppRoundCents(Double(unbalancedSum) * ratio),
        contribution: ppRoundCents(Double(contribution) * ratio), isRoot: false)
    }
    if unbalancedSum != 0 {
      for child in active { classificationInexact.formUnion(descendants(child)) }
    }
    if active.isEmpty {
      var equation: [String: Double] = [:]
      for assignment in node.assignments where includedVehicleIds.contains(assignment.vehicleId) {
        equation[assignment.vehicleId, default: 0] += try weight(assignment.weight)
      }
      for (id, value) in ancestors { equation[id, default: 0] += value * nodeWeight }
      let target = try add(add(rowDifference(node), unbalanced), contribution)
      constraints.append(LinearRebalancingConstraint(weights: equation, targetCents: target))
    }
  }
  try visit(taxonomy.root, ancestors: [:], unbalanced: 0, contribution: cents(amount), isRoot: true)
  let solution = try solvePortfolioRebalancing(constraints, totalCents: cents(amount))
  // PP can nevertheless include an excluded ancestor in its equations. Do
  // not offer a transaction against an asset the user explicitly excluded.
  guard Set(solution.keys).isSubset(of: includedVehicleIds) else {
    throw PortfolioCalculationError.unsupported(
      "Eine ausgeschlossene übergeordnete Anlage würde vom PP-Algorithmus dennoch einbezogen.")
  }
  let overview = try calculateOverview(document, options: options)
  let rateBook = try RateBook(document.exchangeRates ?? [])
  let vehicleValues = try taxonomyVehicleValues(
    document, options: options, overview: overview,
    rates: rateBook, currency: allocation.currency)
  var items: [SimpleRebalancingItem] = []
  for (id, value) in solution {
    guard let name = names[id] else {
      throw PortfolioCalculationError.unsupported("Anlageobjekt fehlt.")
    }
    let actual: Decimal
    if let wrapped = vehicleValues[id] {
      guard let known = wrapped else {
        throw PortfolioCalculationError.unsupported("Anlagewert ist nicht vollständig bewertet.")
      }
      actual = known
    } else {
      actual = 0
    }
    let current = decimalString(actual)
    let change = Decimal(value.cents) / 100
    items.append(
      SimpleRebalancingItem(
        vehicleId: id, name: name, currentValue: current,
        targetValue: decimalString(actual + change), change: decimalString(change),
        ambiguous: value.ambiguous, exact: value.exact && !classificationInexact.contains(id)))
  }
  var warnings = allocation.warnings
  if items.contains(where: { !$0.exact || $0.ambiguous }) {
    warnings.append(
      "Mehrdeutige oder ungenaue Vorschläge können wegen der Rechenreihenfolge des PP-Originals bei einzelnen Anlagen um Cent abweichen."
    )
  }
  let sum = items.reduce(Decimal(0)) { $0 + ((try? decimal($1.change)) ?? 0) }
  if sum != amount {
    warnings.append(
      "Die einzeln gerundeten Vorschläge ergeben zusammen nicht exakt den Anlagebetrag.")
  }
  return SimpleRebalancing(
    currency: allocation.currency, amountToInvest: decimalString(amount),
    items: items.sorted { $0.vehicleId < $1.vehicleId }, warnings: Array(Set(warnings)).sorted())
}
