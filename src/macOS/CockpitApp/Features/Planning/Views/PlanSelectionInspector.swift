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
  @State private var until: Date
  @State private var snapshot: PlanPreviewSnapshot?
  @State private var error: String?
  @State private var openedIdentity: UUID
  private let initialPreviewThrough: Date?
  private let edit: () -> Void

  init(
    plan: InvestmentPlan, model: FeatureModel, initialPreviewThrough: Date?,
    edit: @escaping () -> Void
  ) {
    self.plan = plan
    self.model = model
    self.initialPreviewThrough = initialPreviewThrough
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
        dueDates(preview)
      }
    }
    .accessibilityIdentifier("investment-plan-inspector")
    .onChange(of: through) { _, _ in invalidate() }
    .onChange(of: model.documentRevision) { _, _ in invalidate() }
    .onAppear {
      if initialPreviewThrough != nil, !hidden { checkDueDates() }
    }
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
    guard !hidden else { return }
    guard let preview = currentPreview, !preview.dates.isEmpty else {
      error = L10n.text("Check the due dates first.")
      return
    }
    if model.updateDocument("Sparplanbuchungen erzeugt", { document in
      guard preview.isCurrent(
        document: document, identity: model.documentIdentity, revision: model.documentRevision,
        databaseReady: model.databaseReady)
      else {
        throw ViewInputError(L10n.text("The portfolio or investment plan changed since the preview. Check again."))
      }
      guard let index = document.plans.firstIndex(where: { $0.id == plan.id }) else {
        throw ViewInputError(L10n.text("The investment plan is missing."))
      }
      let result = try generatePlanTransactions(
        document, planId: plan.id, until: preview.until, allocateId: { UUID().uuidString })
      guard result.dates == preview.dates else {
        throw ViewInputError(L10n.text("The due dates changed. Check them again."))
      }
      document.transactions.append(contentsOf: result.transactions)
      document.plans[index].transactionIds = result.planTransactionIds
    }) {
      invalidate()
    } else {
      error = model.error
      model.error = nil
    }
  }
}
