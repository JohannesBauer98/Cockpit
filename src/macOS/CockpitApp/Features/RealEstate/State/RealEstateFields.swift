import AppContracts
import AppPresentation
import Foundation
import PortfolioCore

func estateRecordStatusTitle(_ key: String) -> String {
  switch key {
  case "active": L10n.text("Active")
  case "ended": L10n.text("Ended")
  case "planned", "scheduled": L10n.text("Planned")
  case "upcoming": L10n.text("Upcoming start")
  case "confirmed": L10n.text("Confirmed")
  case "settled": L10n.text("Paid off")
  case "undrawn": L10n.text("No drawdown recorded")
  case "rented": L10n.text("Rented")
  case "vacant": L10n.text("Vacancy")
  case "owner": L10n.text("Owner use")
  case "ordered": L10n.text("Commissioned")
  case "completed": L10n.text("Completed")
  case "overdue": L10n.text("Overdue")
  case "unknown": L10n.text("Unknown")
  default: key
  }
}

package enum RealEstateSection: String, CaseIterable, Identifiable, Sendable {
  case inventory, units, rental, journal, financing, construction, values, cashFlow
  package var id: Self { self }

  package var title: String {
    switch self {
    case .inventory: L10n.text("Property holdings")
    case .units: L10n.text("Units")
    case .rental: L10n.text("Rental management")
    case .journal: L10n.text("Property journal")
    case .financing: L10n.text("Property financing")
    case .construction: L10n.text("Construction phase")
    case .values: L10n.text("Valuations")
    case .cashFlow: L10n.text("Cash flow")
    }
  }

  var subtitle: String {
    switch self {
    case .units: "Use and condition by property"
    case .rental: "Leases and incoming payments"
    case .journal: "Property payments and linked account transactions"
    case .financing: "Agreements, confirmed balances and available credit"
    case .construction: "Installments, payments and loan drawdowns"
    case .values: "Recorded market values and their sources"
    case .cashFlow: "Recorded cash flows for the selected properties"
    case .inventory: ""
    }
  }

  package var icon: String {
    switch self {
    case .inventory: "house"
    case .units: "building.2"
    case .rental: "key"
    case .journal: "list.bullet.rectangle"
    case .financing: "building.columns"
    case .construction: "hammer"
    case .values: "chart.line.uptrend.xyaxis"
    case .cashFlow: "arrow.left.arrow.right"
    }
  }

  var kinds: [RealEstateKind] {
    switch self {
    case .inventory: [.acquisition, .sale]
    case .units: [.unit, .maintenance]
    case .rental: [.lease, .contact, .rentChange, .vacancy, .deposit]
    case .journal: [.rent, .expense, .refund, .settlement, .payment, .payoff, .draw,
      .constructionInterest, .reserve, .taxPayment, .purchasePayment, .recurring]
    case .financing: [.loan, .balance, .payment, .draw, .payoff, .refinance]
    case .construction: [.milestone, .purchasePayment, .draw, .constructionInterest]
    case .values: [.valuation]
    case .cashFlow: []
    }
  }
}

struct EstateField: Identifiable {
  enum Style { case text, number, signed, date, direction }
  let id: String
  let label: String
  let style: Style
  let required: Bool

  init(_ id: String, _ label: String, _ style: Style = .text, required: Bool = false) {
    self.id = id
    self.label = label
    self.style = style
    self.required = required
  }

  var isInteger: Bool {
    ["fixedYears", "interestOnly", "years", "commitmentFreeMonths", "taxYear"].contains(id)
  }

  func formattedInput(_ amount: Decimal) -> String {
    if isInteger { return NSDecimalNumber(decimal: amount).stringValue }
    return amount.formatted(.number.grouping(.never).precision(.fractionLength(2...8)).locale(WorkbenchFormat.locale))
  }

  func normalized(_ raw: String) throws -> String? {
    let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    if text.isEmpty {
      if required { throw EstateInputError(L10n.text("Enter a value for %@.", L10n.text(label))) }
      return nil
    }
    switch style {
    case .number, .signed:
      let negative = style == .signed && text.hasPrefix("-")
      let unsigned = negative ? String(text.dropFirst()) : text
      let value = try WorkbenchFormat.localizedDecimal(unsigned, label: L10n.text(label))
      return negative ? "-" + value : value
    case .date:
      guard let day = WorkbenchFormat.day(text), WorkbenchFormat.iso(day) == text else {
        throw EstateInputError(L10n.text("Use YYYY-MM-DD for %@.", L10n.text(label)))
      }
      return text
    default: return text
    }
  }
}

struct EstateInputError: LocalizedError {
  let errorDescription: String?
  init(_ description: String) { errorDescription = description }
}

extension RealEstateStatus {
  var title: String {
    switch self {
    case .planning: L10n.text("In planning")
    case .owned: L10n.text("Owned")
    case .sold: L10n.text("Sold")
    case .archived: L10n.text("Archived")
    }
  }
}

extension RealEstateKind {
  static let cashPaymentKinds: [Self] = [.rent, .expense, .refund, .settlement, .payment, .constructionInterest, .reserve]

  var paymentEditorTitle: String {
    switch self {
    case .expense: L10n.text("Record expense")
    case .refund: L10n.text("Record reimbursement")
    case .settlement: L10n.text("Record utility settlement")
    case .constructionInterest: L10n.text("Record construction interest")
    case .reserve: L10n.text("Record reserve movement")
    default: loanEditorTitle
    }
  }

  var loanEditorTitle: String {
    switch self {
    case .draw: L10n.text("Record disbursement")
    case .payment: L10n.text("Record loan payment")
    case .payoff: L10n.text("Record loan payoff")
    default: addTitle
    }
  }

  var addTitle: String {
    switch self {
    case .unit: L10n.text("Add unit")
    case .maintenance: L10n.text("Add maintenance")
    case .lease: L10n.text("Add lease")
    case .rent: L10n.text("Record rent payment")
    case .loan: L10n.text("Add loan")
    case .balance: L10n.text("Reconcile loan balance")
    case .refinance: L10n.text("Record refinancing")
    case .valuation: L10n.text("Record valuation")
    default: L10n.text("Record %@", title)
    }
  }

  var dateTitle: String {
    if isCashFlow { return L10n.text("Payment date") }
    switch self {
    case .balance, .valuation: return L10n.text("Valuation Date")
    case .lease, .vacancy, .rentChange: return L10n.text("Start date")
    case .milestone, .maintenance: return L10n.text("Due date")
    case .acquisition: return L10n.text("Purchase / notary date")
    default: return L10n.text("Date")
    }
  }

  var alwaysPlanned: Bool { self == .recurring }

  func choices(for field: String) -> [(String, String)]? {
    switch (self, field) {
    case (.acquisition, "drawMethod"):
      return [("milestones", L10n.text("By milestone")), ("linear", L10n.text("Monthly in equal parts")),
        ("atCompletion", L10n.text("At completion"))]
    case (.unit, "use"):
      return [("vacant", L10n.text("Vacancy")), ("owner", L10n.text("Owner use"))]
    case (.maintenance, "status"), (.milestone, "status"):
      return [("scheduled", L10n.text("Planned")), ("ordered", L10n.text("Commissioned")),
        ("completed", L10n.text("Completed"))]
    case (.constructionInterest, "category"):
      return [("construction", L10n.text("Construction-period interest")),
        ("commitment", L10n.text("Commitment interest"))]
    case (.taxPayment, "direction"):
      return [("payment", L10n.text("Tax payment")), ("refund", L10n.text("Tax refund"))]
    default: return nil
    }
  }

  var title: String {
    switch self {
    case .unit: L10n.text("Unit")
    case .contact: L10n.text("Tenant contact")
    case .acquisition: L10n.text("Acquisition")
    case .purchasePayment: L10n.text("Purchase installment payment")
    case .sale: L10n.text("Sale")
    case .lease: L10n.text("Lease")
    case .rentChange: L10n.text("Rent change")
    case .vacancy: L10n.text("Vacancy")
    case .deposit: L10n.text("Security deposit")
    case .rent: L10n.text("Rent payment")
    case .expense: L10n.text("Property expense")
    case .refund: L10n.text("Reimbursement")
    case .settlement: L10n.text("Utility settlement")
    case .reserve: L10n.text("Reserve movement")
    case .recurring: L10n.text("Recurring template")
    case .maintenance: L10n.text("Maintenance")
    case .loan: L10n.text("Loan")
    case .balance: L10n.text("Confirmed loan balance")
    case .draw: L10n.text("Disbursement")
    case .payment: L10n.text("Loan payment")
    case .payoff: L10n.text("Loan payoff")
    case .refinance: L10n.text("Refinancing")
    case .milestone: L10n.text("Construction milestone")
    case .constructionInterest: L10n.text("Construction interest")
    case .valuation: L10n.text("Property valuation")
    case .rentPlan: L10n.text("Rent forecast")
    case .annualPlan: L10n.text("Annual forecast")
    case .capital: L10n.text("Capital contribution")
    case .tax: L10n.text("Tax and depreciation")
    case .taxPayment: L10n.text("Booked tax payment or refund")
    case .scenario: L10n.text("Scenario")
    case .document: L10n.text("Attachment")
    }
  }

  var relationKind: RealEstateKind? {
    switch self {
    case .lease, .vacancy, .maintenance: .unit
    case .rent, .rentChange, .deposit, .settlement: .lease
    case .balance, .draw, .payment, .payoff, .refinance, .constructionInterest: .loan
    default: nil
    }
  }

  var requiresRelation: Bool {
    switch self {
    case .balance, .draw, .payment, .payoff, .rentChange, .refinance: true
    default: false
    }
  }

  var fields: [EstateField] {
    let amount = EstateField("amount", "Amount", .number, required: true)
    let end = EstateField("until", "End date", .date)
    let source = EstateField("source", "Source")
    let interest = EstateField("interest", "Interest", .number)
    let fees = EstateField("fees", "Fees", .number)
    let baseRent = EstateField("amount", "Base rent", .number, required: true)
    let parking = EstateField("parking", "Parking rent", .number)
    let utilities = EstateField("utilities", "Utilities", .number)
    let rate = EstateField("rate", "Interest rate (%)", .number)
    switch self {
    case .unit:
      return [EstateField("category", "Type"), EstateField("area", "Area (m²)", .number),
        EstateField("rooms", "Rooms", .number), EstateField("use", "Use without an active lease")]
    case .contact:
      return ["address": "Address", "email": "Email", "phone": "Phone"].sorted(by: { $0.key < $1.key })
        .map { EstateField($0.key, $0.value) }
    case .acquisition:
      return [EstateField("amount", "Purchase price", .number), EstateField("fees", "Closing costs", .number),
        EstateField("unitPrice", "Home purchase price", .number), EstateField("parkingPrice", "Parking purchase price", .number),
        EstateField("transferTax", "Transfer tax", .number), EstateField("notary", "Notary", .number),
        EstateField("registry", "Land registry", .number), EstateField("broker", "Broker fee", .number),
        EstateField("otherClosing", "Other closing costs", .number),
        EstateField("drawMethod", "Disbursement schedule"), source,
        EstateField("completion", "Planned completion", .date)]
    case .sale:
      return [EstateField("amount", "Sale price", .number, required: true), EstateField("fees", "Closing costs", .number), source]
    case .purchasePayment:
      return [amount, source]
    case .lease:
      return [baseRent, parking, utilities, EstateField("dueDay", "Due day of month", .number), end]
    case .rentChange, .rent: return [baseRent, parking, utilities] + (self == .rent ? [EstateField("period", "Rent month (YYYY-MM)")] : [])
    case .vacancy: return [end, EstateField("reason", "Reason")]
    case .deposit, .reserve: return [amount, EstateField("direction", "Direction", .direction), source]
    case .expense:
      return [amount, EstateField("eligible", "Recoverable portion", .number),
        EstateField("reserve", "Reserve portion", .number),
        EstateField("category", "Category")]
    case .refund: return [amount, source]
    case .taxPayment: return [amount, EstateField("direction", "Direction", required: true),
      EstateField("taxYear", "Tax year", .number, required: true)]
    case .settlement:
      return [amount, EstateField("direction", "Direction", .direction), EstateField("period", "Billing period"),
        EstateField("eligible", "Recoverable costs", .number), EstateField("advance", "Advance payments", .number)]
    case .recurring: return [amount, EstateField("interval", "Frequency"), end, EstateField("category", "Category")]
    case .maintenance: return [EstateField("amount", "Budget", .number), EstateField("provider", "Contractor"),
      EstateField("status", "Status"), end]
    case .loan, .refinance: return [EstateField("amount", "Loan commitment", .number, required: true), rate,
      EstateField("initial", "Initial principal repayment (%)", .number),
      EstateField("fixedUntil", "Fixed rate until", .date), EstateField("fixedYears", "Fixed-rate years", .number),
      EstateField("years", "Term in years", .number), EstateField("repaymentStart", "Repayment schedule starts", .date),
      EstateField("interestOnly", "Interest-only years", .number), EstateField("monthly", "Monthly payment", .number),
      EstateField("commitmentFreeMonths", "Commitment-free months", .number),
      EstateField("commitmentRate", "Monthly commitment interest (%)", .number)]
    case .balance, .draw, .valuation:
      let title = self == .balance ? "Outstanding debt" : self == .valuation ? "Full market value" : "Principal"
      return [EstateField("amount", title, .number, required: true), source]
    case .payment, .payoff: return [EstateField("amount", "Principal", .number, required: true), interest, fees, source]
    case .milestone: return [EstateField("amount", "Expected disbursement", .number),
      EstateField("rate", "Share of disbursement (%)", .number), EstateField("status", "Status"), source]
    case .constructionInterest: return [amount, EstateField("category", "Interest type"), source]
    case .rentPlan, .annualPlan, .capital, .tax, .scenario, .document: return []
    }
  }
}

extension RealEstateEntry {
  func acceptsRelation(_ related: RealEstateEntry) -> Bool {
    let canUsePlannedLoan = kind == .draw || kind == .constructionInterest
    return related.kind == kind.relationKind && (planned || !related.planned || canUsePlannedLoan)
  }
}

func estateMonthLabel(_ end: String) -> String {
  WorkbenchFormat.day(end)?.formatted(.dateTime.month(.wide).locale(AppLanguage.current.locale)) ?? end
}

