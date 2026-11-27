import AppContracts
import Foundation
import PortfolioCore

/// Editable plan fields shared by the Mac and iPhone forms.
package struct InvestmentPlanFormDraft {
  package var name: String
  package var type: String
  package var account: String
  package var portfolio: String
  package var security: String
  package var date: Date
  package var interval: Int
  package var weekly: Bool
  package var amount: String
  package var fees: String
  package var taxes: String
  package var note: String
  package var autoGenerate: Bool
  private let original: InvestmentPlan?

  package init(_ original: InvestmentPlan?, initialSecurity: String? = nil) {
    self.original = original
    name = original?.name ?? ""
    type = original?.type ?? "PURCHASE_OR_DELIVERY"
    account = original?.accountId ?? ""
    portfolio = original?.portfolioId ?? ""
    security = original?.securityId ?? initialSecurity ?? ""
    date = WorkbenchFormat.day(original?.start) ?? Date()
    let encoded = original?.interval ?? 1
    interval = encoded % 100
    weekly = encoded > 100
    amount = original?.amount ?? ""
    fees = original?.fees ?? ""
    taxes = original?.taxes ?? ""
    note = original?.note ?? ""
    autoGenerate = original?.autoGenerate ?? false
  }

  package var isPurchase: Bool { type == "PURCHASE_OR_DELIVERY" }

  package func apply(
    launch: SecurityPlanLaunch? = nil, project: UUID, to document: inout PortfolioDocument
  ) throws {
    if let original, document.plans.first(where: { $0.id == original.id }) != original {
      throw ViewInputError(L10n.text("The portfolio has changed since this draft was opened. Close the draft and reopen the editor."))
    }
    let name = try WorkbenchFormat.validatedName(name)
    let amount = try cents(amount, label: L10n.text("Amount"))
    let fees = try cents(isPurchase ? fees : "0", label: L10n.text("Fees"), defaultZero: true)
    let taxes = try cents(taxes, label: L10n.text("Taxes"), defaultZero: true)
    let total = WorkbenchFormat.decimal(amount) ?? 0
    guard total > 0, (WorkbenchFormat.decimal(fees) ?? 0) + (WorkbenchFormat.decimal(taxes) ?? 0) <= total else {
      throw ViewInputError(L10n.text("The amount must be positive and cover fees and taxes."))
    }
    func optional(_ text: String) -> String? {
      let text = WorkbenchFormat.trimmed(text)
      return text.isEmpty ? nil : text
    }
    let plan = InvestmentPlan(
      id: original?.id ?? UUID().uuidString, name: name, note: optional(note),
      securityId: isPurchase ? optional(security) : nil,
      portfolioId: isPurchase ? optional(portfolio) : nil, accountId: optional(account),
      autoGenerate: autoGenerate, start: WorkbenchFormat.iso(date) + "T00:00",
      interval: interval + (weekly ? 100 : 0), amount: amount, fees: fees, taxes: taxes,
      type: type, transactionIds: original?.transactionIds ?? [],
      manuallyBookedMonths: original?.manuallyBookedMonths, sourcePath: original?.sourcePath)
    try applyInvestmentPlanDraft(plan, launch: launch, project: project, to: &document)
  }

  private func cents(_ value: String, label: String, defaultZero: Bool = false) throws -> String {
    let amount = try WorkbenchFormat.localizedDecimal(
      defaultZero && value.isEmpty ? "0" : value, label: label)
    if amount.range(of: #"^\d+(\.\d{1,2})?$"#, options: .regularExpression) == nil {
      throw ViewInputError(L10n.text("%@ must be accurate to the cent.", label))
    }
    return amount
  }
}

package let planTypes = [
  ("PURCHASE_OR_DELIVERY", L10n.text("Security purchase or inbound delivery")),
  ("DEPOSIT", L10n.text("Deposit")),
  ("REMOVAL", L10n.text("Withdrawal")), ("INTEREST", L10n.text("Interest")),
]

package struct SecurityPlanLaunch: Identifiable {
  package let id = UUID()
  package let securityId: String
  package let project: UUID

  package func security(in document: PortfolioDocument, project: UUID) -> Security? {
    guard self.project == project else { return nil }
    return document.securities.first { $0.id == securityId }
  }

  package init(securityId: String, project: UUID) {
    self.securityId = securityId
    self.project = project
  }
}

package func applyInvestmentPlanDraft(
  _ plan: InvestmentPlan, launch: SecurityPlanLaunch?, project: UUID,
  to document: inout PortfolioDocument
) throws {
  if let launch {
    guard launch.security(in: document, project: project) != nil else {
      throw ViewInputError(
        L10n.text("The portfolio or security has changed. Reopen the investment plan."))
    }
    guard plan.transactionIds.isEmpty, !document.plans.contains(where: { $0.id == plan.id }) else {
      throw ViewInputError(L10n.text("This draft can only create a new investment plan."))
    }
  }
  if plan.type == "PURCHASE_OR_DELIVERY" {
    guard document.securities.contains(where: { $0.id == plan.securityId }),
      let portfolio = document.portfolios.first(where: { $0.id == plan.portfolioId })
    else { throw ViewInputError(L10n.text("Select an existing security and portfolio.")) }
    if plan.accountId == nil,
      !document.accounts.contains(where: { $0.id == portfolio.referenceAccountId })
    {
      throw ViewInputError(
        L10n.text("The portfolio needs a reference account to determine its currency."))
    }
  } else if plan.accountId == nil {
    throw ViewInputError(L10n.text("Select an account."))
  }
  if let account = plan.accountId, !document.accounts.contains(where: { $0.id == account }) {
    throw ViewInputError(L10n.text("The selected account no longer exists."))
  }
  if let index = document.plans.firstIndex(where: { $0.id == plan.id }) {
    document.plans[index] = plan
  } else {
    document.plans.append(plan)
  }
}
