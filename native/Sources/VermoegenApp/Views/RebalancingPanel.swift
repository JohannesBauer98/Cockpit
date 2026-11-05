import Foundation
import PortfolioCore
import SwiftUI

struct RebalancingPanel: View {
  @ObservedObject var model: AppModel
  let taxonomy: Taxonomy
  let onSecurity: (String) -> Void
  @State private var direction: Direction = .none
  @State private var amount = ""
  @State private var includeAssigned = false
  @State private var request: Request?
  @State private var result: SimpleRebalancing?
  @State private var error: String?
  @State private var pending = false

  private enum Direction: String, CaseIterable, Identifiable {
    case none = "Ohne Kapitalfluss"
    case deposit = "Anlagebetrag"
    case withdrawal = "Entnahme"
    var id: Self { self }
  }

  private struct Request: Equatable {
    let id = UUID()
    let taxonomyId: String
    let options: OverviewOptions
    let amount: String
    let included: Set<String>
  }

  private var assigned: Set<String> {
    func ids(_ category: Classification) -> Set<String> {
      category.children.reduce(into: Set(category.assignments.map(\.vehicleId))) {
        $0.formUnion(ids($1))
      }
    }
    return ids(taxonomy.root)
  }

  var body: some View {
    let assigned = assigned
    let names = ledgerNames(model.document)
    Panel {
      VStack(alignment: .leading, spacing: 11) {
        PanelTitle(
          "Umschichtung simulieren",
          "Berechnet Änderungen für vollständig zugeordnete Kategorien mit bis zu zwei Anlagen je Blatt."
        )
        HStack {
          Picker("Kapitalfluss", selection: $direction) {
            ForEach(Direction.allCases) { Text($0.rawValue).tag($0) }
          }.frame(maxWidth: 250)
          if direction != .none {
            TextField("Betrag in \(model.document.baseCurrency)", text: $amount)
              .frame(maxWidth: 240)
          }
          Spacer()
        }
        Toggle(
          "\(assigned.count) zugeordnete Anlagen einbeziehen", isOn: $includeAssigned
        ).disabled(assigned.isEmpty)
        if !assigned.isEmpty {
          DisclosureGroup("Zugeordnete Anlagen anzeigen") {
            Text(assigned.map { names[$0] ?? "Unbekannte Anlage" }.sorted().joined(separator: ", "))
              .font(.caption).foregroundStyle(.secondary).textSelection(.enabled).padding(.top, 4)
          }
        }
        HStack {
          Button {
            calculate(assigned)
          } label: {
            Label("Umschichtung berechnen", systemImage: "arrow.left.arrow.right")
          }.buttonStyle(.borderedProminent).disabled(
            pending || !includeAssigned || assigned.isEmpty)
          if pending { ProgressView().controlSize(.small) }
        }
        if let error {
          Label(error, systemImage: "exclamationmark.circle")
            .font(.subheadline).foregroundStyle(.secondary)
        }
        if let result { proposals(result) }
      }.padding(14)
    }
    .task(id: request) { await run() }
    .onChange(of: AnalysisKey(model, selection: taxonomy.id)) { _, _ in invalidate() }
    .onChange(of: assigned) { _, _ in
      includeAssigned = false
      invalidate()
    }
    .onChange(of: direction) { _, _ in invalidate() }
    .onChange(of: amount) { _, _ in invalidate() }
    .onChange(of: includeAssigned) { _, _ in invalidate() }
  }

  private func calculate(_ included: Set<String>) {
    do {
      let signed: String
      if direction == .none {
        signed = "0"
      } else {
        let value = try WorkbenchFormat.localizedDecimal(amount, label: "Betrag", fractionDigits: 2)
        guard let parsed = WorkbenchFormat.decimal(value), parsed > 0 else {
          throw ViewInputError("Gib einen Betrag größer als null ein.")
        }
        signed = direction == .withdrawal ? "-" + value : value
      }
      let base = model.options
      let options = OverviewOptions(
        date: base.date, from: base.date, portfolioId: base.portfolioId, accountId: base.accountId,
        currency: base.currency, costMethod: base.costMethod,
        includeReferenceAccount: base.includeReferenceAccount)
      request = Request(
        taxonomyId: taxonomy.id, options: options, amount: signed, included: included)
    } catch { self.error = error.localizedDescription }
  }

  private func invalidate() {
    request = nil
    result = nil
    error = nil
    pending = false
  }

  private func run() async {
    guard let request else { return }
    let document = model.document
    let key = AnalysisKey(model, selection: taxonomy.id)
    pending = true
    result = nil
    error = nil
    do {
      let proposal = try await Task.detached {
        try calculateSimpleRebalancing(
          document, taxonomyId: request.taxonomyId, options: request.options,
          amountToInvest: request.amount, includedVehicleIds: request.included)
      }.value
      if !Task.isCancelled && key == AnalysisKey(model, selection: taxonomy.id) {
        result = proposal
      }
    } catch {
      if !Task.isCancelled { self.error = error.localizedDescription }
    }
    if !Task.isCancelled { pending = false }
  }

  @ViewBuilder private func proposals(_ result: SimpleRebalancing) -> some View {
    let rows = result.items.sorted {
      $0.name.localizedStandardCompare($1.name) == .orderedAscending
    }
    let securities = Set(model.document.securities.map(\.id))
    Table(rows) {
      TableColumn("Anlage") { row in
        if securities.contains(row.vehicleId) {
          Button(row.name) { onSecurity(row.vehicleId) }.buttonStyle(.link)
        } else {
          Text(row.name)
        }
      }.width(min: 140, ideal: 210)
      TableColumn("Istwert") { row in
        Text(WorkbenchFormat.money(row.currentValue, result.currency)).monospacedDigit()
      }.width(min: 80, ideal: 110)
      TableColumn("Ziel nach Kapitalfluss") { row in
        Text(WorkbenchFormat.money(row.targetValue, result.currency)).monospacedDigit()
      }.width(min: 135, ideal: 145)
      TableColumn("Änderung") { row in
        let sign = WorkbenchFormat.decimal(row.change).map {
          NSDecimalNumber(decimal: $0).doubleValue
        }
        Text((sign ?? 0 > 0 ? "+" : "") + WorkbenchFormat.money(row.change, result.currency))
          .monospacedDigit().foregroundStyle(WorkbenchFormat.percentColor(sign))
      }.width(min: 84, ideal: 115)
      TableColumn("Lösung") { row in
        if row.ambiguous {
          Text("Mehrdeutig").help("Mehrere Vorschläge können das gleiche Kategorieziel erreichen.")
        } else if !row.exact {
          Text("Näherung")
        } else {
          Text("Eindeutig")
        }
      }.width(min: 72, ideal: 94)
    }
    .tableStyle(.inset(alternatesRowBackgrounds: true))
    .frame(height: tableHeight(rows.count, rowHeight: 28, maxHeight: 330))
    if rows.contains(where: { (WorkbenchFormat.decimal($0.targetValue) ?? 0) < 0 }) {
      Label(
        "Die gewählte Entnahme ergibt negative Zielwerte.", systemImage: "exclamationmark.triangle"
      )
      .font(.caption).foregroundStyle(.secondary)
    }
    DataWarnings(title: "Hinweise zur Umschichtung", messages: result.warnings)
  }
}
