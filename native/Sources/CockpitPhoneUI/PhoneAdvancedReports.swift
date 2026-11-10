import AppContracts
import AppPresentation
import PlanningState
import PortfolioCore
import SwiftUI

struct PhonePlanRun: View {
  @EnvironmentObject private var model: PhoneModel
  @Environment(\.hidesFinancialValues) private var hidden
  @State private var until = Date()
  @State private var preview: PlanPreviewSnapshot?
  let id: String
  let close: () -> Void

  var body: some View {
    if let plan = model.document.plans.first(where: { $0.id == id }) {
      PhoneCard {
        PhoneRow(title: plan.name, symbol: "calendar.badge.clock")
        DatePicker(L10n.text("Until"), selection: $until, displayedComponents: .date).padding(13)
          .onChange(of: until) { if preview?.until != WorkbenchFormat.iso(until) { preview = nil } }
      }
      PhoneAction(title: L10n.text("Check due dates"), symbol: "calendar", prominent: false, action: check)
      if let preview {
        PhoneSection(L10n.text("Scheduled dates")) {
          if preview.dates.isEmpty { PhoneEmpty(title: L10n.text("No scheduled dates"), symbol: "calendar") }
          else {
            PhoneCard {
              ForEach(preview.dates, id: \.self) { date in
                PhoneRow(title: WorkbenchFormat.dayLabel(date), symbol: "calendar")
              }
            }
          }
        }
        PhoneAction(title: L10n.text("Generate plan transactions"), symbol: "checkmark") {
          commit(preview)
        }.disabled(hidden || preview.dates.isEmpty)
      }
    }
    PhoneAction(title: L10n.text("Cancel"), symbol: "xmark", prominent: false, action: close)
      .onAppear {
        if model.isPreview { until = model.valuationDate; check() }
      }
  }

  private func check() {
    do {
      preview = try PlanPreviewSnapshot.create(document: model.document, identity: model.stamp.identity,
        revision: model.stamp.revision, planId: id, until: WorkbenchFormat.iso(until))
    } catch { model.error = error.localizedDescription }
  }

  private func commit(_ preview: PlanPreviewSnapshot) {
    guard !hidden, preview.until == WorkbenchFormat.iso(until),
      model.session.requireCurrentDocument(DocumentStamp(identity: preview.identity, revision: preview.revision))
    else { return }
    if model.session.updateDocument("Sparplanbuchungen erzeugt", statusMessage: nil, { document in
      guard let index = document.plans.firstIndex(where: { $0.id == id }) else {
        throw ViewInputError(L10n.text("The investment plan is missing."))
      }
      let result = try generatePlanTransactions(document, planId: id, until: preview.until, allocateId: { UUID().uuidString })
      guard result.dates == preview.dates, !result.transactions.isEmpty else {
        throw ViewInputError(L10n.text("The due dates changed. Check them again."))
      }
      document.transactions += result.transactions
      document.plans[index].transactionIds = result.planTransactionIds
    }) { close() }
  }
}

struct PhoneRebalancing: View {
  @EnvironmentObject private var model: PhoneModel
  @Environment(\.hidesFinancialValues) private var hidden
  @State private var selected = ""
  @State private var amount = "0"
  @State private var result: SimpleRebalancing?

  var body: some View {
    PhoneCard {
      Picker(L10n.text("Taxonomy"), selection: $selected) {
        Text(L10n.text("Select a classification")).tag("")
        ForEach(model.document.taxonomies) { Text($0.name).tag($0.id) }
      }.padding(13).onChange(of: selected) { if !model.isPreview { result = nil } }
      FinancialContent(minHeight: 50) {
        PhoneField(label: L10n.text("Amount to invest"), value: $amount, decimal: true).padding(13)
          .onChange(of: amount) { result = nil }
      }
    }
    PhoneAction(title: L10n.text("Calculate"), symbol: "scale.3d", action: calculate)
      .disabled(selected.isEmpty || hidden)
    if let result {
      PhoneSection(L10n.text("Proposed changes")) {
        PhoneCard {
          ForEach(result.items) { item in
            PhoneRow(title: item.name, symbol: "arrow.left.arrow.right", value: WorkbenchFormat.money(item.change, result.currency))
          }
        }
      }
      if !result.warnings.isEmpty {
        PhoneMessages(title: L10n.text("Warnings"), messages: result.warnings, symbol: "exclamationmark.triangle")
      }
    }
    if model.isPreview {
      Color.clear.frame(height: 0).onAppear {
        selected = model.document.taxonomies.first?.id ?? ""
        calculate()
      }
    }
  }

  private func calculate() {
    guard !hidden else { return }
    do {
      let amount = try WorkbenchFormat.localizedDecimal(amount, label: L10n.text("Amount to invest"), fractionDigits: 2)
      let context = try model.reportScopeSelection.prepare(in: model.document, options: model.options)
      let candidates = Set(context.document.securities.map(\.id) + context.document.accounts.map(\.id))
      result = try calculateGeneralRebalancing(context.document, taxonomyId: selected, options: context.options,
        amountToInvest: amount, includedVehicleIds: candidates)
    } catch { model.error = error.localizedDescription; result = nil }
  }
}
