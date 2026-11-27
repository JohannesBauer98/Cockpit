import AppContracts
import PortfolioCore

/// The checklist describes saved setup inputs. Projection warnings have their own panel.
package enum EstateInputSection: CaseIterable {
  case acquisition, rent, loans, tax, equity, construction

  package enum Status { case open, partial, recorded, notRequired }

  var kind: RealEstateKind {
    switch self {
    case .acquisition: .acquisition
    case .rent: .rentPlan
    case .loans: .loan
    case .tax: .tax
    case .equity: .capital
    case .construction: .milestone
    }
  }

  var title: String {
    switch self {
    case .loans: L10n.text("Property financing")
    case .construction: L10n.text("Construction phase")
    case .tax: L10n.text("Taxes and depreciation")
    default: kind.title
    }
  }

  var symbol: String {
    switch self {
    case .acquisition: "house"
    case .rent: "key"
    case .loans: "building.columns"
    case .tax: "doc.text"
    case .equity: "wallet.bifold"
    case .construction: "hammer"
    }
  }

  var editorTitle: String {
    switch self {
    case .acquisition: L10n.text("Enter acquisition")
    case .rent: L10n.text("Plan rental income")
    case .loans: L10n.text("Enter loan agreements")
    case .tax: L10n.text("Taxes and depreciation")
    case .equity: L10n.text("Plan equity")
    case .construction: L10n.text("Plan construction phases")
    }
  }

  func entries(in property: RealEstateProperty) -> [RealEstateEntry] {
    property.entries.filter { $0.kind == kind }.sorted {
      ($0.day, $0.name, $0.id.uuidString) < ($1.day, $1.name, $1.id.uuidString)
    }
  }

  package func status(in property: RealEstateProperty, day: String) -> Status {
    let rows = entries(in: property)
    if rows.isEmpty {
      if self == .loans && property.debtFree { return .notRequired }
      if self == .construction && property.status != .planning && property.plannedConstructionEnd == nil {
        return .notRequired
      }
      return .open
    }
    if self == .equity && !rows.contains(where: { $0.values["direction"] != "refund" }) { return .partial }
    if self == .construction && !EstateSetupSchedule(property: property, day: day).complete { return .partial }
    return rows.allSatisfy(hasInputs) ? .recorded : .partial
  }

  func hasInputs(_ row: RealEstateEntry) -> Bool {
    switch self {
    case .acquisition: (row.number("amount") ?? 0) > 0
    case .rent, .equity: row.number("amount") != nil
    case .loans: (row.number("amount") ?? 0) > 0 && row.number("rate") != nil &&
      (row.number("monthly") != nil || row.number("initial") != nil)
    case .tax: row.values["taxReviewed"] == "yes"
    case .construction: (row.number("rate") ?? 0) > 0 || (row.number("amount") ?? 0) > 0
    }
  }
}
