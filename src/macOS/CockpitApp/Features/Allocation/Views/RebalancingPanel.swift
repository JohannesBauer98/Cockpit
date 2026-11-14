import AppContracts
import AppInterface
import DesktopComponents
import Foundation
import PortfolioCore
import SwiftUI

package struct RebalancingPanel: View {
  @ObservedObject package var model: FeatureModel
  @Environment(\.assetVisibility) private var visibility
  @Environment(\.hidesFinancialValues) private var hidesFinancialValues
  package let taxonomy: Taxonomy
  package let onSecurity: (String) -> Void
  @State private var draft = RebalancingDraft()
  @State private var excluded: Set<String> = []
  @State private var request: Request?
  @State private var result: SimpleRebalancing?
  @State private var error: String?

  private struct Request: Identifiable {
    let id = UUID()
    let taxonomyId: String
    let method: RebalancingMethod
    let key: AnalysisKey
    let options: OverviewOptions
    let amount: String
    let included: Set<String>
  }

  private var key: AnalysisKey { AnalysisKey(model, selection: taxonomy.id) }

  package var body: some View {
    let assigned = assignedRebalancingVehicles(taxonomy.root)
    let hiddenAssets = visibility.hiddenSecurityIDs(in: model.document)
      .union(visibility.hiddenPortfolioIDs(in: model.document))
    let visible = assigned.subtracting(hiddenAssets)
    let included = visible.subtracting(excluded)
    let names = ledgerNames(model.document)
    let activeRequest = request
    Panel {
      VStack(alignment: .leading, spacing: 11) {
        PanelTitle(
          L10n.text("Simulate Rebalancing"),
          L10n.text(
            "Entire portfolio · Proposals based on target weights and selected assets")
        )
        Picker(L10n.text("Calculation"), selection: $draft.method) {
          ForEach(RebalancingMethod.allCases) { Text(L10n.legacyText($0.rawValue)).tag($0) }
        }.frame(maxWidth: 365, alignment: .leading)
        Text(
          draft.method == .general
            ? L10n.text(
              "Includes nested categories, direct assignments and overlapping weights."
            )
            : L10n.text(
              "For fully and unambiguously assigned assets in simple categories.")
        ).font(.caption).foregroundStyle(.secondary)
        HStack {
          Picker(L10n.text("Cash Flow"), selection: $draft.direction) {
            ForEach(RebalancingDraft.Direction.allCases) {
              Text(L10n.legacyText($0.rawValue)).tag($0)
            }
          }.frame(maxWidth: 250)
          if draft.direction != .none {
            if hidesFinancialValues {
              LabeledContent(
                L10n.text("Amount in %@", model.document.baseCurrency)
              ) {
                FinancialValue(draft.amount)
              }.frame(maxWidth: 240)
            } else {
              TextField(
                L10n.text("Amount in %@", model.document.baseCurrency),
                text: $draft.amount
              )
              .frame(maxWidth: 240)
            }
          }
          Spacer()
        }
        if !visible.isEmpty {
          assetSelection(visible, included: included, names: names)
        } else if !assigned.isEmpty {
          Text(L10n.text("The current filter hides all assigned assets."))
            .font(.caption).foregroundStyle(.secondary)
        } else {
          Text(L10n.text("Assign at least one asset to the classification."))
            .font(.caption).foregroundStyle(.secondary)
        }
        HStack {
          Button {
            calculate(included)
          } label: {
            Label(L10n.text("Calculate Rebalancing"), systemImage: "arrow.left.arrow.right")
          }.buttonStyle(.borderedProminent)
            .disabled(activeRequest != nil || included.isEmpty || hidesFinancialValues)
          if activeRequest != nil {
            ProgressView().controlSize(.small).accessibilityLabel(
              L10n.text("Calculating Rebalancing"))
          }
        }
        if !hidesFinancialValues, let error {
          Label(error, systemImage: "exclamationmark.circle")
            .font(.subheadline).foregroundStyle(.secondary)
        }
        if let result { proposals(result) }
      }.padding(14)
    }
    .task(id: activeRequest?.id) { if let activeRequest { await run(activeRequest) } }
    .onChange(of: key) { _, _ in invalidate() }
    .onChange(of: assigned) { _, assigned in
      excluded.formIntersection(assigned)
      invalidate()
    }
    .onChange(of: visible) { _, _ in invalidate() }
    .onChange(of: draft) { _, _ in invalidate() }
    .onChange(of: excluded) { _, _ in invalidate() }
  }

  private func assetSelection(
    _ assigned: Set<String>, included: Set<String>, names: [String: String]
  ) -> some View {
    let ordered = assigned.sorted {
      let order = (names[$0] ?? $0).localizedStandardCompare(names[$1] ?? $1)
      return order == .orderedSame ? $0 < $1 : order == .orderedAscending
    }
    return DisclosureGroup(
      L10n.text(
        "%@ of %@ assets included", String(describing: included.count),
        String(describing: assigned.count))
    ) {
      VStack(alignment: .leading, spacing: 7) {
        HStack {
          Button(L10n.text("Select All")) { excluded.subtract(assigned) }.disabled(
            included == assigned)
          Button(L10n.text("Clear Selection")) { excluded.formUnion(assigned) }.disabled(
            included.isEmpty)
        }
        ScrollView {
          LazyVStack(alignment: .leading, spacing: 4) {
            ForEach(ordered, id: \.self) { id in
              Toggle(
                names[id] ?? L10n.text("Unknown Asset"),
                isOn: Binding(
                  get: { !excluded.contains(id) },
                  set: { if $0 { excluded.remove(id) } else { excluded.insert(id) } }
                )
              ).toggleStyle(.checkbox)
            }
          }.frame(maxWidth: .infinity, alignment: .leading)
        }.frame(height: min(145, CGFloat(ordered.count) * 24))
      }
      .padding(.top, 5)
    }
  }

  private func calculate(_ included: Set<String>) {
    guard !included.isEmpty else { return }
    result = nil
    error = nil
    do {
      var options = model.options
      options.from = options.date
      request = Request(
        taxonomyId: taxonomy.id, method: draft.method, key: key, options: options,
        amount: try draft.signedAmount(), included: included)
    } catch { self.error = error.localizedDescription }
  }

  private func invalidate() {
    request = nil
    result = nil
    error = nil
  }

  private func run(_ request: Request) async {
    guard request.id == self.request?.id, request.key == key else { return }
    let document = model.document
    do {
      let proposal = try await calculateReport {
        try request.method.calculate(
          document: document, taxonomyId: request.taxonomyId, options: request.options,
          amount: request.amount, included: request.included)
      }
      guard request.id == self.request?.id, request.key == key else { return }
      result = proposal
    } catch {
      guard !Task.isCancelled, request.id == self.request?.id, request.key == key else { return }
      self.error = error.localizedDescription
    }
    self.request = nil
  }

  @ViewBuilder private func proposals(_ result: SimpleRebalancing) -> some View {
    let rows = result.items.sorted {
      $0.name.localizedStandardCompare($1.name) == .orderedAscending
    }
    let securities = Set(model.document.securities.map(\.id))
    SortableTable(rows) { sort in
      TableColumn(L10n.text("Asset"), sortUsing: sort.text("asset", { $0.name })) { row in
        if securities.contains(row.vehicleId) {
          Button(row.name) { onSecurity(row.vehicleId) }.buttonStyle(.link)
        } else {
          Text(row.name)
        }
      }.width(min: 140, ideal: 210)
      TableColumn(L10n.text("Actual Value"), sortUsing: sort.decimal("actual", { $0.currentValue }))
      { row in
        FinancialValue(WorkbenchFormat.money(row.currentValue, result.currency)).monospacedDigit()
      }.width(min: 80, ideal: 110)
      TableColumn(
        L10n.text("Target After Cash Flow"), sortUsing: sort.decimal("target", { $0.targetValue })
      ) { row in
        FinancialValue(WorkbenchFormat.money(row.targetValue, result.currency)).monospacedDigit()
      }.width(min: 135, ideal: 145)
      TableColumn(L10n.text("Change"), sortUsing: sort.decimal("change", { $0.change })) { row in
        let sign = WorkbenchFormat.decimal(row.change).map {
          NSDecimalNumber(decimal: $0).doubleValue
        }
        FinancialValue(
          (sign ?? 0 > 0 ? "+" : "") + WorkbenchFormat.money(row.change, result.currency)
        ).monospacedDigit()
          .foregroundStyle(
            hidesFinancialValues ? Color.secondary : WorkbenchFormat.percentColor(sign))
      }.width(min: 84, ideal: 115)
      TableColumn(
        L10n.text("Solution"),
        sortUsing: sort.text("solution", financial: true, { rebalancingSolutionLabel($0) })
      ) { row in FinancialValue(rebalancingSolutionLabel(row)) }
      .width(min: 135, ideal: 183)
    }
    .tableStyle(.inset(alternatesRowBackgrounds: true))
    .frame(height: tableHeight(rows.count, rowHeight: 28, maxHeight: 330))
    let sum = rows.compactMap { WorkbenchFormat.decimal($0.change) }.reduce(Decimal.zero, +)
    HStack(spacing: 4) {
      Text(L10n.text("Total Proposed Adjustments"))
      FinancialValue(
        WorkbenchFormat.money(NSDecimalNumber(decimal: sum).stringValue, result.currency))
    }.font(.caption).monospacedDigit()
      .accessibilityElement(children: .combine)
    if !hidesFinancialValues,
      rows.contains(where: { (WorkbenchFormat.decimal($0.targetValue) ?? 0) < 0 })
    {
      Label(
        L10n.text("The proposal contains negative target values."),
        systemImage: "exclamationmark.triangle"
      )
      .font(.caption).foregroundStyle(.secondary)
    }
    if !hidesFinancialValues {
      ForEach(result.warnings, id: \.self) { warning in
        Label(warning, systemImage: "exclamationmark.triangle")
          .font(.caption).foregroundStyle(.secondary)
      }
    }
  }

  package init(model: FeatureModel, taxonomy: Taxonomy, onSecurity: @escaping (String) -> Void) {
    self.model = model
    self.taxonomy = taxonomy
    self.onSecurity = onSecurity
  }
}
