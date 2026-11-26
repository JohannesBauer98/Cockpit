import AppContracts
import AppPresentation
import Foundation
import PortfolioCore

package enum RealEstateSection: String, CaseIterable, Identifiable {
  case inventory, units, rental, journal, financing, construction, values, cashFlow, planning, documents
  package var id: Self { self }

  package var title: String {
    switch self {
    case .inventory: L10n.text("Property holdings")
    case .units: L10n.text("Units & maintenance")
    case .rental: L10n.text("Rental management")
    case .journal: L10n.text("Property journal")
    case .financing: L10n.text("Property financing")
    case .construction: L10n.text("Construction phase")
    case .values: L10n.text("Valuations")
    case .cashFlow: L10n.text("Cash flow")
    case .planning: L10n.text("Property planning")
    case .documents: L10n.text("Property documents")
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
    case .planning: "flag"
    case .documents: "folder"
    }
  }

  var kinds: [RealEstateKind] {
    switch self {
    case .inventory: [.acquisition, .sale]
    case .units: [.unit, .maintenance]
    case .rental: [.lease, .contact, .rentChange, .vacancy, .deposit]
    case .journal: [.rent, .expense, .refund, .settlement, .reserve, .recurring]
    case .financing: [.loan, .balance, .payment, .draw, .payoff, .refinance]
    case .construction: [.milestone, .constructionInterest]
    case .values: [.valuation]
    case .cashFlow: []
    case .planning: [.rentPlan, .annualPlan, .capital, .tax, .scenario]
    case .documents: [.document]
    }
  }
}

struct EstateField: Identifiable {
  enum Style { case text, number, signed, date, direction, file }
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
  var title: String {
    switch self {
    case .unit: L10n.text("Unit")
    case .contact: L10n.text("Tenant contact")
    case .acquisition: L10n.text("Acquisition")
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
    case .balance, .draw, .payment, .payoff, .rentChange: true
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
        EstateField("rooms", "Rooms", .number), EstateField("use", "Use")]
    case .contact:
      return ["address": "Address", "email": "Email", "phone": "Phone"].sorted(by: { $0.key < $1.key })
        .map { EstateField($0.key, $0.value) }
    case .acquisition, .sale:
      return [EstateField("amount", self == .acquisition ? "Purchase price" : "Sale price", .number, required: true),
        EstateField("fees", "Closing costs", .number), source]
    case .lease:
      return [baseRent, parking, utilities, EstateField("dueDay", "Due day of month", .number), end]
    case .rentChange, .rent: return [baseRent, parking, utilities] + (self == .rent ? [EstateField("period", "Rent month (YYYY-MM)")] : [])
    case .vacancy: return [end, EstateField("reason", "Reason")]
    case .deposit, .reserve: return [amount, EstateField("direction", "Direction", .direction), source]
    case .expense:
      return [amount, EstateField("eligible", "Recoverable portion", .number),
        EstateField("reserve", "Reserve portion", .number), EstateField("category", "Category")]
    case .refund: return [amount, source]
    case .settlement:
      return [amount, EstateField("direction", "Direction", .direction), EstateField("period", "Billing period"),
        EstateField("eligible", "Recoverable costs", .number), EstateField("advance", "Advance payments", .number)]
    case .recurring: return [amount, EstateField("interval", "Frequency"), end, EstateField("category", "Category")]
    case .maintenance: return [EstateField("amount", "Budget", .number), EstateField("provider", "Contractor"),
      EstateField("status", "Status"), end]
    case .loan, .refinance: return [EstateField("amount", "Loan commitment", .number, required: true), rate,
      EstateField("initial", "Initial principal repayment (%)", .number),
      EstateField("fixedUntil", "Fixed rate until", .date), EstateField("years", "Term in years", .number),
      EstateField("interestOnly", "Interest-only years", .number), EstateField("monthly", "Monthly payment", .number)]
    case .balance, .draw, .valuation: return [EstateField("amount", self == .valuation ? "Full market value" : "Principal", .number, required: true), source]
    case .payment, .payoff: return [EstateField("amount", "Principal", .number, required: true), interest, fees, source]
    case .milestone: return [EstateField("amount", "Expected disbursement", .number),
      EstateField("rate", "Share of disbursement (%)", .number), EstateField("status", "Status"), source]
    case .constructionInterest: return [amount, EstateField("category", "Interest type"), source]
    case .rentPlan: return [baseRent, parking, utilities, EstateField("vacancy", "Vacancy (%)", .number),
      EstateField("growth", "Annual rent growth (%)", .number)]
    case .annualPlan: return [EstateField("amount", "Net cash flow", .signed), EstateField("rent", "Expected rent", .number),
      EstateField("value", "Expected market value", .number), EstateField("balance", "Expected loan balance", .number), source]
    case .capital: return [amount, EstateField("direction", "Direction", .direction), source]
    case .tax: return [EstateField("amount", "Estimated tax effect", .signed), EstateField("method", "Depreciation method"),
      EstateField("depreciation", "Depreciation", .number), EstateField("rate", "Model tax rate (%)", .number), source]
    case .scenario: return [EstateField("amount", "Estimated sale value", .number), EstateField("balance", "Expected loan balance", .number),
      EstateField("fees", "Sale costs", .number), EstateField("capital", "Capital invested", .number),
      EstateField("growth", "Annual value growth (%)", .signed), source]
    case .document: return [EstateField("file", "Local file", .file, required: true), EstateField("category", "Category")]
    }
  }
}

