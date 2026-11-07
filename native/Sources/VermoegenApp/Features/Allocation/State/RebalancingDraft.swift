import AppContracts
import AppInterface
import DesignSystem
import Foundation
import PortfolioCore

package enum RebalancingMethod: String, CaseIterable, Identifiable, Sendable {
  case general = "Allgemeiner Vorschlag"
  case simple = "Einfache Zuordnung"

  package var id: Self { self }

  package func calculate(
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
        L10n.text("The proposal contains an excluded asset. Check the selection."))
    }
    return result
  }
}

package struct RebalancingDraft: Equatable {
  package enum Direction: String, CaseIterable, Identifiable {
    case none = "Ohne Kapitalfluss"
    case deposit = "Anlagebetrag"
    case withdrawal = "Entnahme"
    package var id: Self { self }
  }

  package var method = RebalancingMethod.general
  package var direction = Direction.none
  package var amount = ""

  package func signedAmount() throws -> String {
    guard direction != .none else { return "0" }
    let value = try WorkbenchFormat.localizedDecimal(
      amount, label: L10n.text("Amount"), fractionDigits: 2)
    guard let parsed = WorkbenchFormat.decimal(value), parsed > 0 else {
      throw ViewInputError(L10n.text("Enter an amount greater than zero."))
    }
    return direction == .withdrawal ? "-" + value : value
  }

  package init(
    method: RebalancingMethod = RebalancingMethod.general, direction: Direction = Direction.none,
    amount: String = ""
  ) {
    self.method = method
    self.direction = direction
    self.amount = amount
  }
}

package func assignedRebalancingVehicles(_ category: Classification) -> Set<String> {
  category.children.reduce(into: Set(category.assignments.map(\.vehicleId))) {
    $0.formUnion(assignedRebalancingVehicles($1))
  }
}

package func rebalancingSolutionLabel(_ item: SimpleRebalancingItem) -> String {
  let uniqueness = item.ambiguous ? L10n.text("Ambiguous") : L10n.text("Unambiguous")
  return item.exact ? uniqueness : uniqueness + L10n.text(" · Deviation from Target")
}
