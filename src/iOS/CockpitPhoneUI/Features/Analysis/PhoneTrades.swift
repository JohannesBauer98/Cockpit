import AnalysisState
import AppContracts
import AppPresentation
import PortfolioCore
import SwiftUI

struct PhoneTradeFilters {
  var status = TradeStatusFilter.all
  var outcome = TradeOutcomeFilter.all
  var search = ""
}

struct PhoneTradeSelection: Hashable {
  let row: TradeReportRow
  let identity: UUID
  let revision: Int64

  init(row: TradeReportRow, stamp: DocumentStamp) {
    self.row = row
    identity = stamp.identity
    revision = stamp.revision
  }

  var stamp: DocumentStamp { DocumentStamp(identity: identity, revision: revision) }
}

struct PhoneTrades: View {
  @EnvironmentObject private var model: PhoneModel
  @Environment(\.assetVisibility) private var visibility
  @Environment(\.hidesFinancialValues) private var hidden
  @Binding var filters: PhoneTradeFilters
  @State private var result: TradeCollection?
  @State private var completed: Query?
  @State private var error: String?
  @State private var limit = 40
  let push: (PhoneRoute) -> Void

  private struct Query: Equatable {
    let stamp: DocumentStamp
    let scope: ReportScopeSelection
    let options: OverviewOptions
  }

  var body: some View {
    let document = model.document
    let query = Query(stamp: model.stamp, scope: model.reportScopeSelection, options: model.options)
    let names = ledgerNames(document)
    let securities = visibility.visibleSecurityIDs(in: document)
    let portfolios = visibility.visiblePortfolioIDs(in: document)
    let all = completed == query ? (result.map(TradeReportRow.rows) ?? []).filter {
      securities.contains($0.securityId) && portfolios.contains($0.portfolioId)
    } : []
    let rows = all.filter {
      $0.matches(filters.status, hidden ? .all : filters.outcome,
        search: WorkbenchFormat.trimmed(filters.search), names: names)
    }
    VStack(alignment: .leading, spacing: 15) {
      PhoneReportScopeControls { push(.reportSettings) }
      controls
      if completed != query {
        ProgressView(L10n.text("Calculating Series")).padding(13)
      } else if let error {
        PhoneMessages(title: L10n.text("Report Failed"), messages: [error], symbol: "exclamationmark.triangle")
      } else {
        let open = all.count { $0.end == nil }
        PhoneMetricPair(first: PhoneMetric(title: L10n.text("Open trades"), value: String(open), sensitive: false),
          second: PhoneMetric(title: L10n.text("Closed trades"), value: String(all.count - open), sensitive: false))
        PhoneSection(L10n.text("Trade Positions")) {
          if rows.isEmpty {
            PhoneEmpty(title: L10n.text("No Matching Trades"), symbol: "arrow.left.arrow.right",
              detail: L10n.text("Change the period, reporting scope or filters."))
          } else {
            Text(L10n.text("%@ of %@ in the selected report", String(rows.count), String(all.count)))
              .font(.footnote).foregroundStyle(.secondary)
            PhoneCard {
              ForEach(rows.prefix(limit)) { row in
                Button { push(.trade(PhoneTradeSelection(row: row, stamp: query.stamp))) } label: {
                  tradeRow(row, names: names)
                }.buttonStyle(.plain).accessibilityIdentifier(row.end == nil ? "phone.trade.open" : "phone.trade.closed")
                Divider().padding(.leading, 54)
              }
            }
            if rows.count > limit {
              PhoneAction(title: L10n.text("Show more"), symbol: "ellipsis", prominent: false) { limit += 40 }
            }
          }
        }
        if let result, !result.warnings.isEmpty {
          PhoneMessages(title: L10n.text("Trade Notes"), messages: result.warnings,
            symbol: "exclamationmark.triangle")
        }
      }
    }
    .task(id: query) {
      let request = ReportAnalysisRequest(document: model.document, scope: query.scope, options: query.options)
      do {
        let value = try await calculateReport {
          let context = try request.prepare()
          return try collectClosedTrades(context.document, options: context.options)
        }
        guard !Task.isCancelled else { return }
        result = value
        error = nil
      } catch {
        guard !Task.isCancelled else { return }
        result = nil
        self.error = error.localizedDescription
      }
      completed = query
    }
    .onChange(of: filters.status) { limit = 40 }
    .onChange(of: filters.outcome) { limit = 40 }
    .onChange(of: filters.search) { limit = 40 }
  }

  private var controls: some View {
    PhoneCard {
      VStack(alignment: .leading, spacing: 10) {
        PhoneReportPeriodControl()
        Picker(L10n.text("Trade Status"), selection: $filters.status) {
          ForEach(TradeStatusFilter.allCases) { item in
            Text(item == .open ? L10n.text("Open", key: "trade.open") : L10n.legacyText(item.rawValue))
              .tag(item)
          }
        }.pickerStyle(.segmented).accessibilityIdentifier("phone.trade.status")
        PhoneField(label: L10n.text("Search Securities or Portfolios"), value: $filters.search)
        Picker(L10n.text("Result"), selection: $filters.outcome) {
          ForEach(TradeOutcomeFilter.allCases) { Text(L10n.legacyText($0.rawValue)).tag($0) }
        }.pickerStyle(.menu).disabled(hidden)
      }.padding(13)
    }
  }

  private func tradeRow(_ row: TradeReportRow, names: [String: String]) -> some View {
    let status = row.end.map(WorkbenchFormat.dayLabel) ?? row.statusTitle
    return PhoneRow(title: names[row.securityId] ?? L10n.text("Security"),
      detail: [names[row.portfolioId], status].compactMap { $0 }.joined(separator: " · "),
      symbol: "arrow.left.arrow.right", value: WorkbenchFormat.money(row.profitLoss, row.currency), next: true)
  }
}

struct PhoneTradeDetails: View {
  @EnvironmentObject private var model: PhoneModel
  let selected: PhoneTradeSelection
  let push: (PhoneRoute) -> Void

  var body: some View {
    if selected.stamp == model.stamp {
      let trade = selected.row
      let names = ledgerNames(model.document)
      let bookings = trade.originalTransactions(in: model.document)
      PhoneCard {
        PhoneRow(title: names[trade.securityId] ?? L10n.text("Security"),
          detail: names[trade.portfolioId], symbol: "chart.line.uptrend.xyaxis",
          value: trade.statusTitle, sensitive: false)
      }
      PhoneMetricPair(
        first: PhoneMetric(title: L10n.text("Result"), value: trade.resultText),
        second: PhoneMetric(title: L10n.text("Return"),
          value: WorkbenchFormat.percent(trade.returnPercent, signed: true), sensitive: false))
      PhoneSection(L10n.text("Position details")) {
        PhoneCard {
          PhoneRow(title: L10n.text("Entry"), value: WorkbenchFormat.money(trade.entry, trade.currency))
          PhoneRow(title: trade.valueTitle, value: WorkbenchFormat.money(trade.currentOrExit, trade.currency))
          PhoneRow(title: L10n.text("Shares"), value: WorkbenchFormat.number(trade.shares))
          PhoneRow(title: L10n.text("Holding period"),
            value: L10n.text("%@ days", String(trade.holdingDays)), sensitive: false)
          PhoneRow(title: L10n.text("Direction"),
            value: trade.isLong ? L10n.text("Long") : L10n.text("Short"), sensitive: false)
          PhoneRow(title: L10n.text("Start date"), value: WorkbenchFormat.dayLabel(trade.start), sensitive: false)
          if let end = trade.end {
            PhoneRow(title: L10n.text("End"), value: WorkbenchFormat.dayLabel(end), sensitive: false)
          }
          if let irr = trade.irr {
            PhoneRow(title: L10n.text("IRR"), value: WorkbenchFormat.percent(irr, signed: true), sensitive: false)
          }
        }
      }
      PhoneSection(L10n.text("Original transactions")) {
        if !bookings.isEmpty {
          Text(L10n.text("These are the original amounts. They can differ from the values used for this position."))
            .font(.footnote).foregroundStyle(.secondary)
        }
        PhoneBookingRows(rows: bookings, push: push, showsTypeFirst: true)
      }
      PhoneAction(title: L10n.text("Security Details"), symbol: "chart.line.uptrend.xyaxis", prominent: false) {
        push(.security(trade.securityId))
      }
    } else {
      PhoneEmpty(title: L10n.text("The portfolio has changed. Reopen the preview."), symbol: "clock.arrow.circlepath")
    }
  }
}
