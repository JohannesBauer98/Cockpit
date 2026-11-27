import AppContracts
import AppPresentation
import Foundation
import PortfolioCore

@MainActor package struct RealEstateStore {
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
    do {
      try RealEstateInstallmentPayment.validateLinks(in: property)
    } catch {
      throw EstateInputError(L10n.text("Review the linked purchase payment before changing this disbursement."))
    }
    for entry in property.entries {
      if let relatedID = entry.relatedID,
        !property.entries.contains(where: { $0.id == relatedID && $0.kind == entry.kind.relationKind }) {
        throw EstateInputError(L10n.text("A related property record is missing."))
      }
      let references = ["contactID", "milestoneID", "expenseID", "recordID"]
      if references.compactMap({ entry.values[$0] }).filter({ !$0.isEmpty }).contains(where: { raw in
        !property.entries.contains { $0.id.uuidString == raw }
      }) {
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

  package static func normalize(_ entry: RealEstateEntry, in property: RealEstateProperty,
    document: PortfolioDocument
  ) throws -> RealEstateEntry {
    var entry = entry
    if entry.kind.alwaysPlanned { entry.planned = true }
    entry.name = entry.name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !entry.name.isEmpty else { throw EstateInputError(L10n.text("Enter a name.")) }
    for field in entry.kind.fields {
      entry.values[field.id] = try field.normalized(entry.values[field.id] ?? "")
    }
    if entry.kind == .acquisition {
      entry = try normalizedAcquisition(entry)
      if let completion = entry.values["completion"], completion < entry.day {
        throw EstateInputError(L10n.text("Planned completion must follow the purchase date."))
      }
    }
    for key in ["vacancy", "buildingShare", "rate", "depreciationRate"] {
      if let value = entry.number(key), [.rentPlan, .tax, .loan, .refinance, .acquisition].contains(entry.kind), value > 100 {
        throw EstateInputError(L10n.text("Percentages must be between 0 and 100."))
      }
    }
    if entry.kind == .scenario {
      if ["saleCostRate", "refinanceRate", "financeRate", "reinvestRate"]
        .contains(where: { (entry.number($0) ?? 0) > 100 }) {
        throw EstateInputError(L10n.text("Percentages must be between 0 and 100."))
      }
      if let years = entry.number("holdingYears") {
        guard let purchase = property.acquisitionDate.flatMap(WorkbenchFormat.day),
          (1...80).contains(years), years == Decimal(NSDecimalNumber(decimal: years).intValue),
          let sale = WorkbenchFormat.calendar.date(byAdding: .year,
            value: NSDecimalNumber(decimal: years).intValue, to: purchase) else {
          throw EstateInputError(L10n.text("Enter a purchase date and a holding period of 1 to 80 whole years."))
        }
        entry.day = WorkbenchFormat.iso(sale)
      }
    }
    if entry.kind == .milestone {
      guard (entry.number("rate") ?? 0) <= 100,
        entry.number("rate") != nil || entry.number("amount") != nil else {
        throw EstateInputError(L10n.text("Enter an amount or a share from 0 to 100 percent."))
      }
    }
    if entry.kind == .tax, let preset = entry.workbookDepreciation {
      preset.apply(to: &entry)
    }
    if entry.kind == .tax && entry.values["taxReviewed"] == "yes" {
      guard let month = entry.number("taxMonth"), (1...12).contains(month),
        month == Decimal(NSDecimalNumber(decimal: month).intValue),
        entry.number("rate") != nil, entry.number("depreciationBasis") != nil,
        entry.number("depreciationRate") != nil, entry.values["depreciationStart"] != nil,
        entry.workbookDepreciation != nil || ["linear", "declining"].contains(entry.values["depreciationMode"] ?? ""),
        (entry.number("parkingBasis") == nil) == (entry.number("parkingAfARate") == nil),
        ["specialBasis", "specialRate", "specialYears"].allSatisfy({ entry.values[$0] != nil }) ||
          ["specialBasis", "specialRate", "specialYears"].allSatisfy({ entry.values[$0] == nil }),
        (entry.number("parkingAfARate") ?? 0) <= 100, (entry.number("specialRate") ?? 0) <= 100,
        (entry.number("specialBasis") ?? 0) <= (entry.number("depreciationBasis") ?? 0),
        (entry.number("specialYears") ?? 0) <= 80,
        entry.number("specialYears").map({ years in
          years >= 1 && years == Decimal(NSDecimalNumber(decimal: years).intValue)
        }) ?? true
      else { throw EstateInputError(L10n.text("Complete the calculation and payment assumptions before confirming taxes.")) }
    }
    if entry.kind == .taxPayment {
      guard !entry.planned, let year = entry.number("taxYear"), (1...9999).contains(year),
        year == Decimal(NSDecimalNumber(decimal: year).intValue),
        ["payment", "refund"].contains(entry.values["direction"] ?? "")
      else { throw EstateInputError(L10n.text("Enter a whole tax year and select payment or refund.")) }
    }
    if entry.kind == .annualPlan, let previous = property.entries.first(where: { $0.id == entry.id }) {
      if entry.number("balance") != previous.number("balance") {
        let source: EstateWorkbookDebtSource = entry.number("balance") == nil ? .unresolved : .manual
        entry.values["balanceSource"] = source.rawValue
      }
      for (value, source) in [("amount", "cashFlowSource"), ("beforeTaxForecast", "beforeTaxSource")]
        where entry.number(value) != previous.number(value) {
        entry.values[source] = entry.number(value) == nil ? nil : "manual"
      }
    }
    if let end = entry.values["until"], end < entry.day {
      throw EstateInputError(L10n.text("The end date must be on or after the start date."))
    }
    if entry.kind == .lease, !entry.planned, let unitID = entry.relatedID,
      property.entries.contains(where: {
        $0.id != entry.id && $0.kind == .lease && !$0.planned && $0.relatedID == unitID
          && $0.day <= (entry.values["until"] ?? "9999-12-31")
          && entry.day <= ($0.values["until"] ?? "9999-12-31")
      }) {
      throw EstateInputError(L10n.text("A confirmed lease already covers these dates for this unit."))
    }
    if entry.kind.requiresRelation, entry.relatedID == nil {
      throw EstateInputError(L10n.text("Select the related record."))
    }
    if let relatedID = entry.relatedID,
      !property.entries.contains(where: {
        $0.id == relatedID && entry.acceptsRelation($0)
      }) {
      throw EstateInputError(L10n.text("A related property record is missing."))
    }
    if entry.kind == .balance, let loan = property.entries.first(where: { $0.id == entry.relatedID }),
      !entry.planned, entry.day < loan.day {
      throw EstateInputError(L10n.text("The balance date must be on or after the loan start date."))
    }
    if entry.kind == .draw, !entry.planned,
      let loan = property.entries.first(where: { $0.id == entry.relatedID }), entry.day < loan.day {
      throw EstateInputError(L10n.text("The disbursement date must be on or after the loan start date."))
    }
    if entry.kind == .expense,
      max((entry.number("eligible") ?? 0) + (entry.number("reserve") ?? 0),
        entry.number("deductible") ?? 0) > (entry.number("amount") ?? 0) {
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
  private static func normalizedAcquisition(_ entry: RealEstateEntry) throws -> RealEstateEntry {
    var result = entry
    let purchaseFields = ["unitPrice", "parkingPrice"]
    let feeFields = ["transferTax", "notary", "registry", "broker", "otherClosing"]
    for (fields, key) in [(purchaseFields, "amount"), (feeFields, "fees")] {
      let values = fields.compactMap(entry.number)
      if !values.isEmpty { result.values[key] = NSDecimalNumber(decimal: values.reduce(0,+)).stringValue }
    }
    guard (result.number("amount") ?? 0) > 0 else {
      throw EstateInputError(L10n.text("Enter the purchase price."))
    }
    return result
  }

}

package enum RealEstateExample {
  package static func workbook(updated: Bool = false) throws -> RealEstateProperty {
    let inputs = RealEstateSourceSheet(id: "Eingaben", rows: [
      .init(id: 1, cells: ["B1": "Immobilien-Rentabilitätsrechner"]),
      .init(id: 4, cells: ["C4": "Example project"]),
      .init(id: 6, cells: ["C6": "46266"]), .init(id: 7, cells: ["C7": "46631"]),
      .init(id: 13, cells: ["C13": "400000"]), .init(id: 16, cells: ["C16": "60"]),
      .init(id: 30, cells: ["C30": "240000"]), .init(id: 42, cells: ["C42": "140000"]),
      .init(id: 61, cells: ["C61": "820"]), .init(id: 62, cells: ["C62": "90"])
    ])
    let financing = RealEstateSourceSheet(id: "Finanzierungsplan", rows: [
      .init(id: 5, cells: ["A5": "2026", "P5": "380000"]),
      .init(id: 6, cells: ["A6": "2027", "P6": "372000"]),
      .init(id: 7, cells: ["A7": "2028", "P7": "363000"])
    ])
    let cashFlow = RealEstateSourceSheet(id: "Jahres-Cashflow", rows: [
      .init(id: 3, cells: ["C3": "2028", "D3": "2029", "E3": "2030"]),
      .init(id: 7, cells: ["C7": "10920", "D7": "11000", "E7": "0"]),
      .init(id: 26, cells: ["B26": "Cashflow vor Steuern", "C26": "-700", "D26": "-600", "E26": "0"]),
      .init(id: 29, cells: ["C29": "-1000", "D29": "-1000", "E29": "0"]),
      .init(id: 30, cells: ["C30": "-300", "D30": "-300", "E30": "0"]),
      .init(id: 31, cells: ["B31": "Free Cashflow (nach Steuern & Tilgung)",
        "C31": updated ? "2400" : "2300", "D31": "1600", "E31": "0"]),
      .init(id: 36, cells: ["C36": "372000", "D36": "363000", "E36": "0"]),
      .init(id: 37, cells: ["C37": "400000", "D37": "400000", "E37": "400000"])
    ])
    let rent = RealEstateSourceSheet(id: "Mietverlauf", rows: [.init(id: 6, cells: ["B6": "2029"])])
    let actual = RealEstateSourceSheet(id: "Jahres-Cashflow-Ist", rows: [
      .init(id: 3, cells: ["C3": "2028"]), .init(id: 7, cells: ["C7": "12000"])
    ])
    let formulas = Dictionary(uniqueKeysWithValues: ["C", "D", "E"].map { column in
      (column + "36", "IFERROR(INDEX(Finanzierungsplan!$P$5:$P$7,\(column)$3-YEAR(Eingaben!$C$7)+1),0)")
    })
    return try RealEstateWorkbook.map(sheets: [inputs, financing, cashFlow, rent, actual],
      filename: "Example property.xlsx", debtFormulas: formulas)
  }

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
      e(.maintenance, "Replace radiator valve", "2026-11-15",
        ["amount": "180", "status": "ordered"], related: unit.id),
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
      e(.unit, "Apartment 1", "2027-09-01", ["area": "64", "rooms": "2.5"], plan: true),
      e(.rentPlan, "Rent assumptions", "2027-09-01", ["amount": "800", "parking": "150", "vacancy": "2"], plan: true),
      e(.annualPlan, "2027 forecast", "2027-12-31", ["amount": "-1222.95", "rent": "3724"], plan: true),
      e(.annualPlan, "2028 forecast", "2028-12-31", ["amount": "3786.32", "rent": "11339.58", "value": "430000",
        "balance": "415729.80", "cashFlowBasis": "afterTaxes", "principalBasis": "included",
        "beforeTaxForecast": "-11409.42"], plan: true),
      e(.annualPlan, "2036 forecast", "2036-12-31", ["value": "430000", "balance": "322320.77"], plan: true),
      e(.milestone, "Groundwork", "2026-11-01", ["amount": "107500", "rate": "25"], plan: true),
      e(.milestone, "Shell and roof", "2027-04-01", ["amount": "120400", "rate": "28"], plan: true),
      e(.milestone, "Interior finishing", "2027-12-01", ["amount": "79550", "rate": "18.5"], plan: true),
      e(.milestone, "Completion", "2027-09-01", ["amount": "122550", "rate": "28.5"], plan: true),
      e(.loan, "Bank", "2026-09-01", ["amount": "280000", "rate": "3.86"], plan: true),
      e(.loan, "KfW", "2026-09-01", ["amount": "150000", "rate": "2.58"], plan: true)
    ], constructionCompletionDay: "2027-09-01")
    document.realEstate = [owned, paid, plan]
  }
}

