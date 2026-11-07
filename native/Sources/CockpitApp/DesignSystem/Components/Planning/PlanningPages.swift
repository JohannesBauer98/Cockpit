import AppContracts
import AppInterface
import Foundation
import PortfolioCore
import SwiftUI

package let planTypes = [
  ("PURCHASE_OR_DELIVERY", L10n.text("Security purchase or inbound delivery")),
  ("DEPOSIT", L10n.text("Deposit")),
  ("REMOVAL", L10n.text("Withdrawal")), ("INTEREST", L10n.text("Interest")),
]

package struct PlanSheet: View {
  package let row: InvestmentPlan?
  private let launch: SecurityPlanLaunch?
  @ObservedObject package var model: FeatureModel
  @Environment(\.dismiss) private var dismiss
  @Environment(\.assetVisibility) private var visibility
  @State private var name: String
  @State private var type: String
  @State private var account: String
  @State private var portfolio: String
  @State private var security: String
  @State private var date: Date
  @State private var interval: Int
  @State private var weekly: Bool
  @State private var amount: String
  @State private var fees: String
  @State private var taxes: String
  @State private var note: String
  @State private var autoGenerate: Bool
  @State private var error: String?
  @State private var deleting = false

  package init(row: InvestmentPlan?, model: FeatureModel, launch: SecurityPlanLaunch? = nil) {
    self.row = row
    self.model = model
    self.launch = launch
    _name = State(initialValue: row?.name ?? "")
    _type = State(initialValue: row?.type ?? "PURCHASE_OR_DELIVERY")
    _account = State(initialValue: row?.accountId ?? "")
    _portfolio = State(initialValue: row?.portfolioId ?? "")
    let selectedSecurity = launch?.security(in: model.document, project: model.documentIdentity)
    _security = State(initialValue: row?.securityId ?? selectedSecurity?.id ?? "")
    _date = State(initialValue: WorkbenchFormat.day(row?.start) ?? Date())
    _interval = State(initialValue: (row?.interval ?? 1) % 100)
    _weekly = State(initialValue: (row?.interval ?? 1) > 100)
    _amount = State(initialValue: row?.amount ?? "")
    _fees = State(initialValue: row?.fees ?? "")
    _taxes = State(initialValue: row?.taxes ?? "")
    _note = State(initialValue: row?.note ?? "")
    _autoGenerate = State(initialValue: row?.autoGenerate ?? false)
  }

  package var body: some View {
    SheetLayout(
      title: row == nil ? L10n.text("Add investment plan") : L10n.text("Edit investment plan"),
      subtitle: nil,
      error: error, actionTitle: L10n.text("Save"), cancel: { dismiss() }, submit: save
    ) {
      TextField("Name", text: $name)
      Picker(L10n.text("Transaction type"), selection: $type) {
        ForEach(planTypes, id: \.0) { Text($0.1).tag($0.0) }
      }
      if type == "PURCHASE_OR_DELIVERY" {
        Picker(L10n.text("Security"), selection: $security) {
          Text(L10n.text("Please select")).tag("")
          ForEach(visibility.securities(in: model.document, retaining: [security])) {
            Text(assetStatusLabel($0.name, retired: $0.retired)).tag($0.id)
          }
        }
        Picker(L10n.text("Portfolio"), selection: $portfolio) {
          Text(L10n.text("Please select")).tag("")
          ForEach(visibility.portfolios(in: model.document, retaining: [portfolio])) {
            Text(assetStatusLabel($0.name, retired: $0.retired)).tag($0.id)
          }
        }
      }
      Picker(L10n.text("Account"), selection: $account) {
        Text(
          type == "PURCHASE_OR_DELIVERY"
            ? L10n.text("Inbound delivery without an account transaction")
            : L10n.text("Please select")
        )
        .tag("")
        ForEach(model.document.accounts) { Text("\($0.name) · \($0.currency)").tag($0.id) }
      }
      DatePicker(L10n.text("Start date"), selection: $date, displayedComponents: .date)
      Stepper(L10n.text("Interval: %@", String(interval)), value: $interval, in: 1...99)
      Picker(L10n.text("Time unit"), selection: $weekly) {
        Text(L10n.text("Months")).tag(false)
        Text(L10n.text("Weeks")).tag(true)
      }
      TextField(L10n.text("Amount in account currency"), text: $amount)
      if type == "PURCHASE_OR_DELIVERY" {
        TextField(L10n.text("Fees included in amount"), text: $fees)
      }
      TextField(L10n.text("Taxes included in amount"), text: $taxes)
      TextField(L10n.text("Note"), text: $note, axis: .vertical).lineLimit(2...3)
      Toggle(L10n.text("Generate due transactions automatically"), isOn: $autoGenerate)
      if autoGenerate {
        Text(L10n.text("When you open this file and daily while it remains open."))
          .font(.caption).foregroundStyle(.secondary)
      }
      if row != nil {
        Button(L10n.text("Delete investment plan …"), role: .destructive) { deleting = true }
      }
    }
    .confirmationDialog(L10n.text("Delete investment plan?"), isPresented: $deleting) {
      Button(L10n.text("Delete"), role: .destructive, action: remove)
    } message: {
      Text(L10n.text("Existing transactions remain in the transaction journal."))
    }
  }

  private func save() {
    if model.updateDocument(
      "Sparplan gespeichert",
      { document in
        let name = try WorkbenchFormat.validatedName(name)
        let purchase = type == "PURCHASE_OR_DELIVERY"
        let amount = try cents(self.amount, label: L10n.text("Amount"))
        let fees = try cents(
          purchase ? self.fees : "0", label: L10n.text("Fees"), defaultZero: true)
        let taxes = try cents(self.taxes, label: L10n.text("Taxes"), defaultZero: true)
        guard (WorkbenchFormat.decimal(amount) ?? 0) > 0,
          (WorkbenchFormat.decimal(fees) ?? 0) + (WorkbenchFormat.decimal(taxes) ?? 0)
            <= (WorkbenchFormat.decimal(amount) ?? 0)
        else {
          throw ViewInputError(
            L10n.text("The amount must be positive and cover fees and taxes."))
        }
        let plan = InvestmentPlan(
          id: row?.id ?? UUID().uuidString, name: name, note: optional(note),
          securityId: purchase ? optional(security) : nil,
          portfolioId: purchase ? optional(portfolio) : nil, accountId: optional(account),
          autoGenerate: autoGenerate, start: WorkbenchFormat.iso(date) + "T00:00",
          interval: interval + (weekly ? 100 : 0), amount: amount, fees: fees, taxes: taxes,
          type: type, transactionIds: row?.transactionIds ?? [], sourcePath: row?.sourcePath)
        try applyInvestmentPlanDraft(
          plan, launch: launch, project: model.documentIdentity, to: &document)
      })
    {
      dismiss()
    } else {
      error = model.error
      model.error = nil
    }
  }

  private func cents(_ value: String, label: String, defaultZero: Bool = false) throws -> String {
    let amount = try WorkbenchFormat.localizedDecimal(
      defaultZero && value.isEmpty ? "0" : value, label: label)
    if amount.range(of: #"^\d+(\.\d{1,2})?$"#, options: .regularExpression) == nil {
      throw ViewInputError(L10n.text("%@ must be accurate to the cent.", label))
    }
    return amount
  }

  private func remove() {
    guard let row else { return }
    if model.updateDocument("Sparplan gelöscht", { $0.plans.removeAll { $0.id == row.id } }) {
      dismiss()
    } else {
      error = model.error
      model.error = nil
    }
  }
}
