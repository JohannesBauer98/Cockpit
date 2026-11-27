import AppContracts
import AppPresentation
import Foundation
import PortfolioCore

/// The six sections keep independent drafts. A save changes only the current section.
@MainActor package struct EstateSetupDraft {
  let section: EstateInputSection
  private let propertyID: UUID
  private let currency: String
  let savedRows: [RealEstateEntry]
  let savedCompletion: String?
  private let initial: [RealEstateEntry]
  package var rows: [RealEstateEntry]
  var selectedID: UUID?
  var isDirty: Bool { rows != initial }

  /// Read only the inputs used by the annual schedule. A missing payment month
  /// or an unreviewed tax rate must not hide the worksheet comparison.
  var scheduleInput: RealEstateEntry? {
    guard section == .tax, var row = rows.first(where: { $0.id == selectedID }),
      row.workbookDepreciation != nil else { return nil }
    for key in ["depreciationBasis", "parkingBasis", "depreciationArea"] {
      if let value = row.values[key], !value.isEmpty {
        guard let normalized = try? WorkbenchFormat.localizedDecimal(value, label: "") else { return nil }
        row.values[key] = normalized
      }
    }
    return row
  }

  package init(_ section: EstateInputSection, property: RealEstateProperty, day: String) {
    self.section = section
    propertyID = property.id
    currency = property.currency
    let stored = section.entries(in: property)
    savedRows = stored
    savedCompletion = property.plannedConstructionEnd
    var editable = stored.map { entry in
      var row = entry
      for field in row.kind.fields where field.style == .number || field.style == .signed {
        if let amount = row.number(field.id) { row.values[field.id] = field.formattedInput(amount) }
      }
      if row.kind == .acquisition {
        row.values["completion"] = property.plannedConstructionEnd
        // Itemized inputs already represent these totals. Clearing them must not revive a stale aggregate.
        if entry.number("parkingPrice") != nil || entry.number("unitPrice") != nil {
          row.values["amount"] = nil
        }
        if ["transferTax", "notary", "registry", "broker", "otherClosing"].contains(where: { entry.number($0) != nil }) {
          row.values["fees"] = nil
        }
      }
      return row
    }
    if editable.isEmpty { editable = [Self.newRow(section, property: property, day: day)] }
    initial = editable
    rows = editable
    selectedID = stored.first(where: { !section.hasInputs($0) })?.id ?? editable.first?.id
  }

  private static func newRow(_ section: EstateInputSection, property: RealEstateProperty, day: String) -> RealEstateEntry {
    let kind = section.kind
    let planned = kind.alwaysPlanned || section == .construction || property.status == .planning
    let date = section == .rent ? property.plannedConstructionEnd ?? day : day
    var row = RealEstateEntry(kind: kind, name: kind.title, day: date, planned: planned)
    if section == .acquisition { row.values["completion"] = property.plannedConstructionEnd }
    if section == .loans { row.tracksLoanFromStart = property.isBeforeHandover(at: day) }
    if section == .tax {
      let purchase = property.confirmed(.acquisition, through: day).last ??
        property.entries.filter { $0.planned && $0.kind == .acquisition }.min { $0.day < $1.day }
      row.values["depreciationStart"] = property.handoverDay ?? property.plannedConstructionEnd
      row.values["parkingBasis"] = purchase?.values["parkingPrice"]
      if let price = purchase?.number("unitPrice"), let share = purchase?.number("buildingShare") {
        row.values["depreciationBasis"] = NSDecimalNumber(decimal: price * share / 100).stringValue
      }
      let units = property.entries.filter { $0.kind == .unit }
      if units.count == 1 { row.values["depreciationArea"] = units[0].values["area"] }
      RealEstateWorkbookDepreciation.linear3.apply(to: &row)
    }
    return row
  }

  mutating func add(property: RealEstateProperty, day: String) {
    var row = Self.newRow(section, property: property, day: day)
    if section == .equity && !rows.isEmpty { row.name = L10n.text("Additional equity contribution") }
    rows.append(row)
    selectedID = row.id
  }

  mutating func remove(_ id: UUID) {
    rows.removeAll { $0.id == id }
    if selectedID == id { selectedID = rows.first?.id }
  }

  func matches(_ property: RealEstateProperty) -> Bool {
    property.id == propertyID && property.currency == currency && savedRows == section.entries(in: property) &&
      (section != .acquisition || savedCompletion == property.plannedConstructionEnd)
  }

  func normalized(_ row: RealEstateEntry, in property: RealEstateProperty, document: PortfolioDocument) throws -> RealEstateEntry {
    if let stored = savedRows.first(where: { $0.id == row.id }), initial.first(where: { $0.id == row.id }) == row {
      return stored
    }
    return try RealEstateStore.normalize(row, in: property, document: document)
  }

  package func applying(to property: RealEstateProperty, document: PortfolioDocument, day: String) throws -> RealEstateProperty {
    guard matches(property) else {
      throw EstateInputError(L10n.text("These records changed. Reset this section to load the saved values."))
    }
    if section == .tax && savedRows.isEmpty && !isDirty {
      throw EstateInputError(L10n.text("Enter the tax assumptions before applying this section."))
    }
    var updated = property
    let kept = Set(rows.map(\.id))
    updated.entries.removeAll { $0.kind == section.kind && !kept.contains($0.id) }
    for row in rows {
      if savedRows.contains(where: { $0.id == row.id }), initial.first(where: { $0.id == row.id }) == row { continue }
      let entry: RealEstateEntry
      do { entry = try normalized(row, in: property, document: document) }
      catch {
        throw EstateInputError(L10n.text("%@ · %@", row.name.isEmpty ? section.title : row.name, error.localizedDescription))
      }
      if entry.kind == .acquisition, let original = initial.first(where: { $0.id == row.id }),
        row.values["completion"] == original.values["completion"] {
        var purchase = entry
        purchase.values["completion"] = updated.constructionCompletionDay
        updated.applySetupEntry(purchase)
      } else {
        updated.applySetupEntry(entry)
      }
    }
    if section == .construction {
      let schedule = EstateSetupSchedule(property: updated, day: day)
      if schedule.exceedsPrice { throw EstateInputError(L10n.text("The installments exceed the purchase price.")) }
    }
    return updated
  }
}

extension RealEstateProperty {
  mutating func applySetupEntry(_ draft: RealEstateEntry) {
    var row = draft
    if row.kind == .acquisition {
      let prior = plannedConstructionEnd
      constructionCompletionDay = row.values.removeValue(forKey: "completion")
      if let next = constructionCompletionDay, let prior, next != prior {
        for i in entries.indices where entries[i].kind == .rentPlan && entries[i].day == prior &&
          entries[i].values["workbookKey"] == "rent" {
          entries[i].day = next
        }
      }
    }
    if let i = entries.firstIndex(where: { $0.id == row.id }) { entries[i] = row }
    else { entries.append(row) }
  }
}

struct EstateSetupSchedule {
  let price: Decimal?
  let milestones: [RealEstateEntry]
  let scheduled: Decimal?
  let share: Decimal?
  private let knownSharesExceedPrice: Bool
  var exceedsPrice: Bool {
    if let price, let scheduled { return scheduled - price > 0.05 }
    return knownSharesExceedPrice
  }
  var complete: Bool {
    if let price, price > 0, let scheduled { return abs(price - scheduled) <= 0.05 }
    return share == 100
  }

  init(property: RealEstateProperty, day: String, milestones: [RealEstateEntry]? = nil) {
    let purchase = property.confirmed(.acquisition, through: day).last ??
      property.entries.filter { $0.kind == .acquisition && $0.planned }.min { $0.day < $1.day }
    let base = purchase?.number("amount")
    price = base
    let rows = RealEstateEntry.planningMilestones(in: milestones ?? property.entries).sorted { ($0.day, $0.name) < ($1.day, $1.name) }
    self.milestones = rows
    let amounts = rows.compactMap { $0.installmentAmount(purchasePrice: base) }
    let total = amounts.count == rows.count ? amounts.reduce(0, +) : nil
    scheduled = total
    let rates = rows.compactMap { $0.number("rate") }
    let rateTotal = rates.reduce(0, +)
    let hasFixedInstallment = rows.contains { $0.number("rate") == nil && ($0.number("amount") ?? 0) > 0 }
    knownSharesExceedPrice = rateTotal > 100 || (rateTotal == 100 && hasFixedInstallment)
    if let total, let base, base > 0 { share = total / base * 100 }
    else { share = rates.count == rows.count ? rateTotal : nil }
  }
}
