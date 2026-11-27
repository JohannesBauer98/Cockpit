import AppContracts
import AppPresentation
import PlanningState
import PortfolioCore
import SwiftUI

struct PhonePlanMonthAction: View {
  @EnvironmentObject private var model: PhoneModel
  @Environment(\.hidesFinancialValues) private var hidden
  @Environment(\.phonePreviewSheet) private var previewSheet
  @State private var draft: PlanMonthDraft?
  @State private var error: String?
  @State private var message: String?
  @State private var showedPreview = false
  let plan: InvestmentPlan

  init(plan: InvestmentPlan) { self.plan = plan }

  var body: some View {
    FinancialContent(minHeight: 48) {
      PhoneSection(L10n.text("Single execution")) {
        if let next = try? nextOpenPlanDate(plan, in: model.document) {
          Text(L10n.text("Next open date · %@", WorkbenchFormat.dayLabel(next)))
            .font(.subheadline).foregroundStyle(.secondary)
        }
        PhoneAction(title: L10n.text("Book month …"), symbol: "calendar.badge.plus", action: open)
          .disabled(!model.isReady).accessibilityIdentifier("phone.plan.book-month")
        if let message { PhoneCard { PhoneRow(title: message, symbol: "checkmark.circle") } }
        if let error { PhoneCard { PhoneRow(title: error, symbol: "exclamationmark.triangle") } }
      }
    }
    .sheet(item: $draft) { value in
      PhoneBookPlanMonthSheet(draft: value, didBook: { message = $0 })
    }
    .onAppear {
      if model.isPreview, previewSheet == .planMonth, !showedPreview, !hidden {
        showedPreview = true
        open()
      }
    }
  }

  private func open() {
    error = nil
    do {
      draft = try PlanMonthDraft(plan: plan, document: model.document, stamp: model.stamp,
        today: model.isPreview ? model.valuationDate : Date())
    } catch let failure { error = failure.localizedDescription }
  }
}

private struct PhoneBookPlanMonthSheet: View {
  @EnvironmentObject private var model: PhoneModel
  @Environment(\.hidesFinancialValues) private var hidden
  @Environment(\.dismiss) private var dismiss
  @State private var draft: PlanMonthDraft
  @State private var saving = false
  @State private var error: String?
  let didBook: (String) -> Void

  init(draft: PlanMonthDraft, didBook: @escaping (String) -> Void) {
    _draft = State(initialValue: draft)
    self.didBook = didBook
  }

  var body: some View {
    NavigationStack {
      PhoneTaskLayout {
        FinancialContent(minHeight: 120) {
          PhoneCard { PhoneRow(title: draft.plan.name, symbol: "calendar.badge.plus") }
          PhoneCard {
            Menu {
              ForEach(draft.choices) { choice in
                Button(PlanMonthDraft.label(choice)) { draft.selection = choice }
                  .disabled(choice.isBooked)
              }
            } label: {
              PhoneRow(title: L10n.text("Investment plan month"), detail: PlanMonthDraft.label(draft.selection), next: true)
            }
            .accessibilityIdentifier("phone.plan.month")
            Divider()
            Picker(L10n.text("Booking date"), selection: $draft.bookingDay) {
              Text(draft.todayLabel).tag(PlanMonthDraft.BookingDay.today)
              Text(draft.scheduledLabel).tag(PlanMonthDraft.BookingDay.scheduled)
            }.pickerStyle(.menu).phoneControlRow()
          }
          PhoneCard {
            PhoneRow(title: L10n.text("Scheduled date"), detail: WorkbenchFormat.dayLabel(draft.selection.scheduledDate))
            PhoneRow(title: L10n.text("Transaction type"), detail: draft.type)
            if let portfolio = draft.portfolioName { PhoneRow(title: L10n.text("Portfolio"), detail: portfolio) }
            if let account = draft.accountName { PhoneRow(title: L10n.text("Account"), detail: account) }
            PhoneRow(title: L10n.text("Amount"), value: draft.amount)
          }
          if let notice = draft.earlierOpenNotice { Text(notice).font(.footnote).foregroundStyle(.secondary) }
          if draft.usesFutureDate {
            Text(L10n.text("The transaction will be dated in the future.")).font(.footnote).foregroundStyle(.secondary)
          }
          if let error {
            PhoneCard { PhoneRow(title: error, symbol: "exclamationmark.triangle") }
          }
        }
      } footer: {
        if !hidden {
          PhoneAction(title: L10n.text("Save transaction"), symbol: "checkmark", action: { Task { await save() } })
            .disabled(!model.isReady).accessibilityIdentifier("phone.plan.save-month")
        }
      }
      .navigationTitle(L10n.text("Book month"))
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button(L10n.text("Cancel")) { dismiss() } }
      }
    }.disabled(saving)
      .interactiveDismissDisabled(saving)
  }

  private func save() async {
    guard !saving, !hidden, model.isReady else { return }
    saving = true
    defer { saving = false }
    let current = model.stamp
    if await model.session.saveEditorChangesInBackground(L10n.text("Investment plan month booked"), { document in
      try draft.apply(to: &document, current: current)
    }) {
      didBook(draft.successMessage)
      dismiss()
    } else {
      error = model.error
      model.error = nil
    }
  }
}
