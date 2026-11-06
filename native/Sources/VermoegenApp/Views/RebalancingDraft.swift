import Foundation
import PortfolioCore

enum RebalancingMethod: String, CaseIterable, Identifiable, Sendable {
  case general = "Allgemeiner Vorschlag"
  case simple = "Einfache Zuordnung"

  var id: Self { self }

  func calculate(
    document: PortfolioDocument, taxonomyId: String, options: OverviewOptions,
    amount: String, included: Set<String>
  ) throws -> SimpleRebalancing {
    let result: SimpleRebalancing
    switch self {
    case .general:
      result = try calculateGeneralRebalancing(
        document, taxonomyId: taxonomyId, options: options,
        amountToInvest: amount, includedVehicleIds: included)
    case .simple:
      result = try calculateSimpleRebalancing(
        document, taxonomyId: taxonomyId, options: options,
        amountToInvest: amount, includedVehicleIds: included)
    }
    guard result.items.allSatisfy({ included.contains($0.vehicleId) }) else {
      throw ViewInputError(
        L10n.text("Der Vorschlag enthält eine ausgeschlossene Anlage. Prüfe die Auswahl."))
    }
    return result
  }
}

struct RebalancingDraft: Equatable {
  enum Direction: String, CaseIterable, Identifiable {
    case none = "Ohne Kapitalfluss"
    case deposit = "Anlagebetrag"
    case withdrawal = "Entnahme"
    var id: Self { self }
  }

  var method = RebalancingMethod.general
  var direction = Direction.none
  var amount = ""

  func signedAmount() throws -> String {
    guard direction != .none else { return "0" }
    let value = try WorkbenchFormat.localizedDecimal(
      amount, label: L10n.text("Betrag"), fractionDigits: 2)
    guard let parsed = WorkbenchFormat.decimal(value), parsed > 0 else {
      throw ViewInputError(L10n.text("Gib einen Betrag größer als null ein."))
    }
    return direction == .withdrawal ? "-" + value : value
  }
}

func assignedRebalancingVehicles(_ category: Classification) -> Set<String> {
  category.children.reduce(into: Set(category.assignments.map(\.vehicleId))) {
    $0.formUnion(assignedRebalancingVehicles($1))
  }
}

func rebalancingSolutionLabel(_ item: SimpleRebalancingItem) -> String {
  let uniqueness = item.ambiguous ? L10n.text("Mehrdeutig") : L10n.text("Eindeutig")
  return item.exact ? uniqueness : uniqueness + L10n.text(" · Zielabweichung")
}
