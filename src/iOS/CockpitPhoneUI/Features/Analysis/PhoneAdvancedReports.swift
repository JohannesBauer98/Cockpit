import AppContracts
import AppPresentation
import PlanningState
import PortfolioCore
import SwiftUI

struct PhonePlanRun: View {
  @EnvironmentObject private var model: PhoneModel
  @State private var saving = false
  @Environment(\.hidesFinancialValues) private var hidden
  @State private var until = Date()
  @State private var preview: PlanPreviewSnapshot?
  let id: String
  let close: () -> Void

  var body: some View {
    Group {
      if let plan = model.document.plans.first(where: { $0.id == id }) {
        PhoneCard {
          PhoneRow(title: plan.name, symbol: "calendar.badge.clock")
          DatePicker(L10n.text("Until"), selection: $until, displayedComponents: .date).phoneControlRow()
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
            Task { await commit(preview) }
          }.disabled(hidden || preview.dates.isEmpty)
        }
      }
    }.disabled(saving)
    PhoneAction(title: L10n.text("Cancel"), symbol: "xmark", prominent: false, action: close)
      .disabled(saving)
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

  private func commit(_ preview: PlanPreviewSnapshot) async {
    guard !saving, !hidden, preview.until == WorkbenchFormat.iso(until),
      model.session.requireCurrentDocument(DocumentStamp(identity: preview.identity, revision: preview.revision))
    else { return }
    saving = true
    defer { saving = false }
    let id = id
    let until = preview.until
    let dates = preview.dates
    if await model.session.updateDocumentInBackground("Sparplanbuchungen erzeugt", statusMessage: nil, { document in
      guard let index = document.plans.firstIndex(where: { $0.id == id }) else {
        throw ViewInputError(L10n.text("The investment plan is missing."))
      }
      let result = try generatePlanTransactions(document, planId: id, until: until, allocateId: { UUID().uuidString })
      guard result.dates == dates, !result.transactions.isEmpty else {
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
  @Environment(\.assetVisibility) private var visibility
  @State private var selected = ""
  @State private var draft = RebalancingDraft()
  @State private var excluded: Set<String> = []
  @State private var result: SimpleRebalancing?
  @State private var task: Task<Void, Never>?
  @State private var calculating = false
  let push: (PhoneRoute) -> Void

  init(initialTaxonomy: String, push: @escaping (PhoneRoute) -> Void) {
    _selected = State(initialValue: initialTaxonomy)
    self.push = push
  }

  private var taxonomy: Taxonomy? {
    model.document.taxonomies.first { $0.id == selected } ?? model.document.taxonomies.first
  }

  var body: some View {
    PhoneCard {
      if let taxonomy {
        Picker(L10n.text("Taxonomy"), selection: Binding(get: { taxonomy.id }, set: { selected = $0 })) {
          ForEach(model.document.taxonomies) { Text($0.name).tag($0.id) }
        }.phoneControlRow()
      }
      FinancialContent(minHeight: 50) {
        Picker(L10n.text("Calculation"), selection: $draft.method) {
          ForEach(RebalancingMethod.allCases) { Text(L10n.legacyText($0.rawValue)).tag($0) }
        }.pickerStyle(.menu).phoneControlRow().accessibilityIdentifier("phone.rebalance.method")
        Picker(L10n.text("Cash Flow"), selection: $draft.direction) {
          ForEach(RebalancingDraft.Direction.allCases) { Text(L10n.legacyText($0.rawValue)).tag($0) }
        }.pickerStyle(.menu).phoneControlRow().accessibilityIdentifier("phone.rebalance.cash-flow")
        if draft.direction != .none {
          PhoneField(label: L10n.text("Amount"), value: $draft.amount, decimal: true, showsKeyboardDone: true)
            .padding(13)
        }
        if let taxonomy { includedAssets(taxonomy) }
      }
    }
    if let taxonomy {
      PhoneAction(title: L10n.text("Calculate"), symbol: "scale.3d") { calculate(taxonomy) }
        .disabled(hidden || calculating || model.reportScopeSelection != .client || assets(taxonomy).subtracting(excluded).isEmpty)
    }
    if calculating { ProgressView(L10n.text("Calculating…")) }
    if let result {
      PhoneSection(L10n.text("Proposed changes")) {
        PhoneCard {
          ForEach(result.items.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }) { item in
            if model.security(item.vehicleId) != nil {
              Button { push(.security(item.vehicleId)) } label: {
                proposal(item, currency: result.currency, next: true)
              }.buttonStyle(.plain)
            } else {
              proposal(item, currency: result.currency, next: false)
            }
            PhoneRow(title: L10n.text("Actual Value"), value: WorkbenchFormat.money(item.currentValue, result.currency))
            PhoneRow(title: L10n.text("Target After Cash Flow"), value: WorkbenchFormat.money(item.targetValue, result.currency))
            Divider()
          }
        }
      }
      if !result.warnings.isEmpty {
        PhoneMessages(title: L10n.text("Warnings"), messages: result.warnings, symbol: "exclamationmark.triangle")
      }
    }
    Color.clear.frame(height: 0)
      .onAppear { if model.isPreview, let taxonomy { calculate(taxonomy) } }
      .onChange(of: selected) { excluded = []; invalidate() }
      .onChange(of: draft) { invalidate() }
      .onChange(of: excluded) { invalidate() }
      .onChange(of: visibility) { invalidate() }
      .onChange(of: model.options) { invalidate() }
      .onChange(of: model.reportScopeSelection) { invalidate() }
      .onChange(of: model.stamp) { invalidate() }
      .onDisappear { invalidate() }
  }

  private func assets(_ taxonomy: Taxonomy) -> Set<String> {
    let hiddenAssets = visibility.hiddenSecurityIDs(in: model.document)
      .union(visibility.hiddenPortfolioIDs(in: model.document))
    return assignedRebalancingVehicles(taxonomy.root).subtracting(hiddenAssets)
  }

  private func includedAssets(_ taxonomy: Taxonomy) -> some View {
    let names = ledgerNames(model.document)
    let visible = assets(taxonomy).sorted { (names[$0] ?? $0).localizedStandardCompare(names[$1] ?? $1) == .orderedAscending }
    return DisclosureGroup {
      Button(L10n.text("Select All")) { excluded.subtract(visible) }
        .disabled(visible.allSatisfy { !excluded.contains($0) })
      Button(L10n.text("Clear Selection")) { excluded.formUnion(visible) }
        .disabled(visible.allSatisfy { excluded.contains($0) })
      ForEach(visible, id: \.self) { id in
        Toggle(names[id] ?? id, isOn: Binding(get: { !excluded.contains(id) }, set: { include in
          if include { excluded.remove(id) } else { excluded.insert(id) }
        })).padding(.vertical, 3)
      }
    } label: {
      Text(L10n.text("%@ of %@ assets included", String(visible.filter { !excluded.contains($0) }.count), String(visible.count)))
    }.padding(.horizontal, 13).padding(.vertical, 7)
  }

  private func calculate(_ taxonomy: Taxonomy) {
    guard !hidden, model.reportScopeSelection == .client else { return }
    invalidate()
    do {
      let amount = try draft.signedAmount()
      let method = draft.method
      let included = assets(taxonomy).subtracting(excluded)
      let document = model.document
      let expected = model.stamp
      var options = model.options
      options.from = options.date
      let calculationOptions = options
      calculating = true
      task = Task {
        do {
          let proposal = try await calculateReport {
            try method.calculate(document: document, taxonomyId: taxonomy.id, options: calculationOptions,
              amount: amount, included: included)
          }
          guard !Task.isCancelled, expected == model.stamp else { return }
          result = proposal
        } catch {
          guard !Task.isCancelled else { return }
          model.error = error.localizedDescription
        }
        calculating = false
      }
    } catch { model.error = error.localizedDescription }
  }

  private func proposal(_ item: SimpleRebalancingItem, currency: String, next: Bool) -> some View {
    PhoneRow(title: item.name, detail: rebalancingSolutionLabel(item), symbol: "arrow.left.arrow.right",
      value: WorkbenchFormat.money(item.change, currency), next: next)
  }

  private func invalidate() {
    task?.cancel()
    task = nil
    calculating = false
    result = nil
  }
}
