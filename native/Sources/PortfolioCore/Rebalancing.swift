import Foundation

public struct SimpleRebalancingItem: Codable, Sendable, Equatable, Identifiable {
  public var id: String { vehicleId }
  public var vehicleId: String
  public var name: String
  public var currentValue: String
  public var targetValue: String
  public var change: String
  /// PP distinguishes underdetermined proposals from unique ones.
  public var ambiguous: Bool
  public var exact: Bool
}

public struct SimpleRebalancing: Codable, Sendable, Equatable {
  public var currency: String
  public var amountToInvest: String
  public var items: [SimpleRebalancingItem]
  public var warnings: [String]
}

/// PP-compatible restricted rebalancing: one or two fully assigned vehicles per leaf,
/// no direct parent assignments, no excluded vehicles or overlapping categories.
/// The caller supplies the vehicles explicitly so no opaque PP exclusion flag is guessed.
public func calculateSimpleRebalancing(
  _ document: PortfolioDocument, taxonomyId: String, options: OverviewOptions,
  amountToInvest: String, includedVehicleIds: Set<String>
) throws -> SimpleRebalancing {
  guard let taxonomy = document.taxonomies.first(where: { $0.id == taxonomyId }) else {
    throw PortfolioCalculationError.unsupported("Taxonomie nicht gefunden.")
  }
  let amount = try decimal(amountToInvest)
  guard rounded(amount) == amount else {
    throw PortfolioCalculationError.unsupported(
      "Der Anlage- oder Entnahmebetrag muss auf Cent genau sein.")
  }
  let allocation = try calculateTaxonomyAllocation(
    document, taxonomyId: taxonomyId, options: options)
  guard
    !allocation.warnings.contains("Einige Wertpapiere oder Konten sind nur teilweise zugeordnet.")
  else {
    throw PortfolioCalculationError.unsupported(
      "Für das Rebalancing müssen alle Positionen vollständig zugeordnet sein.")
  }
  guard let totalText = allocation.totalValue, let total = try? decimal(totalText), total >= 0,
    let rootValue = allocation.items.first?.actualValue, try decimal(rootValue) == total
  else {
    throw PortfolioCalculationError.unsupported(
      "Für das Rebalancing müssen alle Positionen vollständig bewertet und zugeordnet sein.")
  }
  let byCategory = Dictionary(uniqueKeysWithValues: allocation.items.map { ($0.categoryId, $0) })
  var names: [String: String] = [:]
  for (id, name) in document.securities.map({ ($0.id, $0.name) })
    + document.accounts.map({ ($0.id, $0.name) })
  {
    guard names[id] == nil else {
      throw PortfolioCalculationError.unsupported("Anlageobjekte haben doppelte IDs.")
    }
    names[id] = name
  }
  // In this bounded two-leaf case PP can route all new money to the
  // sole included vehicle. The excluded deviation makes the proposal inexact.
  let children = taxonomy.root.children
  if taxonomy.root.assignments.isEmpty, children.count == 2,
    children.allSatisfy({ $0.children.isEmpty && $0.assignments.count == 1 }),
    let first = children.first?.assignments.first, let second = children.last?.assignments.first,
    first.vehicleId != second.vehicleId,
    try decimal(first.weight) == 10000, try decimal(second.weight) == 10000,
    includedVehicleIds.count == 1,
    let selected = children.first(where: {
      includedVehicleIds.contains($0.assignments[0].vehicleId)
    }),
    let excluded = children.first(where: {
      !includedVehicleIds.contains($0.assignments[0].vehicleId)
    }),
    let selectedRow = byCategory[selected.id], let excludedRow = byCategory[excluded.id],
    let selectedActualText = selectedRow.actualValue,
    let selectedTargetText = selectedRow.targetValue,
    let excludedActualText = excludedRow.actualValue,
    let excludedTargetText = excludedRow.targetValue,
    let selectedWeight = selected.weight, let excludedWeight = excluded.weight,
    try decimal(selectedWeight) + decimal(excludedWeight) == 10000,
    let name = names[selected.assignments[0].vehicleId]
  {
    let selectedActual = try decimal(selectedActualText)
    let excludedDifference = try decimal(excludedTargetText) - decimal(excludedActualText)
    let selectedDifference = try decimal(selectedTargetText) - selectedActual
    guard selectedDifference + excludedDifference == 0 else {
      throw PortfolioCalculationError.unsupported(
        "Zielabweichungen lassen sich nicht exakt ausgleichen.")
    }
    let item = SimpleRebalancingItem(
      vehicleId: selected.assignments[0].vehicleId, name: name,
      currentValue: decimalString(selectedActual),
      targetValue: decimalString(selectedActual + amount),
      change: decimalString(amount), ambiguous: false, exact: excludedDifference == 0)
    return SimpleRebalancing(
      currency: allocation.currency, amountToInvest: decimalString(amount),
      items: [item], warnings: allocation.warnings)
  }
  var seen: Set<String> = []
  var result: [SimpleRebalancingItem] = []
  // Java Math.round(x) rounds exact negative half-cent ties toward positive infinity.
  func javaMoneyRound(_ value: Decimal) -> Decimal {
    rounded(value + Decimal(string: "0.005")!, scale: 2, mode: .down)
  }
  func visit(_ node: Classification, _ contribution: Decimal) throws {
    guard let row = byCategory[node.id], let actualText = row.actualValue,
      let targetText = row.targetValue
    else {
      throw PortfolioCalculationError.unsupported("Klassifikation ist nicht vollständig bewertet.")
    }
    if node.children.isEmpty {
      guard (1...2).contains(node.assignments.count) else {
        throw PortfolioCalculationError.unsupported(
          "Rebalancing unterstützt derzeit ein oder zwei Anlagen je Blatt.")
      }
      let actual = try decimal(actualText)
      let target = try decimal(targetText)
      let count = node.assignments.count
      let change = javaMoneyRound((target - actual + contribution) / Decimal(count))
      for assignment in node.assignments {
        guard try decimal(assignment.weight) == 10000,
          seen.insert(assignment.vehicleId).inserted,
          includedVehicleIds.contains(assignment.vehicleId), let name = names[assignment.vehicleId]
        else {
          throw PortfolioCalculationError.unsupported(
            "Rebalancing benötigt vollständig und eindeutig zugeordnete Anlagen.")
        }
        let vehicleActual: Decimal
        if count == 1 {
          vehicleActual = actual
        } else {
          // Reuse the taxonomy valuation rules, including combined positions
          // and FX rounding, for each asset in this underdetermined leaf.
          var isolated = document
          isolated.taxonomies = [
            Taxonomy(
              id: "rebalance-isolated", name: "",
              root:
                Classification(id: "isolated-root", name: "", assignments: [assignment]))
          ]
          let values = try calculateTaxonomyAllocation(
            isolated, taxonomyId: "rebalance-isolated", options: options)
          guard let text = values.items.first?.actualValue else {
            throw PortfolioCalculationError.unsupported(
              "Ein Anlagewert ist nicht vollständig bewertet.")
          }
          vehicleActual = try decimal(text)
        }
        result.append(
          SimpleRebalancingItem(
            vehicleId: assignment.vehicleId, name: name,
            currentValue: decimalString(vehicleActual),
            targetValue: decimalString(vehicleActual + change),
            change: decimalString(change), ambiguous: count > 1, exact: true))
      }
      return
    }
    guard node.assignments.isEmpty else {
      throw PortfolioCalculationError.unsupported(
        "Direkte Zuordnungen übergeordneten Kategorien sind beim Rebalancing noch nicht unterstützt."
      )
    }
    var weights: [(Classification, Decimal)] = []
    for child in node.children {
      guard let raw = child.weight else {
        throw PortfolioCalculationError.unsupported("Ein Zielgewicht fehlt.")
      }
      let weight = try decimal(raw)
      guard weight >= 0 else {
        throw PortfolioCalculationError.unsupported("Negatives Zielgewicht.")
      }
      weights.append((child, weight))
    }
    guard weights.reduce(Decimal(0), { $0 + $1.1 }) == 10000 else {
      throw PortfolioCalculationError.unsupported("Zielgewichte müssen je Kategorie 100 % ergeben.")
    }
    for (child, weight) in weights {
      try visit(child, javaMoneyRound(contribution * weight / 10000))
    }
  }
  try visit(taxonomy.root, amount)
  guard seen == includedVehicleIds else {
    throw PortfolioCalculationError.unsupported(
      "Anlageauswahl und Taxonomie stimmen nicht überein.")
  }
  return SimpleRebalancing(
    currency: allocation.currency, amountToInvest: decimalString(amount),
    items: result.sorted { $0.vehicleId < $1.vehicleId }, warnings: allocation.warnings)
}
