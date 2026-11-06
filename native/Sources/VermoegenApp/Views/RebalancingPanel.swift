import Foundation
import PortfolioCore
import SwiftUI

struct RebalancingPanel: View {
  @ObservedObject var model: AppModel
  @Environment(\.assetVisibility) private var visibility
  @Environment(\.hidesFinancialValues) private var hidesFinancialValues
  let taxonomy: Taxonomy
  let onSecurity: (String) -> Void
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

  var body: some View {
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
          L10n.text("Umschichtung simulieren"),
          L10n.text(
            "Gesamtes Portfolio · Vorschläge aus den Zielgewichten und den ausgewählten Anlagen")
        )
        Picker(L10n.text("Berechnung"), selection: $draft.method) {
          ForEach(RebalancingMethod.allCases) { Text(L10n.text($0.rawValue)).tag($0) }
        }.frame(maxWidth: 365, alignment: .leading)
        Text(
          draft.method == .general
            ? L10n.text(
              "Berücksichtigt verschachtelte Kategorien, direkte Zuordnungen und überlappende Gewichte."
            )
            : L10n.text(
              "Für vollständig und eindeutig zugeordnete Anlagen in einfachen Kategorien.")
        ).font(.caption).foregroundStyle(.secondary)
        HStack {
          Picker(L10n.text("Kapitalfluss"), selection: $draft.direction) {
            ForEach(RebalancingDraft.Direction.allCases) { Text(L10n.text($0.rawValue)).tag($0) }
          }.frame(maxWidth: 250)
          if draft.direction != .none {
            if hidesFinancialValues {
              LabeledContent(
                L10n.text("Betrag in %@", model.document.baseCurrency)
              ) {
                FinancialValue(draft.amount)
              }.frame(maxWidth: 240)
            } else {
              TextField(
                L10n.text("Betrag in %@", model.document.baseCurrency),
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
          Text(L10n.text("Der aktuelle Filter blendet alle zugeordneten Anlagen aus."))
            .font(.caption).foregroundStyle(.secondary)
        } else {
          Text(L10n.text("Weise der Klassifizierung mindestens eine Anlage zu."))
            .font(.caption).foregroundStyle(.secondary)
        }
        HStack {
          Button {
            calculate(included)
          } label: {
            Label(L10n.text("Umschichtung berechnen"), systemImage: "arrow.left.arrow.right")
          }.buttonStyle(.borderedProminent)
            .disabled(activeRequest != nil || included.isEmpty || hidesFinancialValues)
          if activeRequest != nil {
            ProgressView().controlSize(.small).accessibilityLabel(
              L10n.text("Umschichtung wird berechnet"))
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
        "%@ von %@ Anlagen einbezogen", String(describing: included.count),
        String(describing: assigned.count))
    ) {
      VStack(alignment: .leading, spacing: 7) {
        HStack {
          Button(L10n.text("Alle auswählen")) { excluded.subtract(assigned) }.disabled(
            included == assigned)
          Button(L10n.text("Auswahl leeren")) { excluded.formUnion(assigned) }.disabled(
            included.isEmpty)
        }
        ScrollView {
          LazyVStack(alignment: .leading, spacing: 4) {
            ForEach(ordered, id: \.self) { id in
              Toggle(
                names[id] ?? L10n.text("Unbekannte Anlage"),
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
    Table(rows) {
      TableColumn(L10n.text("Anlage")) { row in
        if securities.contains(row.vehicleId) {
          Button(row.name) { onSecurity(row.vehicleId) }.buttonStyle(.link)
        } else {
          Text(row.name)
        }
      }.width(min: 140, ideal: 210)
      TableColumn(L10n.text("Istwert")) { row in
        FinancialValue(WorkbenchFormat.money(row.currentValue, result.currency)).monospacedDigit()
      }.width(min: 80, ideal: 110)
      TableColumn(L10n.text("Ziel nach Kapitalfluss")) { row in
        FinancialValue(WorkbenchFormat.money(row.targetValue, result.currency)).monospacedDigit()
      }.width(min: 135, ideal: 145)
      TableColumn(L10n.text("Änderung")) { row in
        let sign = WorkbenchFormat.decimal(row.change).map {
          NSDecimalNumber(decimal: $0).doubleValue
        }
        FinancialValue(
          (sign ?? 0 > 0 ? "+" : "") + WorkbenchFormat.money(row.change, result.currency)
        ).monospacedDigit()
          .foregroundStyle(
            hidesFinancialValues ? Color.secondary : WorkbenchFormat.percentColor(sign))
      }.width(min: 84, ideal: 115)
      TableColumn(L10n.text("Lösung")) { row in FinancialValue(rebalancingSolutionLabel(row)) }
        .width(min: 135, ideal: 183)
    }
    .tableStyle(.inset(alternatesRowBackgrounds: true))
    .frame(height: tableHeight(rows.count, rowHeight: 28, maxHeight: 330))
    let sum = rows.compactMap { WorkbenchFormat.decimal($0.change) }.reduce(Decimal.zero, +)
    HStack(spacing: 4) {
      Text(L10n.text("Summe der Vorschläge"))
      FinancialValue(
        WorkbenchFormat.money(NSDecimalNumber(decimal: sum).stringValue, result.currency))
    }.font(.caption).monospacedDigit()
      .accessibilityElement(children: .combine)
    if !hidesFinancialValues,
      rows.contains(where: { (WorkbenchFormat.decimal($0.targetValue) ?? 0) < 0 })
    {
      Label(
        L10n.text("Der Vorschlag enthält negative Zielwerte."),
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
}
