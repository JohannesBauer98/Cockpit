import AppContracts
import AppPresentation
import Foundation
import PortfolioCore

package struct EstateActivation {
  package var acquisitionDay: String
  package var handoverDay: String
  package var price: String
  package var marketValue: String
  package var debtFree: Bool
  package var balances: [UUID: String] = [:]
  package var selectedUnits: Set<UUID>
  package var leaseUnit: UUID?
  package var leaseDay: String
  package var leaseRent: String
  package var leaseParking: String
  let original: RealEstateProperty

  package init(property: RealEstateProperty, day: String) {
    original = property
    let acquisitions = property.entries.filter { $0.kind == .acquisition }
    let acquisition = acquisitions.first { !$0.planned } ?? acquisitions.first
    acquisitionDay = min(day, acquisition?.day ?? day)
    handoverDay = max(acquisitionDay, min(day, property.plannedConstructionEnd ?? day))
    price = acquisition?.values["amount"] ?? ""
    marketValue = ""
    debtFree = property.debtFree
    selectedUnits = Set(property.entries.filter { $0.kind == .unit && $0.planned }.map(\.id))
    let rent = property.entries.first { $0.kind == .rentPlan }
    leaseDay = max(handoverDay, rent?.day ?? handoverDay)
    leaseRent = rent?.values["amount"] ?? ""
    leaseParking = rent?.values["parking"] ?? ""
  }

  var loans: [RealEstateEntry] {
    original.entries.filter { $0.kind == .loan && $0.day <= handoverDay }
  }

  func balanceAtHandover(for loan: RealEstateEntry, in document: PortfolioDocument?) -> Decimal? {
    var confirmedLoan = loan
    confirmedLoan.planned = false
    return original.balance(for: confirmedLoan, at: handoverDay, in: document)
  }

  package func prepare(through today: String, in document: PortfolioDocument? = nil) throws -> RealEstateProperty {
    guard original.status == .planning else { throw EstateInputError(L10n.text("Only a planned property can be activated.")) }
    guard let acquisition = WorkbenchFormat.day(acquisitionDay), WorkbenchFormat.iso(acquisition) == acquisitionDay,
      let handover = WorkbenchFormat.day(handoverDay), WorkbenchFormat.iso(handover) == handoverDay,
      acquisitionDay <= handoverDay, handoverDay <= today else {
      throw EstateInputError(L10n.text("Enter an acquisition and handover date through today, in that order."))
    }
    let price = try WorkbenchFormat.localizedDecimal(self.price, label: L10n.text("Purchase price"))
    let marketValue = try WorkbenchFormat.localizedDecimal(self.marketValue, label: L10n.text("Full market value"))
    guard !debtFree || !loans.contains(where: { !$0.planned || original.hasConfirmedPrincipal(for: $0, through: handoverDay) }),
      debtFree || !loans.isEmpty else {
      throw EstateInputError(L10n.text("Confirm debt-free status or enter each applicable loan balance."))
    }
    var result = original
    result.status = .owned
    result.handoverDay = handoverDay
    result.debtFree = debtFree

    if let existing = result.entries.first(where: { $0.kind == .acquisition && !$0.planned }) {
      guard existing.day == acquisitionDay, existing.number("amount") == WorkbenchFormat.decimal(price) else {
        throw EstateInputError(L10n.text("Use the recorded acquisition date and price."))
      }
    } else if let i = result.entries.firstIndex(where: { $0.kind == .acquisition }) {
      result.entries[i].planned = false
      result.entries[i].day = acquisitionDay
      result.entries[i].values["amount"] = price
    } else {
      result.entries.append(.init(kind: .acquisition, name: L10n.text("Acquisition"),
        day: acquisitionDay, values: ["amount": price]))
    }
    append(.valuation, amount: marketValue, to: &result)

    if !debtFree {
      for loan in loans {
        guard let index = result.entries.firstIndex(where: { $0.id == loan.id }) else { continue }
        result.entries[index].planned = false
        let entered = WorkbenchFormat.trimmed(balances[loan.id] ?? "")
        if !entered.isEmpty || balanceAtHandover(for: loan, in: document) == nil {
          let balance = try WorkbenchFormat.localizedDecimal(entered, label: loan.name + " · " + L10n.text("Outstanding debt"))
          append(.balance, amount: balance, loanID: loan.id, to: &result)
        }
      }
    }
    for index in result.entries.indices where result.entries[index].kind == .unit &&
      result.entries[index].planned && selectedUnits.contains(result.entries[index].id) {
      result.entries[index].planned = false
      result.entries[index].day = handoverDay
    }
    if let leaseUnit {
      guard WorkbenchFormat.day(leaseDay).map({ WorkbenchFormat.iso($0) == leaseDay }) == true,
        let unit = result.entries.first(where: { $0.id == leaseUnit && $0.kind == .unit && !$0.planned }),
        leaseDay >= max(handoverDay, unit.day),
        !result.entries.contains(where: { $0.kind == .lease && !$0.planned && $0.relatedID == leaseUnit &&
          ($0.values["until"].map { $0 >= leaseDay } ?? true) })
      else { throw EstateInputError(L10n.text("Choose an active unit and a lease date without an existing contract.")) }
      let rent = try WorkbenchFormat.localizedDecimal(leaseRent, label: L10n.text("Base rent"))
      let parking = try EstateField("parking", "Parking rent", .number).normalized(leaseParking)
      var values = ["amount": rent]
      values["parking"] = parking
      result.entries.append(.init(kind: .lease, name: L10n.text("Lease"), day: leaseDay, values: values, relatedID: leaseUnit))
    }
    return result
  }

  private func append(_ kind: RealEstateKind, amount: String, loanID: UUID? = nil, to property: inout RealEstateProperty) {
    if let index = property.entries.firstIndex(where: {
      $0.kind == kind && !$0.planned && $0.day == handoverDay && $0.relatedID == loanID
    }) {
      property.entries[index].values["amount"] = amount
    } else {
      property.entries.append(.init(kind: kind, name: kind.title, day: handoverDay,
        values: ["amount": amount], relatedID: loanID))
    }
  }
}
