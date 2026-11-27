import AppContracts
import AppPresentation
import Foundation
import PortfolioCore

package enum RealEstateSection: String, CaseIterable, Identifiable, Sendable {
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
    case .journal: [.rent, .expense, .refund, .settlement, .payment, .payoff, .draw,
      .constructionInterest, .reserve, .taxPayment, .purchasePayment, .recurring]
    case .financing: [.loan, .balance, .payment, .draw, .payoff, .refinance]
    case .construction: [.milestone, .purchasePayment, .draw, .constructionInterest]
    case .values: [.valuation]
    case .cashFlow: []
    case .planning: [.rentPlan, .annualPlan, .capital, .tax, .scenario]
    case .documents: [.document]
    }
  }
}

package enum RealEstatePlanningPreview: Equatable {
  case liquidity, scenarios, exampleTax, annualStatement, annualRecorded
  case inputs(EstateInputSection)

  var inputSection: EstateInputSection? {
    if case .inputs(let section) = self { return section }
    return nil
  }
}

package enum RealEstatePlanningTab: String, CaseIterable {
  case inputs, forecast, annualCashFlow, comparison, capital, taxes

  package var title: String {
    let key = switch self {
    case .forecast: "Forecast"
    case .annualCashFlow: "Annual cash-flow report"
    case .comparison: "Plan and actual"
    case .capital: "Capital and scenarios"
    case .inputs: "Planning inputs"
    case .taxes: "Taxes and depreciation"
    }
    return L10n.text(key)
  }

  package var navigationTitle: String {
    switch self {
    case .comparison: L10n.text("Plan & Actual")
    case .inputs: L10n.text("Inputs")
    default: title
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

  var isInteger: Bool {
    ["fixedYears", "interestOnly", "years", "commitmentFreeMonths", "holdingYears", "specialYears", "taxMonth"].contains(id)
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
  var addTitle: String {
    switch self {
    case .unit: L10n.text("Add unit")
    case .maintenance: L10n.text("Add maintenance")
    case .lease: L10n.text("Add lease")
    case .loan: L10n.text("Add loan")
    case .balance: L10n.text("Reconcile loan balance")
    case .refinance: L10n.text("Record refinancing")
    case .valuation: L10n.text("Record valuation")
    case .document: L10n.text("Link document")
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

  var alwaysPlanned: Bool { [.rentPlan, .annualPlan, .recurring, .scenario].contains(self) }

  func choices(for field: String) -> [(String, String)]? {
    switch (self, field) {
    case (.acquisition, "drawMethod"):
      return [("milestones", L10n.text("By milestone")), ("linear", L10n.text("Monthly in equal parts")),
        ("atCompletion", L10n.text("At completion"))]
    case (.tax, "taxMonth"):
      return (1...12).map { (String($0), estateMonthLabel(String(format: "2028-%02d-01", $0))) }
    case (.tax, "taxReviewed"):
      return [("yes", L10n.text("Confirmed"))]
    case (.tax, "depreciationMode"):
      return RealEstateWorkbookDepreciation.allCases.map { ($0.rawValue, $0.title) } +
        [("linear", L10n.text("Linear · custom rate")), ("declining", L10n.text("Declining · custom rate"))]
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
    case (.annualPlan, "cashFlowBasis"):
      return [(RealEstateCashFlowBasis.beforeTaxes.rawValue, L10n.text("Before personal taxes")),
        (RealEstateCashFlowBasis.afterTaxes.rawValue, L10n.text("After estimated taxes"))]
    case (.annualPlan, "principalBasis"):
      return [(RealEstatePrincipalBasis.included.rawValue, L10n.text("Includes principal")),
        (RealEstatePrincipalBasis.excluded.rawValue, L10n.text("Excludes principal"))]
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
        EstateField("rooms", "Rooms", .number), EstateField("use", "Use")]
    case .contact:
      return ["address": "Address", "email": "Email", "phone": "Phone"].sorted(by: { $0.key < $1.key })
        .map { EstateField($0.key, $0.value) }
    case .acquisition:
      return [EstateField("amount", "Purchase price", .number), EstateField("fees", "Closing costs", .number),
        EstateField("unitPrice", "Home purchase price", .number), EstateField("parkingPrice", "Parking purchase price", .number),
        EstateField("transferTax", "Transfer tax", .number), EstateField("notary", "Notary", .number),
        EstateField("registry", "Land registry", .number), EstateField("broker", "Broker fee", .number),
        EstateField("otherClosing", "Other closing costs", .number), EstateField("buildingShare", "Building share (%)", .number),
        EstateField("valueGrowth", "Annual value growth (%)", .signed), EstateField("drawMethod", "Disbursement schedule"), source,
        EstateField("file", "Local file", .file), EstateField("completion", "Planned completion", .date)]
    case .sale:
      return [EstateField("amount", "Sale price", .number, required: true), EstateField("fees", "Closing costs", .number), source]
    case .purchasePayment:
      return [amount, source, EstateField("file", "Local file", .file)]
    case .lease:
      return [baseRent, parking, utilities, EstateField("dueDay", "Due day of month", .number), end]
    case .rentChange, .rent: return [baseRent, parking, utilities] + (self == .rent ? [EstateField("period", "Rent month (YYYY-MM)")] : [])
    case .vacancy: return [end, EstateField("reason", "Reason")]
    case .deposit, .reserve: return [amount, EstateField("direction", "Direction", .direction), source]
    case .expense:
      return [amount, EstateField("eligible", "Recoverable portion", .number),
        EstateField("reserve", "Reserve portion", .number), EstateField("deductible", "Deductible amount", .number),
        EstateField("category", "Category"),
        EstateField("file", "Local file", .file)]
    case .refund: return [amount, EstateField("taxableAdjustment", "Taxable income adjustment", .signed), source]
    case .taxPayment: return [amount, EstateField("direction", "Direction", required: true),
      EstateField("taxYear", "Tax year", .number, required: true), EstateField("file", "Local file", .file)]
    case .settlement:
      return [amount, EstateField("direction", "Direction", .direction), EstateField("period", "Billing period"),
        EstateField("eligible", "Recoverable costs", .number), EstateField("advance", "Advance payments", .number),
        EstateField("taxableAdjustment", "Taxable income adjustment", .signed)]
    case .recurring: return [amount, EstateField("interval", "Frequency"), end, EstateField("category", "Category")]
    case .maintenance: return [EstateField("amount", "Budget", .number), EstateField("provider", "Contractor"),
      EstateField("status", "Status"), end, EstateField("file", "Local file", .file)]
    case .loan, .refinance: return [EstateField("amount", "Loan commitment", .number, required: true), rate,
      EstateField("initial", "Initial principal repayment (%)", .number),
      EstateField("fixedUntil", "Fixed rate until", .date), EstateField("fixedYears", "Fixed-rate years", .number),
      EstateField("years", "Term in years", .number), EstateField("repaymentStart", "Repayment schedule starts", .date),
      EstateField("interestOnly", "Interest-only years", .number), EstateField("monthly", "Monthly payment", .number),
      EstateField("commitmentFreeMonths", "Commitment-free months", .number),
      EstateField("commitmentRate", "Monthly commitment interest (%)", .number)]
    case .balance, .draw, .valuation:
      let title = self == .balance ? "Outstanding debt" : self == .valuation ? "Full market value" : "Principal"
      return [EstateField("amount", title, .number, required: true), source,
        EstateField("file", "Local file", .file)]
    case .payment, .payoff: return [EstateField("amount", "Principal", .number, required: true), interest, fees, source]
    case .milestone: return [EstateField("amount", "Expected disbursement", .number),
      EstateField("rate", "Share of disbursement (%)", .number), EstateField("status", "Status"), source]
    case .constructionInterest: return [amount, EstateField("category", "Interest type"), source]
    case .rentPlan: return [baseRent, parking, utilities, EstateField("vacancy", "Vacancy (%)", .number),
      EstateField("growth", "Annual rent growth (%)", .signed),
      EstateField("recoverableAnnual", "Annual recoverable costs", .number), EstateField("operatingAnnual", "Annual owner costs", .number),
      EstateField("reservesAnnual", "Annual reserve contributions", .number), EstateField("costGrowth", "Annual cost growth (%)", .signed)]
    case .annualPlan: return [EstateField("amount", "Net cash flow", .signed), EstateField("rent", "Expected rent", .number),
      EstateField("value", "Expected market value", .number), EstateField("balance", "Expected loan balance", .number),
      EstateField("cashFlowBasis", "Cash flow basis"), EstateField("principalBasis", "Principal in cash flow"),
      EstateField("beforeTaxForecast", "Before-tax cash flow on the same repayment basis", .signed), source]
    case .capital: return [amount, EstateField("cashBuffer", "Target cash buffer", .number),
      EstateField("direction", "Direction", .direction), source]
    case .tax: return [EstateField("amount", "Estimated tax effect", .signed), EstateField("method", "Depreciation method"),
      EstateField("depreciation", "Depreciation", .number), EstateField("rate", "Model tax rate (%)", .number),
      EstateField("taxReviewed", "Tax assumptions reviewed"), EstateField("depreciationMode", "Calculation method"),
      EstateField("depreciationBasis", "Building depreciation basis", .number),
      EstateField("depreciationRate", "Depreciation rate (%)", .number),
      EstateField("depreciationArea", "Dwelling floor area", .number),
      EstateField("depreciationStart", "Depreciation starts", .date),
      EstateField("parkingBasis", "Parking depreciation basis", .number),
      EstateField("parkingAfARate", "Parking depreciation rate (%)", .number),
      EstateField("specialBasis", "Confirmed special depreciation basis", .number),
      EstateField("specialRate", "Special depreciation rate (%)", .number),
      EstateField("specialYears", "Special depreciation years", .number),
      EstateField("taxMonth", "Payment month next year", .number), source]
    case .scenario: return [EstateField("amount", "Estimated sale value", .number), EstateField("balance", "Expected loan balance", .number),
      EstateField("fees", "Sale costs", .number), EstateField("capital", "Capital invested", .number),
      EstateField("saleCostRate", "Sale costs (%)", .number), EstateField("refinanceRate", "Refinancing rate (%)", .number),
      EstateField("holdingYears", "Holding period in years", .number),
      EstateField("growth", "Annual value growth (%)", .signed), EstateField("financeRate", "MIRR financing rate (%)", .number),
      EstateField("reinvestRate", "MIRR reinvestment rate (%)", .number), source]
    case .document: return [EstateField("file", "Local file", .file, required: true), EstateField("category", "Category")]
    }
  }
}

extension RealEstateEntry {
  func acceptsRelation(_ related: RealEstateEntry) -> Bool {
    let canUsePlannedLoan = kind == .draw || kind == .constructionInterest
    return related.kind == kind.relationKind && (planned || !related.planned || canUsePlannedLoan)
  }
}

