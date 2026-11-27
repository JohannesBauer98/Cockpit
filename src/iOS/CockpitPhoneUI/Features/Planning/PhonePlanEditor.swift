import AppContracts
import AppPresentation
import PortfolioCore
import SwiftUI

struct PhonePlanEditor: View {
  @EnvironmentObject private var model: PhoneModel
  @State private var saving = false
  @Environment(\.assetVisibility) private var visibility
  @Environment(\.hidesFinancialValues) private var hidden
  @State private var draft: InvestmentPlanFormDraft
  @State private var deleting = false
  let original: InvestmentPlan?
  @State private var stamp: DocumentStamp
  let launch: SecurityPlanLaunch?
  let close: () -> Void
  let onDelete: () -> Void

  init(original: InvestmentPlan?, stamp: DocumentStamp, launch: SecurityPlanLaunch? = nil,
       close: @escaping () -> Void, onDelete: @escaping () -> Void) {
    self.original = original
    _stamp = State(initialValue: stamp)
    self.launch = launch
    self.close = close
    self.onDelete = onDelete
    _draft = State(initialValue: InvestmentPlanFormDraft(original, initialSecurity: launch?.securityId))
  }

  var body: some View {
    FinancialContent(minHeight: 110) {
      PhoneCard {
        PhoneField(label: L10n.text("Name"), value: $draft.name).padding(13)
        Picker(L10n.text("Transaction type"), selection: $draft.type) {
          ForEach(planTypes, id: \.0) { Text($0.1).tag($0.0) }
          if !planTypes.contains(where: { $0.0 == draft.type }) { Text(draft.type).tag(draft.type) }
        }.phoneControlRow().accessibilityIdentifier("phone.plan.type")
        if draft.isPurchase {
          Picker(L10n.text("Security"), selection: $draft.security) {
            Text(L10n.text("Please select")).tag("")
            ForEach(visibility.securities(in: model.document, retaining: [draft.security])) {
              Text(assetStatusLabel($0.name, retired: $0.retired)).tag($0.id)
            }
          }.phoneControlRow().accessibilityIdentifier("phone.plan.security")
          Picker(L10n.text("Portfolio"), selection: $draft.portfolio) {
            Text(L10n.text("Please select")).tag("")
            ForEach(visibility.portfolios(in: model.document, retaining: [draft.portfolio])) {
              Text(assetStatusLabel($0.name, retired: $0.retired)).tag($0.id)
            }
          }.phoneControlRow().accessibilityIdentifier("phone.plan.portfolio")
        }
        Picker(L10n.text("Account"), selection: $draft.account) {
          Text(draft.isPurchase ? L10n.text("Inbound delivery without an account transaction")
            : L10n.text("Please select")).tag("")
          ForEach(model.document.accounts.filter { visibility.includes(retired: $0.retired) || $0.id == draft.account }) {
            Text("\($0.name) · \($0.currency)").tag($0.id)
          }
        }.phoneControlRow().accessibilityIdentifier("phone.plan.account")
        PhoneField(label: L10n.text("Amount in account currency"), value: $draft.amount,
          decimal: true, showsKeyboardDone: true).padding(13)
        if draft.isPurchase {
          PhoneField(label: L10n.text("Fees included in amount"), value: $draft.fees,
            decimal: true, showsKeyboardDone: true).padding(13)
        }
        PhoneField(label: L10n.text("Taxes included in amount"), value: $draft.taxes,
          decimal: true, showsKeyboardDone: true).padding(13)
      }
      PhoneCard {
        DatePicker(L10n.text("Start date"), selection: $draft.date, displayedComponents: .date).phoneControlRow()
        Stepper(L10n.text("Interval: %@", String(draft.interval)), value: $draft.interval, in: 1...99).phoneControlRow()
        Picker(L10n.text("Time unit"), selection: $draft.weekly) {
          Text(L10n.text("Months")).tag(false)
          Text(L10n.text("Weeks")).tag(true)
        }.phoneControlRow()
        PhoneField(label: L10n.text("Note"), value: $draft.note).padding(13)
        Toggle(L10n.text("Generate due transactions automatically"), isOn: $draft.autoGenerate)
          .phoneControlRow().accessibilityIdentifier("phone.plan.automatic")
        if draft.autoGenerate {
          Text(L10n.text("When you open a portfolio or return to the app, and daily while it stays active."))
            .font(.caption).foregroundStyle(.secondary).padding([.horizontal, .bottom], 13)
        }
      }
      PhoneAction(title: L10n.text("Save"), symbol: "checkmark", action: { Task { await save() } })
        .disabled(WorkbenchFormat.trimmed(draft.name).isEmpty || stamp != model.stamp)
      if original != nil {
        PhoneAction(title: L10n.text("Delete investment plan …"), symbol: "trash", prominent: false) { deleting = true }
          .confirmationDialog(L10n.text("Delete investment plan?"), isPresented: $deleting, titleVisibility: .visible) {
            Button(L10n.text("Delete"), role: .destructive, action: { Task { await remove() } })
          } message: {
            Text(L10n.text("Existing transactions remain in the transaction journal."))
          }
      }
    }
    .disabled(saving)
    PhoneAction(title: L10n.text("Cancel"), symbol: "xmark", prominent: false, action: close)
      .disabled(saving)
  }

  private func save() async {
    guard !saving, !hidden, model.session.requireCurrentDocument(stamp) else { return }
    saving = true
    defer { saving = false }
    if await model.session.saveEditorChangesInBackground("Sparplan gespeichert", statusMessage: nil, {
      try draft.apply(launch: launch, project: stamp.identity, to: &$0)
    }) { close() }
  }

  private func remove() async {
    guard !saving, !hidden, let original, model.session.requireCurrentDocument(stamp) else { return }
    saving = true
    defer { saving = false }
    if await model.session.saveEditorChangesInBackground("Sparplan gelöscht", statusMessage: nil, {
      $0.plans.removeAll { $0.id == original.id }
    }) { onDelete() }
  }
}
