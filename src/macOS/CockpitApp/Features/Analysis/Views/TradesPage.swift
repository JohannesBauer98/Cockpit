import AnalysisState
import AppContracts
import AppInterface
import DesignSystem
import PortfolioCore
import SwiftUI

package struct TradesPage: View {
  @ObservedObject package var model: FeatureModel
  @Environment(\.assetVisibility) private var visibility
  @Environment(\.hidesFinancialValues) private var hidesFinancialValues
  package let onSecurity: (String) -> Void
  @State private var report: TradeCollection?
  @State private var status: TradeStatusFilter = .all
  @State private var outcome: TradeOutcomeFilter = .all
  @State private var search = ""
  @State private var selectedId: String?
  @State private var completed: AnalysisKey?
  @State private var error: String?

  private var key: AnalysisKey { AnalysisKey(model) }
  private var pending: Bool { completed != key }

  package var body: some View {
    let document = model.document
    let names = Dictionary(
      document.securities.map { ($0.id, $0.name) } + document.portfolios.map { ($0.id, $0.name) },
      uniquingKeysWith: { first, _ in first })
    let securities = visibility.visibleSecurityIDs(in: document)
    let portfolios = visibility.visiblePortfolioIDs(in: document)
    let all = (pending ? [] : report.map(TradeReportRow.rows) ?? []).filter {
      securities.contains($0.securityId) && portfolios.contains($0.portfolioId)
    }
    let rows = all.filter {
      $0.matches(status, outcome, search: WorkbenchFormat.trimmed(search), names: names)
    }
    PageTitle(
      title: "Trades", subtitle: L10n.text("Open positions and completed trades by portfolio.")
    ) {
      ViewThatFits(in: .horizontal) {
        HStack { ReportScopePicker(model: model); PeriodPicker(model: model) }
        VStack(alignment: .trailing) { ReportScopePicker(model: model); PeriodPicker(model: model) }
      }
    }
    if !pending {
      if let error {
        DataWarnings(title: L10n.text("Report Failed"), messages: [error], maxMessageHeight: 100)
      }
      DataWarnings(
        title: L10n.text("Trade Notes"), messages: report?.warnings ?? [], maxMessageHeight: 100)
    }
    Panel {
      VStack(alignment: .leading, spacing: 0) {
        VStack(alignment: .leading, spacing: 12) {
          PanelTitle(
            L10n.text("Trade Positions"),
            pending
              ? nil
              : L10n.text(
                "%@ of %@ in the selected report", String(rows.count), String(all.count)))
          filters
        }.padding(WorkbenchStyle.panelInset)
        Divider()
        if pending {
          ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if !rows.isEmpty {
          WorkbenchColumns(
            minimumPrimaryWidth: 650, secondaryWidth: selectedId == nil ? 0 : 290,
            spacing: selectedId == nil ? 0 : 14
          ) {
            table(rows, names: names)
            if let trade = rows.first(where: { $0.id == selectedId }) {
              inspector(trade, names: names)
            } else { Color.clear.frame(width: 0, height: 0) }
          }
        } else {
          EmptyPanel(
            L10n.text("No Matching Trades"),
            L10n.text("Change the period, reporting scope or filters.")
          )
          .frame(maxHeight: .infinity)
        }
      }
      .clipShape(RoundedRectangle(cornerRadius: WorkbenchStyle.panelCorner))
    }.task(id: key) { selectedId = nil; await load() }
    .onChange(of: rows.map(\.id)) { _, ids in
      if let selectedId, !ids.contains(selectedId) { self.selectedId = nil }
    }
  }

  private func inspector(_ trade: TradeReportRow, names: [String: String]) -> some View {
    let bookings = model.document.transactions.filter { trade.transactionIDs.contains($0.id) }
    return Panel {
      ScrollView {
        VStack(alignment: .leading, spacing: 12) {
          PanelTitle(names[trade.securityId] ?? L10n.text("Security"), names[trade.portfolioId])
          Text(L10n.text("Result")).font(.caption).foregroundStyle(.secondary)
          FinancialValue(WorkbenchFormat.money(trade.profitLoss, trade.currency))
            .font(.title2.weight(.semibold)).monospacedDigit()
          LabeledContent(L10n.text("Entry")) {
            FinancialValue(WorkbenchFormat.money(trade.entry, trade.currency))
          }
          LabeledContent(L10n.text("Current / Exit")) {
            FinancialValue(WorkbenchFormat.money(trade.currentOrExit, trade.currency))
          }
          LabeledContent(L10n.text("Shares")) {
            FinancialValue(WorkbenchFormat.number(trade.shares))
          }
          Text(L10n.text("%@ days", String(trade.holdingDays))).foregroundStyle(.secondary)
          Button(L10n.text("Open details")) { onSecurity(trade.securityId) }
          Divider()
          Text(L10n.text("Original transactions")).font(.headline)
          ForEach(bookings) { row in
            VStack(alignment: .leading, spacing: 3) {
              Text(WorkbenchFormat.dayLabel(row.date) + " · " + bookingLabel(row.type))
                .font(.caption).foregroundStyle(.secondary)
              FinancialValue(WorkbenchFormat.money(row.amount, row.currency)).monospacedDigit()
            }
          }
        }.padding(WorkbenchStyle.panelInset)
      }.frame(minHeight: 260, maxHeight: 460)
    }.accessibilityIdentifier("trade-selection-inspector")
  }

  private var filters: some View {
    HStack(spacing: 12) {
      Picker(L10n.text("Trade Status"), selection: $status) {
        ForEach(TradeStatusFilter.allCases) { filter in
          Text(filter == .open ? L10n.text("Open", key: "trade.open") : L10n.legacyText(filter.rawValue))
            .tag(filter)
        }
      }.pickerStyle(.segmented).labelsHidden().frame(width: 248)
      SearchField(
        placeholder: L10n.text("Search Securities or Portfolios"), value: $search,
        maxWidth: .infinity)
      Picker(L10n.text("Result"), selection: $outcome) {
        ForEach(TradeOutcomeFilter.allCases) { Text(L10n.legacyText($0.rawValue)).tag($0) }
      }.labelsHidden().frame(width: 160)
    }
  }

  private func load() async {
    let key = key
    let request = ReportAnalysisRequest(model)
    error = nil
    do {
      report = try await calculateReport {
        let context = try request.prepare()
        return try collectClosedTrades(context.document, options: context.options)
      }
    } catch let failure {
      if !Task.isCancelled {
        error = failure.localizedDescription
        report = nil
      }
    }
    if !Task.isCancelled { completed = key }
  }

  private func table(_ rows: [TradeReportRow], names: [String: String]) -> some View {
    SortableTable(rows, selection: $selectedId) { sort in
      TableColumn(
        L10n.text("Security / Portfolio"),
        sortUsing: sort.text(
          "security", { (names[$0.securityId] ?? "") + " / " + (names[$0.portfolioId] ?? "") })
      ) { trade in
        let security = names[trade.securityId] ?? L10n.text("Security")
        let portfolio = names[trade.portfolioId] ?? L10n.text("Portfolio")
        VStack(alignment: .leading, spacing: 3) {
          Button {
            onSecurity(trade.securityId)
          } label: {
            Text(security).fontWeight(.medium).lineLimit(1)
          }
          .buttonStyle(.plain).help(security)
          Text(portfolio).font(.caption).foregroundStyle(.secondary).lineLimit(1).help(portfolio)
        }
        .padding(.vertical, 3)
      }.width(min: 190, ideal: 260)
      TableColumn(
        L10n.text("Direction"), sortUsing: sort.text("direction", { $0.isLong ? "Long" : "Short" })
      ) { Text($0.isLong ? "Long" : "Short") }.width(
        min: 49, ideal: 59, max: 72)
      TableColumn(L10n.text("Start date"), sortUsing: sort.text("start", { $0.start })) { trade in
        Text(WorkbenchFormat.dayLabel(trade.start)).monospacedDigit()
      }.width(min: 70, ideal: 80, max: 90)
      TableColumn(L10n.text("End"), sortUsing: sort.text("end", { $0.end })) { trade in
        if let end = trade.end {
          Text(WorkbenchFormat.dayLabel(end)).monospacedDigit()
        } else {
          Text(L10n.text("Open", key: "trade.open"))
            .font(.caption.weight(.medium))
            .foregroundStyle(WorkbenchStyle.teal)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(WorkbenchStyle.teal.opacity(0.12), in: Capsule())
        }
      }.width(min: 70, ideal: 80, max: 90)
      TableColumn(L10n.text("Result"), sortUsing: sort.decimal("result", { $0.profitLoss })) {
        trade in
        let result = WorkbenchFormat.decimal(trade.profitLoss)
        let sign = (result ?? 0) > 0 ? "+" : ""
        let color = WorkbenchFormat.percentColor(
          result.map { NSDecimalNumber(decimal: $0).doubleValue })
        FinancialValue(sign + WorkbenchFormat.money(trade.profitLoss, trade.currency))
          .foregroundStyle(hidesFinancialValues ? .primary : color)
          .fontWeight(.medium).monospacedDigit()
      }.width(min: 80, ideal: 99).alignment(.trailing)
      TableColumn(L10n.text("Return"), sortUsing: sort.number("return", { $0.returnPercent })) {
        trade in
        VStack(alignment: .trailing, spacing: 3) {
          Text(WorkbenchFormat.percent(trade.returnPercent, signed: true))
            .foregroundStyle(WorkbenchFormat.percentColor(trade.returnPercent))
            .fontWeight(.medium)
          if let irr = trade.irr {
            Text(
              L10n.text("IRR %@", String(describing: WorkbenchFormat.percent(irr, signed: true)))
            )
            .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
          }
        }.monospacedDigit()
      }.width(min: 71, ideal: 94).alignment(.trailing)
      TableColumn(
        L10n.text("Duration"), sortUsing: sort.number("duration", { Double($0.holdingDays) })
      ) { trade in
        Text(L10n.text("%@ days", String(trade.holdingDays))).monospacedDigit()
      }.width(min: 53, ideal: 70, max: 90)
    }
    .tableStyle(.bordered)
    .alternatingRowBackgrounds(.disabled)
    .frame(minHeight: 280, maxHeight: .infinity)
  }

  package init(model: FeatureModel, onSecurity: @escaping (String) -> Void) {
    self.model = model
    self.onSecurity = onSecurity
  }
}
