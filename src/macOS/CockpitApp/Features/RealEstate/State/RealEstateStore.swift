import AppContracts
import AppPresentation
import Foundation
import PortfolioCore

@MainActor struct RealEstateStore {
  let document: any DocumentEditing

  func save(_ property: RealEstateProperty, expected: DocumentStamp) async throws -> Bool {
    guard document.databaseReady, expected == DocumentStamp(document) else {
      throw EstateInputError(L10n.text("The portfolio changed. Reopen the editor and try again."))
    }
    var updated = document.document
    var properties = updated.realEstate ?? []
    guard property.sourceName == nil || !properties.contains(where: {
      $0.id != property.id && $0.sourceSheets != nil && $0.sourceSheets == property.sourceSheets
    }) else { throw EstateInputError(L10n.text("This workbook is already in the portfolio.")) }
    for entry in property.entries {
      if let relatedID = entry.relatedID,
        !property.entries.contains(where: { $0.id == relatedID && $0.kind == entry.kind.relationKind }) {
        throw EstateInputError(L10n.text("A related property record is missing."))
      }
      if let transactionID = entry.transactionID {
        let duplicates = properties.filter { $0.id != property.id }.flatMap(\.entries)
          + property.entries.filter { $0.id != entry.id }
        if duplicates.contains(where: { $0.transactionID == transactionID }) {
          throw EstateInputError(L10n.text("That account transaction is already assigned."))
        }
      }
    }
    if let index = properties.firstIndex(where: { $0.id == property.id }) { properties[index] = property }
    else { properties.append(property) }
    updated.realEstate = properties
    return await document.saveDocumentInBackground(
      updated, description: L10n.text("Update real estate"), statusMessage: L10n.text("Property saved"),
      expected: expected)
  }

  static func normalize(_ entry: RealEstateEntry, in property: RealEstateProperty,
    document: PortfolioDocument
  ) throws -> RealEstateEntry {
    var entry = entry
    entry.name = entry.name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !entry.name.isEmpty else { throw EstateInputError(L10n.text("Enter a name.")) }
    for field in entry.kind.fields {
      entry.values[field.id] = try field.normalized(entry.values[field.id] ?? "")
    }
    if let end = entry.values["until"], end < entry.day {
      throw EstateInputError(L10n.text("The end date must be on or after the start date."))
    }
    if entry.kind.requiresRelation, entry.relatedID == nil {
      throw EstateInputError(L10n.text("Select the related record."))
    }
    if entry.kind == .expense,
      (entry.number("eligible") ?? 0) + (entry.number("reserve") ?? 0) > (entry.number("amount") ?? 0) {
      throw EstateInputError(L10n.text("The cost portions exceed the payment amount."))
    }
    if let day = entry.number("dueDay"), day < 1 || day > 31 || day != Decimal(NSDecimalNumber(decimal: day).intValue) {
      throw EstateInputError(L10n.text("Enter a due day from 1 to 31."))
    }
    if let month = entry.values["period"], entry.kind == .rent,
      month.range(of: #"^\d{4}-(0[1-9]|1[0-2])$"#, options: .regularExpression) == nil {
      throw EstateInputError(L10n.text("Enter a rent month as YYYY-MM."))
    }
    if entry.planned { entry.transactionID = nil }
    if !entry.hasCurrentLink(in: document, currency: property.currency) {
      throw EstateInputError(L10n.text("The selected transaction must match date, currency and amount."))
    }
    let uniqueAtDay: [RealEstateKind] = [.valuation, .balance, .rentChange]
    if uniqueAtDay.contains(entry.kind), !entry.planned,
      property.entries.contains(where: {
        $0.id != entry.id && $0.kind == entry.kind && $0.relatedID == entry.relatedID
          && $0.day == entry.day && !$0.planned
      }) {
      throw EstateInputError(L10n.text("Edit the existing confirmed record for this date."))
    }
    return entry
  }
}

package enum RealEstateExample {
  package static func add(to document: inout PortfolioDocument) {
    func e(_ k: RealEstateKind, _ name: String, _ day: String, _ values: [String: String],
      related: UUID? = nil, plan: Bool = false
    ) -> RealEstateEntry {
      RealEstateEntry(kind: k, name: name, day: day, planned: plan, values: values, relatedID: related)
    }
    let loan = e(.loan, "Bank mortgage", "2023-01-01", ["amount": "175000", "rate": "3.25", "monthly": "850", "fixedUntil": "2030-12-31"])
    let unit = e(.unit, "Apartment 4", "2023-01-01", ["area": "72", "rooms": "3"])
    let lease = e(.lease, "RH-04", "2024-01-01", ["amount": "950", "utilities": "150", "dueDay": "3"], related: unit.id)
    let owned = RealEstateProperty(name: "Rosenhof · Wohnung 4", category: "Apartment", entries: [
      unit, lease, loan,
      e(.valuation, "Appraisal", "2025-10-31", ["amount": "300000"]),
      e(.valuation, "Owner estimate", "2026-10-31", ["amount": "310000"]),
      e(.balance, "September statement", "2026-09-30", ["amount": "158820"], related: loan.id),
      e(.payment, "October instalment", "2026-10-30", ["amount": "420", "interest": "430"], related: loan.id),
      e(.rent, "October rent", "2026-10-05", ["amount": "950", "utilities": "150", "period": "2026-10"], related: lease.id),
      e(.expense, "October building costs", "2026-10-12", ["amount": "240", "eligible": "150", "reserve": "40"])
    ])
    let paidLease = e(.lease, "AS-02", "2024-01-01", ["amount": "720", "utilities": "110"])
    let paid = RealEstateProperty(name: "Altstadt · Wohnung 2", category: "Apartment", debtFree: true, entries: [
      e(.valuation, "Appraisal", "2026-10-31", ["amount": "240000"]),
      paidLease,
      e(.rent, "October rent", "2026-10-05", ["amount": "720", "utilities": "110", "period": "2026-10"], related: paidLease.id),
      e(.expense, "October building costs", "2026-10-12", ["amount": "190"])
    ])
    let plan = RealEstateProperty(name: "Example new build", category: "Apartment", status: .planning, entries: [
      e(.rentPlan, "Rent assumptions", "2027-09-01", ["amount": "800", "parking": "150", "vacancy": "2"], plan: true),
      e(.annualPlan, "2027 forecast", "2027-12-31", ["amount": "-1222.95", "rent": "3724"], plan: true),
      e(.loan, "Bank", "2026-09-01", ["amount": "280000", "rate": "3.86"], plan: true),
      e(.loan, "KfW", "2026-09-01", ["amount": "150000", "rate": "2.58"], plan: true)
    ])
    document.realEstate = [owned, paid, plan]
  }
}

