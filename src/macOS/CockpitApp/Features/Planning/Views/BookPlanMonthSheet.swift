import AppContracts
import AppInterface
import DesignSystem
import PlanningState
import SwiftUI

struct BookPlanMonthSheet: View {
  @ObservedObject var model: FeatureModel
  @State private var saving = false
  @State var draft: PlanMonthDraft
  @State private var error: String?
  @Environment(\.hidesFinancialValues) private var hidden
  @Environment(\.dismiss) private var dismiss
  let didBook: (String) -> Void

  init(model: FeatureModel, draft: PlanMonthDraft, didBook: @escaping (String) -> Void) {
    self.model = model
    _draft = State(initialValue: draft)
    self.didBook = didBook
  }

  var body: some View {
    SheetLayout(title: L10n.text("Book month"), subtitle: draft.plan.name, error: error,
      actionTitle: L10n.text("Save transaction"), cancel: { dismiss() }, submit: save) {
      Section {
        LabeledContent(L10n.text("Investment plan month")) {
          Menu(PlanMonthDraft.label(draft.selection)) {
            ForEach(draft.choices) { choice in
              Button(PlanMonthDraft.label(choice)) { draft.selection = choice }
                .disabled(choice.isBooked)
            }
          }
          .accessibilityLabel(L10n.text("Investment plan month"))
          .accessibilityValue(PlanMonthDraft.label(draft.selection))
        }
        Picker(L10n.text("Booking date"), selection: $draft.bookingDay) {
          Text(draft.todayLabel).tag(PlanMonthDraft.BookingDay.today)
          Text(draft.scheduledLabel).tag(PlanMonthDraft.BookingDay.scheduled)
        }
      }
      Section {
        LabeledContent(L10n.text("Scheduled date"), value: WorkbenchFormat.dayLabel(draft.selection.scheduledDate))
        LabeledContent(L10n.text("Transaction type"), value: draft.type)
        if let portfolio = draft.portfolioName { LabeledContent(L10n.text("Portfolio"), value: portfolio) }
        if let account = draft.accountName { LabeledContent(L10n.text("Account"), value: account) }
        LabeledContent(L10n.text("Amount")) { FinancialValue(draft.amount) }
      }
      if draft.earlierOpenNotice != nil || draft.usesFutureDate {
        Section {
          if let notice = draft.earlierOpenNotice { Text(notice).foregroundStyle(.secondary) }
          if draft.usesFutureDate { Text(L10n.text("The transaction will be dated in the future.")).foregroundStyle(.secondary) }
        }
      }
    }
    .disabled(saving)
    .interactiveDismissDisabled(saving)
    .accessibilityIdentifier("investment-plan-month-sheet")
  }

  private func save() {
    guard !saving else { return }
    saving = true
    let identity = model.documentIdentity
    let draft = draft
    Task {
      defer { saving = false }
      guard identity == model.documentIdentity else { return }
      guard !hidden, model.databaseReady else { return }
      let current = DocumentStamp(identity: model.documentIdentity, revision: model.documentRevision)
      if await model.saveEditorChangesInBackground(L10n.text("Investment plan month booked"), { document in
        try draft.apply(to: &document, current: current)
      }) {
        if identity == model.documentIdentity { didBook(draft.successMessage) }
        if identity == model.documentIdentity { dismiss() }
      } else {
        guard identity == model.documentIdentity else { return }
        error = model.error
        model.error = nil
      }
    }
  }
}
