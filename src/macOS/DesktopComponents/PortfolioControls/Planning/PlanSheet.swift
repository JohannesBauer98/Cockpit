import DesignSystem
import AppContracts
import AppPresentation
import Foundation
import PortfolioCore
import SwiftUI

package struct PlanSheet<Document: ObservableObject & DocumentEditing>: View {
  package let row: InvestmentPlan?
  private let launch: SecurityPlanLaunch?
  @ObservedObject private var model: Document
  @Environment(\.dismiss) private var dismiss
  @Environment(\.assetVisibility) private var visibility
  @State private var draft: InvestmentPlanFormDraft
  @State private var error: String?
  @State private var deleting = false

  package init(row: InvestmentPlan?, model: Document, launch: SecurityPlanLaunch? = nil) {
    self.row = row
    self.model = model
    self.launch = launch
    let selectedSecurity = launch?.security(in: model.document, project: model.documentIdentity)
    _draft = State(initialValue: InvestmentPlanFormDraft(row, initialSecurity: selectedSecurity?.id))
  }

  package var body: some View {
    SheetLayout(
      title: row == nil ? L10n.text("Add investment plan") : L10n.text("Edit investment plan"),
      subtitle: nil,
      error: error, actionTitle: L10n.text("Save"), cancel: { dismiss() }, submit: save
    ) {
      TextField("Name", text: $draft.name)
      Picker(L10n.text("Transaction type"), selection: $draft.type) {
        ForEach(planTypes, id: \.0) { Text($0.1).tag($0.0) }
      }
      if draft.isPurchase {
        Picker(L10n.text("Security"), selection: $draft.security) {
          Text(L10n.text("Please select")).tag("")
          ForEach(visibility.securities(in: model.document, retaining: [draft.security])) {
            Text(assetStatusLabel($0.name, retired: $0.retired)).tag($0.id)
          }
        }
        Picker(L10n.text("Portfolio"), selection: $draft.portfolio) {
          Text(L10n.text("Please select")).tag("")
          ForEach(visibility.portfolios(in: model.document, retaining: [draft.portfolio])) {
            Text(assetStatusLabel($0.name, retired: $0.retired)).tag($0.id)
          }
        }
      }
      Picker(L10n.text("Account"), selection: $draft.account) {
        Text(
          draft.isPurchase
            ? L10n.text("Inbound delivery without an account transaction")
            : L10n.text("Please select")
        )
        .tag("")
        ForEach(model.document.accounts) { Text("\($0.name) · \($0.currency)").tag($0.id) }
      }
      DatePicker(L10n.text("Start date"), selection: $draft.date, displayedComponents: .date)
      Stepper(L10n.text("Interval: %@", String(draft.interval)), value: $draft.interval, in: 1...99)
      Picker(L10n.text("Time unit"), selection: $draft.weekly) {
        Text(L10n.text("Months")).tag(false)
        Text(L10n.text("Weeks")).tag(true)
      }
      TextField(L10n.text("Amount in account currency"), text: $draft.amount)
      if draft.isPurchase {
        TextField(L10n.text("Fees included in amount"), text: $draft.fees)
      }
      TextField(L10n.text("Taxes included in amount"), text: $draft.taxes)
      TextField(L10n.text("Note"), text: $draft.note, axis: .vertical).lineLimit(2...3)
      Toggle(L10n.text("Generate due transactions automatically"), isOn: $draft.autoGenerate)
      if draft.autoGenerate {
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
    if model.updateDocument("Sparplan gespeichert", statusMessage: nil, {
      try draft.apply(launch: launch, project: model.documentIdentity, to: &$0)
    }) {
      dismiss()
    } else {
      error = model.error
      model.error = nil
    }
  }

  private func remove() {
    guard let row else { return }
    if model.updateDocument("Sparplan gelöscht", statusMessage: nil, { $0.plans.removeAll { $0.id == row.id } }) {
      dismiss()
    } else {
      error = model.error
      model.error = nil
    }
  }
}
