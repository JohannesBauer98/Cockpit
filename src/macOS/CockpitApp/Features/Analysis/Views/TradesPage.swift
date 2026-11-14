import AnalysisState
import AppContracts
import AppPresentation
import DesignSystem
import DesktopPortfolioControls
import PortfolioCore
import SwiftUI

package struct TradesPage<Document: ObservableObject & DocumentReading>: View {
  @ObservedObject private var reading: Document
  @ObservedObject private var settings: ReportSettings
  @Environment(\.assetVisibility) private var visibility
  @Environment(\.hidesFinancialValues) private var hidesFinancialValues
  package let onSecurity: (String) -> Void
  private let startsWithSelection: Bool
  @State private var report: TradeCollection?
  @State private var status: TradeStatusFilter = .all
  @State private var outcome: TradeOutcomeFilter = .all
  @State private var search = ""
  @State private var selectedId: String?
  @State private var completed: AnalysisKey?
  @State private var error: String?
  @State private var didSelectInitialTrade = false

  private var key: AnalysisKey {
    AnalysisKey(reading, options: settings.options, scope: settings.reportScopeSelection)
  }
  private var pending: Bool { completed != key }

  package var body: some View {
    let document = reading.document
    let assets = Dictionary(
      document.securities.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    let names = Dictionary(
      document.securities.map { ($0.id, $0.name) } + document.portfolios.map { ($0.id, $0.name) },
      uniquingKeysWith: { first, _ in first })
    let securities = visibility.visibleSecurityIDs(in: document)
    let portfolios = visibility.visiblePortfolioIDs(in: document)
    let all = (pending ? [] : report.map(TradeReportRow.rows) ?? []).filter {
      securities.contains($0.securityId) && portfolios.contains($0.portfolioId)
    }
    let rows = all.filter {
      $0.matches(status, hidesFinancialValues ? .all : outcome,
        search: WorkbenchFormat.trimmed(search), names: names)
    }
    let selected = rows.first { $0.id == selectedId }
    PageTitle(
      title: "Trades", subtitle: L10n.text("Open positions and completed trades by portfolio.")
    ) {
      ReportScopePicker(document: document, scope: $settings.reportScopeSelection)
    }
    if !pending {
      DataWarnings(
        title: L10n.text("Trade Notes"), messages: report?.warnings ?? [], maxMessageHeight: 100)
    }
    WorkbenchColumns(
      minimumPrimaryWidth: 545, secondaryWidth: selected == nil ? 0 : 338,
      spacing: selected == nil ? 0 : WorkbenchStyle.pageSpacing
    ) {
      Panel {
        VStack(alignment: .leading, spacing: 0) {
          VStack(alignment: .leading, spacing: 12) {
            PanelTitle(
              title: L10n.text("Trade Positions"),
              subtitle: pending || error != nil
                ? nil
                : L10n.text(
                  "%@ of %@ in the selected report", String(rows.count), String(all.count))
            ) {
              PeriodPicker(settings: settings)
            }
            filters
          }.padding(WorkbenchStyle.panelInset)
          Divider()
          if pending {
            ProgressView(L10n.text("Calculating Series"))
              .frame(maxWidth: .infinity, maxHeight: .infinity)
          } else if let error {
            DataWarnings(title: L10n.text("Report Failed"), messages: [error], maxMessageHeight: 100)
              .padding(WorkbenchStyle.panelInset)
              .frame(maxHeight: .infinity, alignment: .top)
          } else if rows.isEmpty {
            EmptyPanel(
              L10n.text("No Matching Trades"),
              L10n.text("Change the period, reporting scope or filters.")
            )
            .frame(maxHeight: .infinity)
          } else {
            table(rows, names: names, assets: assets)
          }
        }
      }
      if let selected {
        TradeSelectionInspector(
          trade: selected, security: assets[selected.securityId], portfolio: names[selected.portfolioId],
          document: document, openSecurity: { onSecurity(selected.securityId) })
          .id(selected.id)
      } else {
        Color.clear.frame(width: 0, height: 0).accessibilityHidden(true)
      }
    }.task(id: key) { selectedId = nil; await load() }
    .onChange(of: rows.map(\.id)) { _, ids in
      if let selectedId, !ids.contains(selectedId) { self.selectedId = nil }
      if startsWithSelection, !didSelectInitialTrade, let first = ids.first {
        didSelectInitialTrade = true
        selectedId = first
      }
    }
  }

  private var filters: some View {
    ViewThatFits(in: .horizontal) {
      HStack(spacing: 10) { statusFilter; searchField; outcomeFilter }
      VStack(alignment: .leading, spacing: 8) {
        searchField
        ViewThatFits(in: .horizontal) {
          HStack(spacing: 10) { statusFilter; outcomeFilter }
          VStack(alignment: .leading, spacing: 8) { statusFilter; outcomeFilter }
        }
      }
    }
  }

  private var statusFilter: some View {
    Picker(L10n.text("Trade Status"), selection: $status) {
      ForEach(TradeStatusFilter.allCases) { filter in
        Text(filter == .open ? L10n.text("Open", key: "trade.open") : L10n.legacyText(filter.rawValue))
          .tag(filter)
      }
    }.pickerStyle(.segmented).labelsHidden().frame(width: 210)
  }

  private var searchField: some View {
    SearchField(placeholder: L10n.text("Search Securities or Portfolios"), value: $search,
      maxWidth: .infinity)
  }

  private var outcomeFilter: some View {
    let current = hidesFinancialValues ? TradeOutcomeFilter.all : outcome
    return Menu {
      ForEach(TradeOutcomeFilter.allCases) { filter in
        Button { outcome = filter } label: {
          if filter == current {
            Label(L10n.legacyText(filter.rawValue), systemImage: "checkmark")
          } else {
            Text(L10n.legacyText(filter.rawValue))
          }
        }
      }
    } label: {
      SelectionFieldLabel(title: L10n.legacyText(current.rawValue),
        symbol: "line.3.horizontal.decrease", active: current != .all)
        .frame(width: 151)
    }
    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
    .accessibilityLabel(L10n.text("Result")).accessibilityValue(L10n.legacyText(current.rawValue))
    .disabled(hidesFinancialValues)
  }

  private func load() async {
    let key = key
    let request = ReportAnalysisRequest(document: reading.document, scope: key.scope, options: key.options)
    error = nil
    do {
      let value = try await calculateReport {
        let context = try request.prepare()
        return try collectClosedTrades(context.document, options: context.options)
      }
      guard !Task.isCancelled, key == self.key else { return }
      report = value
    } catch let failure {
      if !Task.isCancelled, key == self.key {
        error = failure.localizedDescription
        report = nil
      }
    }
    if !Task.isCancelled, key == self.key { completed = key }
  }

  private func table(
    _ rows: [TradeReportRow], names: [String: String], assets: [String: Security]
  ) -> some View {
    SortableTable(rows, selection: $selectedId) { sort in
      TableColumn(
        L10n.text("Security / Portfolio"),
        sortUsing: sort.text(
          "security", { (names[$0.securityId] ?? "") + " / " + (names[$0.portfolioId] ?? "") })
      ) { trade in
        let security = names[trade.securityId] ?? L10n.text("Security")
        let portfolio = names[trade.portfolioId] ?? L10n.text("Portfolio")
        HStack(spacing: 7) {
          TableSelectionMark(selected: selectedId == trade.id)
          SymbolTile(name: security, code: assets[trade.securityId]?.ticker)
          VStack(alignment: .leading, spacing: 2) {
            Text(security).fontWeight(.medium).lineLimit(1)
            Text(portfolio).font(.caption).foregroundStyle(.secondary).lineLimit(1)
          }
        }
        .help(security + " · " + portfolio)
        .padding(.vertical, 3)
      }.width(min: 167, ideal: 290)
      TableColumn(L10n.text("Status"), sortUsing: sort.text("status", { $0.statusTitle })) { trade in
        StatusPill(active: trade.end == nil, title: trade.statusTitle)
      }.width(min: 65, ideal: 84, max: 105)
      TableColumn(L10n.text("Start date"), sortUsing: sort.text("start", { $0.start })) { trade in
        Text(WorkbenchFormat.dayLabel(trade.start)).monospacedDigit()
          .lineLimit(1).fixedSize(horizontal: true, vertical: false)
      }.width(min: 88, ideal: 94, max: 108)
      TableColumn(L10n.text("Result"), sortUsing: sort.decimal("result", { $0.profitLoss })) {
        trade in
        let result = WorkbenchFormat.decimal(trade.profitLoss)
        let color = WorkbenchFormat.percentColor(
          result.map { NSDecimalNumber(decimal: $0).doubleValue })
        FinancialValue(trade.resultText)
          .foregroundStyle(hidesFinancialValues ? .primary : color)
          .fontWeight(.medium).monospacedDigit()
          .lineLimit(1).minimumScaleFactor(0.8)
      }.width(min: 92, ideal: 112).alignment(.trailing)
      TableColumn(L10n.text("Return"), sortUsing: sort.number("return", { $0.returnPercent })) {
        trade in
        Text(WorkbenchFormat.percent(trade.returnPercent, signed: true))
          .foregroundStyle(WorkbenchFormat.percentColor(trade.returnPercent))
          .fontWeight(.medium).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
      }.width(min: 74, ideal: 90).alignment(.trailing)
    }
    .contextMenu(forSelectionType: String.self) { ids in
      if let trade = rows.first(where: { ids.contains($0.id) }) {
        Button(L10n.text("Open details")) { onSecurity(trade.securityId) }
      }
    } primaryAction: { ids in
      if let trade = rows.first(where: { ids.contains($0.id) }) { onSecurity(trade.securityId) }
    }
    .tableStyle(.inset(alternatesRowBackgrounds: true))
    .frame(minHeight: 125, maxHeight: .infinity)
  }

  package init(
    document: Document, settings: ReportSettings, onSecurity: @escaping (String) -> Void,
    startsWithSelection: Bool = false
  ) {
    reading = document
    self.settings = settings
    self.onSecurity = onSecurity
    self.startsWithSelection = startsWithSelection
  }
}
