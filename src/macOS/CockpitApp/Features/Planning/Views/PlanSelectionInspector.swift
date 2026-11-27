import AppContracts
import AppInterface
import DesignSystem
import Foundation
import PlanningState
import PortfolioCore
import SwiftUI

struct PlanSelectionInspector: View {
  let plan: InvestmentPlan
  @ObservedObject var model: FeatureModel
  @Environment(\.hidesFinancialValues) private var hidden
  @State private var saving = false
  @State private var until: Date
  @State private var snapshot: PlanPreviewSnapshot?
  @State private var error: String?
  @State private var monthDraft: PlanMonthDraft?
  @State private var monthMessage: String?
  @State private var monthError: String?
  @State private var showedMonthPreview = false
  @State private var openedIdentity: UUID
  private let initialPreviewThrough: Date?
  private let showsMonthSheet: Bool
  private let edit: () -> Void

  init(
    plan: InvestmentPlan, model: FeatureModel, initialPreviewThrough: Date?, showsMonthSheet: Bool,
    edit: @escaping () -> Void
  ) {
    self.plan = plan
    self.model = model
    self.initialPreviewThrough = initialPreviewThrough
    self.showsMonthSheet = showsMonthSheet
    self.edit = edit
    _until = State(initialValue: initialPreviewThrough ?? Date())
    _openedIdentity = State(initialValue: model.documentIdentity)
  }

  private var through: String { WorkbenchFormat.iso(until) }

  private var currentPreview: PlanPreviewSnapshot? {
    guard let snapshot, snapshot.until == through,
      snapshot.isCurrent(
        document: model.document, identity: model.documentIdentity,
        revision: model.documentRevision, databaseReady: model.databaseReady)
    else { return nil }
    return snapshot
  }

  var body: some View {
    let preview = currentPreview
    InspectorPanel(
      scrolls: true, actionTitle: hidden ? nil : L10n.text("Generate transactions"), action: save,
      actionEnabled: !hidden && preview?.dates.isEmpty == false
    ) {
      PanelTitle(title: plan.name, subtitle: plan.displayType) {
        Button(action: edit) { Label(L10n.text("Edit"), systemImage: "pencil") }
          .buttonStyle(.borderless)
          .foregroundStyle(WorkbenchStyle.teal)
          .help(L10n.text("Edit investment plan"))
      }
      InspectorSummary {
        InspectorMetric(L10n.text("Amount")) {
          FinancialValue(plan.displayAmount(in: model.document))
        }
        Divider()
        InspectorMetric(L10n.text("Interval")) { Text(plan.intervalSummary) }
      }
      details
      Divider()
      FinancialContent(minHeight: 46) {
        if (1..<100).contains(plan.interval) {
          singleExecution
          Divider()
        }
        dueDates(preview)
      }
    }
    .disabled(saving)
    .interactiveDismissDisabled(saving)
    .accessibilityIdentifier("investment-plan-inspector")
    .onChange(of: through) { _, _ in invalidate() }
    .onChange(of: model.documentRevision) { _, _ in invalidate() }
    .sheet(item: $monthDraft) { draft in
      BookPlanMonthSheet(model: model, draft: draft, didBook: { monthMessage = $0 })
    }
    .onAppear {
      if initialPreviewThrough != nil, !hidden { checkDueDates() }
      if showsMonthSheet, !showedMonthPreview, !hidden {
        showedMonthPreview = true
        openMonth()
      }
    }
  }

  private var singleExecution: some View {
    VStack(alignment: .leading, spacing: 8) {
      PanelTitle(L10n.text("Single execution"))
      if let next = try? nextOpenPlanDate(plan, in: model.document) {
        Text(L10n.text("Next open date · %@", WorkbenchFormat.dayLabel(next)))
          .font(.subheadline).foregroundStyle(.secondary)
      }
      Button(action: openMonth) {
        Label(L10n.text("Book month …"), systemImage: "calendar.badge.plus")
          .frame(maxWidth: .infinity)
      }
      .cockpitProminentButtonStyle().disabled(!model.databaseReady)
      .accessibilityIdentifier("investment-plan-book-month")
      if let monthMessage {
        Label(monthMessage, systemImage: "checkmark.circle").font(.subheadline)
      }
      if let monthError {
        Label(monthError, systemImage: "exclamationmark.triangle")
          .font(.caption).foregroundStyle(WorkbenchStyle.negative)
      }
    }
  }

  private func openMonth() {
    monthError = nil
    do {
      monthDraft = try PlanMonthDraft(plan: plan, document: model.document,
        stamp: DocumentStamp(identity: model.documentIdentity, revision: model.documentRevision),
        today: showsMonthSheet ? initialPreviewThrough ?? Date() : Date())
    } catch { monthError = error.localizedDescription }
  }

  private var details: some View {
    VStack(alignment: .leading, spacing: 7) {
      PanelTitle(L10n.text("Details"))
      InspectorValueRow(L10n.text("Start date")) { Text(WorkbenchFormat.dayLabel(plan.start)) }
      Divider()
      InspectorValueRow(L10n.text("Executions")) {
        Text(plan.transactionIds.count, format: .number)
      }
    }
  }

  private func dueDates(_ preview: PlanPreviewSnapshot?) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      PanelTitle(L10n.text("Due dates"))
      DatePicker(L10n.text("Dates through"), selection: $until, displayedComponents: .date)
      Button(L10n.text("Check due dates"), action: checkDueDates)
        .buttonStyle(.bordered)
      if let preview {
        if preview.dates.isEmpty {
          Text(L10n.text("No due dates.")).font(.subheadline).foregroundStyle(.secondary)
        } else {
          Text(L10n.text("Due dates: %@", preview.dates.count.formatted())).font(.subheadline.weight(.semibold))
          ScrollView {
            LazyVStack(alignment: .leading, spacing: 6) {
              ForEach(preview.dates, id: \.self) { date in
                Text(WorkbenchFormat.dayLabel(date)).monospacedDigit()
              }
            }.frame(maxWidth: .infinity, alignment: .leading)
          }.frame(maxHeight: 140)
        }
      }
      if let error {
        Label(error, systemImage: "exclamationmark.triangle")
          .font(.caption).foregroundStyle(WorkbenchStyle.negative)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
  }

  private func invalidate() {
    snapshot = nil
    error = nil
  }

  private func checkDueDates() {
    invalidate()
    do {
      guard model.databaseReady else {
        throw ViewInputError(L10n.text("The database is unavailable."))
      }
      guard openedIdentity == model.documentIdentity,
        model.document.plans.first(where: { $0.id == plan.id }) == plan
      else {
        throw ViewInputError(L10n.text("The portfolio or investment plan changed. Reopen this window."))
      }
      snapshot = try PlanPreviewSnapshot.create(
        document: model.document, identity: model.documentIdentity, revision: model.documentRevision,
        planId: plan.id, until: through)
    } catch let failure {
      error = failure.localizedDescription
    }
  }

  private func save() {
    guard !saving, !hidden else { return }
    guard let preview = currentPreview, !preview.dates.isEmpty else {
      error = L10n.text("Check the due dates first.")
      return
    }
    let expected = DocumentStamp(model)
    let planID = plan.id
    let dates = preview.dates
    let until = preview.until
    saving = true
    Task {
      defer { saving = false }
      guard expected == DocumentStamp(model), model.databaseReady else { return }
      if await model.updateDocumentInBackground("Sparplanbuchungen erzeugt", { document in
        guard let index = document.plans.firstIndex(where: { $0.id == planID }) else {
          throw ViewInputError(L10n.text("The investment plan is missing."))
        }
        let result = try generatePlanTransactions(
          document, planId: planID, until: until, allocateId: { UUID().uuidString })
        guard result.dates == dates else {
          throw ViewInputError(L10n.text("The due dates changed. Check them again."))
        }
        document.transactions.append(contentsOf: result.transactions)
        document.plans[index].transactionIds = result.planTransactionIds
      }) {
        if expected.identity == model.documentIdentity { invalidate() }
      } else {
        guard expected.identity == model.documentIdentity else { return }
        error = model.error
        model.error = nil
      }
    }
  }
}
