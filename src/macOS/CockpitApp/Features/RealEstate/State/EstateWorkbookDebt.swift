import AppContracts
import AppPresentation
import Foundation
import PortfolioCore

package enum EstateWorkbookDebtSource: String, Hashable {
  case unresolved, financing, cashFlow, manual

  static let workbookChoices: [Self] = [.unresolved, .financing, .cashFlow]

  var title: String {
    switch self {
    case .unresolved: L10n.text("Leave balance open")
    case .financing: "Finanzierungsplan"
    case .cashFlow: "Jahres-Cashflow"
    case .manual: L10n.text("Manual amount")
    }
  }

  var label: String {
    self == .unresolved ? L10n.text("Balance open") : title
  }
}

extension RealEstateEntry {
  func cashFlowSource(for field: String) -> String? {
    guard number(field) != nil else { return nil }
    let key = field == "beforeTaxForecast" ? "beforeTaxSource" : "cashFlowSource"
    if values[key] == "manual" { return L10n.text("Manual amount") }
    return values["source"]
  }
}

package struct EstateWorkbookDebtChoice: Identifiable {
  package let year: String
  let financing: Decimal?
  let cashFlow: Decimal?
  package let lookupYear: String?
  package var id: String { year }

  package static func conflicts(in property: RealEstateProperty) -> [Self] {
    let financing = financingBalances(in: property)
    return property.entries.compactMap { plan in
      guard plan.kind == .annualPlan else { return nil }
      let year = String(plan.day.prefix(4))
      let cash = amount(plan.values["balance"])
      let lookup = plan.values["balanceLookupYear"]
      let sameYear = financing[year]
      let differs = sameYear.map { amount in cash.map { abs(amount - $0) >= Decimal(1) / 100 } ?? true } ?? false
      guard differs || lookup.map({ $0 != year }) == true else { return nil }
      return Self(year: year, financing: sameYear, cashFlow: cash, lookupYear: lookup)
    }.sorted { $0.year < $1.year }
  }

  package static func archived(for entry: RealEstateEntry, in property: RealEstateProperty) -> Self? {
    guard entry.kind == .annualPlan, entry.planned,
      entry.values["workbookKey"]?.hasPrefix("annual-") == true || entry.values["source"] == "Jahres-Cashflow",
      let sheet = property.sourceSheets?.first(where: { $0.id == "Jahres-Cashflow" }) else { return nil }
    let year = String(entry.day.prefix(4))
    let years = sheet.rows.first(where: { $0.id == 3 })?.cells ?? [:]
    let address = years.keys.sorted().first { years[$0] == year }
    let balances = sheet.rows.first(where: { $0.id == 36 })?.cells
    let cash = address.flatMap { heading in
      amount(balances?[String(heading.dropLast()) + "36"])
    }
    let financing = financingBalances(in: property)
    let lookup = entry.values["balanceLookupYear"]
    // Legacy archives contain cached results without formula coverage. A zero
    // beyond the known schedule may come from the template's IFERROR fallback.
    let pastSchedule = financing.keys.max().map { year > $0 } ?? false
    let missing = entry.values["balanceOutsideSchedule"] == "true" ||
      (lookup == nil && pastSchedule && cash == 0)
    return Self(year: year, financing: financing[year], cashFlow: missing ? nil : cash, lookupYear: lookup)
  }

  package func source(for entry: RealEstateEntry) -> EstateWorkbookDebtSource {
    if let value = entry.values["balanceSource"], let source = EstateWorkbookDebtSource(rawValue: value) {
      return source
    }
    guard let balance = entry.number("balance") else { return .unresolved }
    if entry.values["note"] != nil && balance == financing { return .financing }
    if balance == cashFlow { return .cashFlow }
    if balance == 0 && cashFlow == nil && financing == nil { return .unresolved }
    return .manual
  }

  func label(for entry: RealEstateEntry) -> String {
    let source = source(for: entry)
    if source == .cashFlow, let lookupYear, lookupYear != year {
      return source.label + " · " + L10n.text("Financing year %@", lookupYear)
    }
    return source.label
  }

  package func applying(_ source: EstateWorkbookDebtSource, to entry: RealEstateEntry,
    manual: Decimal? = nil
  ) -> RealEstateEntry {
    var result = entry
    let value = amount(for: source, manual: manual)
    result.values["balance"] = value.map { NSDecimalNumber(decimal: $0).stringValue }
    result.values["balanceSource"] = (value == nil ? EstateWorkbookDebtSource.unresolved : source).rawValue
    return result
  }

  func amount(for source: EstateWorkbookDebtSource, manual: Decimal? = nil) -> Decimal? {
    switch source {
    case .unresolved: nil
    case .financing: financing
    case .cashFlow: cashFlow
    case .manual: manual.flatMap { $0 >= 0 ? $0 : nil }
    }
  }

  func supports(_ source: EstateWorkbookDebtSource, manual: Decimal? = nil) -> Bool {
    source == .unresolved || amount(for: source, manual: manual) != nil
  }

  private static func financingBalances(in property: RealEstateProperty) -> [String: Decimal] {
    let rows = property.sourceSheets?.first { $0.id == "Finanzierungsplan" }?.rows ?? []
    return Dictionary(rows.compactMap { row in
      guard let year = row.cells["A\(row.id)"], year.count == 4, Int(year) != nil,
        let value = amount(row.cells["P\(row.id)"]) else { return nil }
      return (year, value)
    }, uniquingKeysWith: { first, _ in first })
  }

  private static func amount(_ raw: String?) -> Decimal? {
    guard var value = WorkbenchFormat.decimal(raw), value >= 0 else { return nil }
    var rounded = Decimal()
    NSDecimalRound(&rounded, &value, 2, .plain)
    return rounded
  }
}
