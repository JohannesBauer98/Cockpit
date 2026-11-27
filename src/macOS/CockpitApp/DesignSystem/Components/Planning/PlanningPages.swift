import AppContracts
import AppInterface
import AppPresentation
import Foundation
import PortfolioCore
import SwiftUI

package struct PlanSheet: View {
  package let row: InvestmentPlan?
  private let launch: SecurityPlanLaunch?
  @ObservedObject package var model: FeatureModel
  @Environment(\.dismiss) private var dismiss
  @Environment(\.assetVisibility) private var visibility
  @Environment(\.hidesFinancialValues) private var hidesFinancialValues
  @FocusState private var nameFocused: Bool
  @State private var saving = false
  @State private var openedDocument: DocumentStamp
  @State private var draft: InvestmentPlanFormDraft
  @State private var error: String?
  @State private var deleting = false

  package init(
    row: InvestmentPlan?, model: FeatureModel, launch: SecurityPlanLaunch? = nil,
    initialDate: Date? = nil
  ) {
    self.row = row
    self.model = model
    self.launch = launch
    _openedDocument = State(initialValue: DocumentStamp(model))
    let selectedSecurity = launch?.security(in: model.document, project: model.documentIdentity)
    var draft = InvestmentPlanFormDraft(row, initialSecurity: selectedSecurity?.id)
    if let initialDate { draft.date = initialDate }
    _draft = State(initialValue: draft)
  }

  private var documentError: String? {
    guard model.databaseReady, openedDocument == DocumentStamp(model) else {
      return L10n.text(
        "The portfolio has changed since this draft was opened. Close the draft and reopen the editor.")
    }
    return nil
  }

  package var body: some View {
    BookingEditorLayout(
      title: row == nil ? L10n.text("Add investment plan") : L10n.text("Edit investment plan"),
      symbol: "calendar.badge.clock", validation: documentError,
      error: documentError == nil ? error : nil,
      actionTitle: L10n.text("Save"), cancel: { dismiss() }, submit: save, submitAndNew: nil,
      showsValidationSuccess: false, contentHeight: 460, width: 740
    ) {
      VStack(alignment: .leading, spacing: 14) {
        HStack(alignment: .top, spacing: 16) {
          BookingCard(L10n.text("Investment plan")) { planFields }
          BookingCard(L10n.text("Execution")) { executionFields }
        }
        BookingField(L10n.text("Note · Optional")) {
          TextField(L10n.text("Note"), text: $draft.note, axis: .vertical).lineLimit(1...3)
        }
        Toggle(L10n.text("Generate due transactions automatically"), isOn: $draft.autoGenerate)
        if draft.autoGenerate {
          Text(L10n.text("When you open this file and daily while it remains open."))
            .font(.caption).foregroundStyle(.secondary)
        }
        if row != nil {
          Button(L10n.text("Delete investment plan …"), role: .destructive) { deleting = true }
            .disabled(documentError != nil)
        }
      }
    }
    .disabled(saving)
    .interactiveDismissDisabled(saving)
    .defaultFocus($nameFocused, true)
    .confirmationDialog(L10n.text("Delete investment plan?"), isPresented: $deleting) {
      Button(L10n.text("Delete"), role: .destructive, action: remove)
    } message: {
      Text(L10n.text("Existing transactions remain in the transaction journal."))
    }
  }

  @ViewBuilder private var planFields: some View {
    BookingField(L10n.text("Name")) {
      TextField(L10n.text("Name"), text: $draft.name)
        .focused($nameFocused)
    }
    BookingField(L10n.text("Transaction type")) {
      Picker(L10n.text("Transaction type"), selection: $draft.type) {
        ForEach(planTypes, id: \.0) { Text($0.1).tag($0.0) }
        if !planTypes.contains(where: { $0.0 == draft.type }) { Text(draft.type).tag(draft.type) }
      }
    }
    if draft.isPurchase {
      BookingField(L10n.text("Security")) {
        Picker(L10n.text("Security"), selection: $draft.security) {
          Text(L10n.text("Please select")).tag("")
          ForEach(visibility.securities(in: model.document, retaining: [draft.security])) {
            Text(assetStatusLabel($0.name, retired: $0.retired)).tag($0.id)
          }
        }
      }
      BookingField(L10n.text("Portfolio")) {
        Picker(L10n.text("Portfolio"), selection: $draft.portfolio) {
          Text(L10n.text("Please select")).tag("")
          ForEach(visibility.portfolios(in: model.document, retaining: [draft.portfolio])) {
            Text(assetStatusLabel($0.name, retired: $0.retired)).tag($0.id)
          }
        }
      }
    }
    BookingField(L10n.text("Account")) {
      Picker(L10n.text("Account"), selection: $draft.account) {
        Text(draft.isPurchase
          ? L10n.text("Inbound delivery without an account transaction") : L10n.text("Please select"))
          .tag("")
        ForEach(model.document.accounts) { Text("\($0.name) · \($0.currency)").tag($0.id) }
      }
    }
  }

  @ViewBuilder private var executionFields: some View {
    BookingField(L10n.text("Start date")) {
      DatePicker(L10n.text("Start date"), selection: $draft.date, displayedComponents: .date)
    }
    BookingField(L10n.text("Interval")) {
      HStack(spacing: 10) {
        Text(draft.interval, format: .number).monospacedDigit().accessibilityHidden(true)
        Stepper(L10n.text("Interval"), value: $draft.interval, in: 1...99)
          .accessibilityValue(draft.interval.formatted())
          .fixedSize()
        Picker(L10n.text("Time unit"), selection: $draft.weekly) {
          Text(L10n.text("Months")).tag(false)
          Text(L10n.text("Weeks")).tag(true)
        }
      }
    }
    BookingField(L10n.text("Amount in account currency")) {
      TextField(L10n.text("Amount in account currency"), text: $draft.amount)
    }
    if draft.isPurchase {
      BookingField(L10n.text("Fees included in amount")) {
        TextField(L10n.text("Fees included in amount"), text: $draft.fees)
      }
    }
    BookingField(L10n.text("Taxes included in amount")) {
      TextField(L10n.text("Taxes included in amount"), text: $draft.taxes)
    }
  }

  private func save() {
    guard !saving else { return }
    saving = true
    let identity = model.documentIdentity
    let draft = draft
    let launch = launch
    let project = model.documentIdentity
    Task {
      defer { saving = false }
      guard identity == model.documentIdentity else { return }
      guard !hidesFinancialValues, documentError == nil else { return }
      if await model.saveEditorChangesInBackground("Sparplan gespeichert", {
        try draft.apply(launch: launch, project: project, to: &$0)
      }) {
        if identity == model.documentIdentity { dismiss() }
      } else {
        guard identity == model.documentIdentity else { return }
        error = model.error
        model.error = nil
      }
    }
  }

  private func remove() {
    guard !saving else { return }
    saving = true
    let identity = model.documentIdentity
    Task {
      defer { saving = false }
      guard identity == model.documentIdentity else { return }
      guard let row, !hidesFinancialValues, documentError == nil else { return }
      if await model.saveEditorChangesInBackground("Sparplan gelöscht", { $0.plans.removeAll { $0.id == row.id } }) {
        if identity == model.documentIdentity { dismiss() }
      } else {
        guard identity == model.documentIdentity else { return }
        error = model.error
        model.error = nil
      }
    }
  }
}
