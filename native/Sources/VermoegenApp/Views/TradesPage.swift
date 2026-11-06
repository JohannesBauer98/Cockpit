import PortfolioCore
import SwiftUI

struct TradesPage: View {
  @ObservedObject var model: AppModel
  @Environment(\.assetVisibility) private var visibility
  @Environment(\.hidesFinancialValues) private var hidesFinancialValues
  let onSecurity: (String) -> Void
  @State private var report: TradeCollection?
  @State private var status: TradeStatusFilter = .all
  @State private var outcome: TradeOutcomeFilter = .all
  @State private var search = ""
  @State private var completed: AnalysisKey?
  @State private var error: String?

  private var key: AnalysisKey { AnalysisKey(model) }
  private var pending: Bool { completed != key }

  var body: some View {
    let document = model.document
    let names = Dictionary(
      document.securities.map { ($0.id, $0.name) } + document.portfolios.map { ($0.id, $0.name) },
      uniquingKeysWith: { first, _ in first })
    let securities = visibility.visibleSecurityIDs(in: document)
    let portfolios = visibility.visiblePortfolioIDs(in: document)
    let all = (pending ? [] : report.map(TradeReportRow.rows) ?? []).filter {
      securities.contains($0.securityId) && portfolios.contains($0.portfolioId)
    }
    let visibleOutcome = hidesFinancialValues ? TradeOutcomeFilter.all : outcome
    let rows = all.filter {
      $0.matches(status, visibleOutcome, search: WorkbenchFormat.trimmed(search), names: names)
    }
    PageTitle(
      title: "Trades",
      subtitle: L10n.text("Offene Positionen und realisierte Handelsabschlüsse je Depot.")
    ) {
      ReportScopePicker(model: model)
    }
    HStack {
      Picker(L10n.text("Tradestatus"), selection: $status) {
        ForEach(TradeStatusFilter.allCases) { Text(L10n.text($0.rawValue)).tag($0) }
      }.pickerStyle(.segmented).labelsHidden().frame(maxWidth: 248)
      Spacer()
      PeriodPicker(model: model)
    }
    if !pending {
      if let error {
        DataWarnings(title: L10n.text("Auswertung fehlgeschlagen"), messages: [error])
      }
      DataWarnings(title: L10n.text("Hinweise zu Trades"), messages: report?.warnings ?? [])
    }
    Panel {
      VStack(alignment: .leading, spacing: 8) {
        PanelTitle(
          L10n.text("Handelspositionen"),
          L10n.text(
            "%@ von %@ im gewählten Bericht", String(rows.count),
            String(describing: all.count))
        ).padding([.horizontal, .top], 14)
        HStack {
          SearchField(placeholder: L10n.text("Wertpapier oder Depot suchen"), value: $search)
          Picker(
            L10n.text("Ergebnis"),
            selection: Binding(get: { visibleOutcome }, set: { outcome = $0 })
          ) {
            ForEach(TradeOutcomeFilter.allCases) { Text(L10n.text($0.rawValue)).tag($0) }
          }.frame(maxWidth: 210).disabled(hidesFinancialValues)
          Spacer(minLength: 0)
        }.padding(.horizontal, 14)
        if pending {
          ProgressView().frame(maxWidth: .infinity, minHeight: 135)
        } else if !rows.isEmpty {
          table(rows, names: names)
        } else {
          EmptyPanel(
            L10n.text("Keine passenden Trades"),
            L10n.text("Ändere den Zeitraum, den Berichtsbereich oder die Filter."))
        }
      }
    }.task(id: key) { await load() }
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
    Table(rows) {
      TableColumn(L10n.text("Wertpapier / Depot")) { trade in
        VStack(alignment: .leading, spacing: 2) {
          Button(names[trade.securityId] ?? L10n.text("Wertpapier")) {
            onSecurity(trade.securityId)
          }
          .buttonStyle(.link).lineLimit(1)
          Text(names[trade.portfolioId] ?? L10n.text("Depot"))
            .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
        }
      }.width(min: 111, ideal: 152)
      TableColumn(L10n.text("Richtung")) { Text($0.isLong ? "Long" : "Short") }.width(
        min: 49, ideal: 62)
      TableColumn(L10n.text("Beginn")) { trade in
        Text(WorkbenchFormat.dayLabel(trade.start)).monospacedDigit()
      }.width(min: 70)
      TableColumn(L10n.text("Ende")) { trade in
        if let end = trade.end {
          Text(WorkbenchFormat.dayLabel(end)).monospacedDigit()
        } else {
          Text(L10n.text("Offen", key: "trade.open")).foregroundStyle(WorkbenchStyle.teal)
        }
      }.width(min: 70)
      TableColumn(L10n.text("Stück")) { trade in
        FinancialValue(WorkbenchFormat.number(trade.shares)).monospacedDigit()
      }.width(min: 46)
      TableColumn(L10n.text("Einstieg")) { trade in
        FinancialValue(WorkbenchFormat.money(trade.entry, trade.currency)).monospacedDigit()
      }.width(min: 70, ideal: 90)
      TableColumn(L10n.text("Aktuell / Ausstieg")) { trade in
        FinancialValue(WorkbenchFormat.money(trade.currentOrExit, trade.currency)).monospacedDigit()
      }.width(min: 81, ideal: 106)
      TableColumn(L10n.text("Ergebnis")) { trade in
        FinancialValue(WorkbenchFormat.money(trade.profitLoss, trade.currency)).monospacedDigit()
      }.width(min: 69, ideal: 93)
      TableColumn(L10n.text("Rendite")) { trade in
        VStack(alignment: .leading, spacing: 2) {
          FinancialValue(WorkbenchFormat.percent(trade.returnPercent, signed: true))
            .foregroundStyle(
              hidesFinancialValues
                ? Color.secondary
                : WorkbenchFormat.percentColor(trade.returnPercent))
          if !hidesFinancialValues, let irr = trade.irr {
            Text(
              L10n.text("IZF %@", String(describing: WorkbenchFormat.percent(irr, signed: true)))
            )
            .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
          }
        }.monospacedDigit()
      }.width(min: 71, ideal: 94)
      TableColumn(L10n.text("Dauer")) { trade in
        Text(L10n.text("%@ Tage", String(trade.holdingDays)))
      }.width(min: 53)
    }
    .tableStyle(.inset(alternatesRowBackgrounds: true))
    .frame(height: tableHeight(rows.count, rowHeight: 36))
  }
}
