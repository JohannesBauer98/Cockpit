import Foundation
import PortfolioCore
import PortfolioIO
import SwiftUI

struct GroupedAccountsPage: View {
  @ObservedObject var model: AppModel
  @Environment(\.assetVisibility) private var visibility
  let onSecurity: (String) -> Void
  let openBookings: (LedgerDetailTarget) -> Void
  @State private var selectedId: String?
  @State private var editor: EditableItem<PortfolioGroup>?
  @State private var overview: Overview?
  @State private var pending = false
  @State private var error: String?
  @State private var returnChart = false

  var body: some View {
    let groups = model.document.portfolioGroups ?? []
    let selected = groups.first { $0.id == selectedId } ?? groups.first
    let hasMembers = !model.document.accounts.isEmpty || !model.document.portfolios.isEmpty
    PageTitle(
      title: "Kontengruppen",
      subtitle: "Werte ausgewählte Konten und Depots gemeinsam aus."
    ) {
      Button {
        editor = EditableItem(row: nil)
      } label: {
        Label("Gruppe anlegen", systemImage: "plus")
      }.buttonStyle(.borderedProminent).disabled(!hasMembers)
    }
    DataWarnings(
      title: "Hinweise zu importierten Gruppen",
      messages: model.document.warnings.filter { $0.hasPrefix("PP-Gruppe ") })
    if let selected {
      HStack {
        Picker(
          "Kontengruppe", selection: Binding(get: { selected.id }, set: { selectedId = $0 })
        ) {
          ForEach(groups) { group in Text(group.name).tag(group.id) }
        }.frame(maxWidth: 290)
        Button {
          editor = EditableItem(row: selected)
        } label: {
          Label("Bearbeiten", systemImage: "pencil")
        }
        Spacer(minLength: 0)
        PeriodPicker(model: model)
      }
      if let error {
        DataWarnings(title: "Kontengruppe konnte nicht bewertet werden", messages: [error])
      }
      if pending {
        Panel {
          ProgressView("Kontengruppe wird bewertet").frame(maxWidth: .infinity, minHeight: 125)
        }
      } else if let overview {
        summary(overview)
      }
      memberPanel(selected, overview: overview)
      if let overview, !overview.holdings.isEmpty {
        Panel {
          VStack(alignment: .leading, spacing: 8) {
            PanelTitle("Bestände der Gruppe", "Offene Positionen der ausgewählten Depots")
              .padding([.horizontal, .top], 14)
            HoldingsTable(
              holdings: overview.holdings, document: model.document, onSecurity: onSecurity)
          }
        }
      }
    } else {
      Panel {
        EmptyPanel(
          title: "Noch keine Kontengruppen",
          message: "Eine Gruppe kann Konten und Depots aus deinem Portfolio gemeinsam auswerten.",
          symbol: "rectangle.3.group"
        ) {
          if hasMembers {
            Button("Erste Gruppe anlegen") { editor = EditableItem(row: nil) }
              .buttonStyle(.borderedProminent)
          } else {
            Button("Konten und Depots öffnen") { model.selection = .accounts }
          }
        }
      }
    }
    Color.clear.frame(height: 0)
      .task(id: AnalysisKey(model, selection: selected?.id ?? "")) { await load(selected) }
      .sheet(item: $editor) { item in
        PortfolioGroupEditor(original: item.row, model: model) { selectedId = $0 }
      }
  }

  private func load(_ selected: PortfolioGroup?) async {
    guard let selected else { return }
    let document = model.document
    let base = model.options
    let options = OverviewOptions(
      date: base.date, from: base.from, currency: base.currency, costMethod: base.costMethod)
    pending = true
    error = nil
    overview = nil
    do {
      let result = try await Task.detached {
        try calculateGroupOverview(document, group: selected, options: options)
      }.value
      if !Task.isCancelled { overview = result }
    } catch let failure {
      if !Task.isCancelled { error = failure.localizedDescription }
    }
    if !Task.isCancelled { pending = false }
  }

  @ViewBuilder private func summary(_ value: Overview) -> some View {
    DataWarnings(title: "Bewertungshinweise", messages: valuationWarnings(value))
    LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 10)], spacing: 10) {
      MetricCard(
        title: "Gruppenvermögen",
        value: WorkbenchFormat.money(value.totalValue, value.baseCurrency),
        detail: "Stand \(WorkbenchFormat.dayLabel(value.date))", symbol: "rectangle.3.group",
        featured: true)
      MetricCard(
        title: "Konten", value: WorkbenchFormat.money(value.cashValue, value.baseCurrency),
        detail: "Guthaben in Berichtswährung", symbol: "wallet.bifold")
      MetricCard(
        title: "Wertpapiere",
        value: WorkbenchFormat.money(value.securitiesValue, value.baseCurrency),
        detail: "Marktwert in Berichtswährung", symbol: "chart.xyaxis.line")
      MetricCard(
        title: "Zeitgewichtete Rendite", value: WorkbenchFormat.percent(value.twr, signed: true),
        detail: "IZF \(WorkbenchFormat.percent(value.irr, signed: true))", symbol: "waveform.path",
        detailColor: WorkbenchFormat.percentColor(value.irr))
    }
    Panel {
      VStack(alignment: .leading, spacing: 10) {
        PanelTitle(
          title: "Entwicklung der Gruppe",
          subtitle: returnChart
            ? "Kumulierte zeitgewichtete Rendite" : "Marktwert und Kapitalflüsse"
        ) {
          Picker("Diagramm", selection: $returnChart) {
            Text("Vermögen").tag(false)
            Text("Rendite").tag(true)
          }.pickerStyle(.segmented).labelsHidden().frame(maxWidth: 160)
        }
        WealthChart(points: value.timeline, currency: value.baseCurrency, returnSeries: returnChart)
      }.padding(14)
    }
  }

  private struct Member: Identifiable {
    let id: LedgerDetailTarget
    let name: String
    let role: String
    let weight: Int?
    let detail: String
  }

  private func memberPanel(_ group: PortfolioGroup, overview: Overview?) -> some View {
    let document = model.document
    let accounts = Set(group.accountIds)
    let portfolioIds = Set(group.portfolioIds)
    let portfolios = visibility.portfolios(in: document).filter { portfolioIds.contains($0.id) }
    let balances = Dictionary(
      uniqueKeysWithValues: (overview?.balances ?? []).map { ($0.accountId, $0) })
    let positions = Dictionary(
      grouping: visibility.visibleHoldings(overview?.holdings ?? [], in: document), by: \.portfolioId)
    let rows =
      document.accounts.filter { accounts.contains($0.id) }.map {
        Member(
          id: .account($0.id), name: $0.name, role: "Konto", weight: group.accountWeight($0.id),
          detail: WorkbenchFormat.money(balances[$0.id]?.balance, $0.currency))
      }
      + portfolios.map {
        Member(
          id: .portfolio($0.id), name: assetStatusLabel($0.name, retired: $0.retired),
          role: "Depot", weight: group.portfolioWeight($0.id),
          detail: overview == nil ? "—" : "\(positions[$0.id]?.count ?? 0) offene Positionen")
      }
    return Panel {
      VStack(alignment: .leading, spacing: 8) {
        PanelTitle("Mitglieder", "\(accounts.count) Konten · \(portfolios.count) Depots")
          .padding([.horizontal, .top], 14)
        if portfolioGroupHasSharedOwnerID(group, in: document) {
          Text("Konto und Depot teilen eine ID. Diese Gruppe kann nur in Vermögen gespeichert werden.")
            .font(.caption).foregroundStyle(.secondary).padding(.horizontal, 14)
        }
        if rows.isEmpty {
          EmptyPanel(
            "Keine sichtbaren Mitglieder",
            "Inaktive Depots kannst du unter Einstellungen → Allgemein einblenden.")
        } else {
          Table(rows) {
            TableColumn("Name") { row in
              Button(row.name) { openBookings(row.id) }.buttonStyle(.link).lineLimit(1)
            }.width(min: 135, ideal: 230)
            TableColumn("Art", value: \.role).width(min: 67, ideal: 98)
            TableColumn("Anteil") { row in
              FinancialValue(GroupWeightDraft.display(row.weight)).monospacedDigit()
            }.width(min: 64, ideal: 85)
            TableColumn("Saldo oder Bestand") { row in FinancialValue(row.detail).monospacedDigit() }
              .width(min: 115, ideal: 165)
          }.tableStyle(.inset(alternatesRowBackgrounds: true))
            .frame(height: tableHeight(rows.count, rowHeight: 25, maxHeight: 250))
        }
      }
    }
  }
}
