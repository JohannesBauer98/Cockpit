import Foundation
import PortfolioCore
import SwiftUI

struct OverviewPage: View {
  @ObservedObject var model: AppModel
  let onSecurity: (String) -> Void
  let onImport: () -> Void
  let onFirstBooking: () -> Void
  let onAddPortfolio: () -> Void
  let onAllPositions: () -> Void

  var body: some View {
    let overview = model.overview
    let currency = overview?.baseCurrency ?? model.document.baseCurrency
    PageTitle(title: "Übersicht", subtitle: "Vermögen, Bestände und Entwicklung auf einen Blick.") {
      ReportScopePicker(model: model)
    }
    LazyVGrid(columns: [GridItem(.adaptive(minimum: 152), spacing: 10)], spacing: 10) {
      MetricCard(
        title: "Gesamtvermögen", value: WorkbenchFormat.money(overview?.totalValue, currency),
        detail: "Stand \(WorkbenchFormat.dayLabel(overview?.date))", symbol: "square.3.layers.3d",
        featured: true)
      MetricCard(
        title: "Wertpapiere", value: WorkbenchFormat.money(overview?.securitiesValue, currency),
        detail: "Marktwert aller Positionen", symbol: "chart.xyaxis.line")
      MetricCard(
        title: "Konten", value: WorkbenchFormat.money(overview?.cashValue, currency),
        detail: "Konten im Berichtsbereich", symbol: "wallet.bifold")
      MetricCard(
        title: "Kursgewinn", value: WorkbenchFormat.money(overview?.gain, currency),
        detail: overview?.gainPercent == nil
          ? "Marktwert abzüglich Einstandswert"
          : WorkbenchFormat.percent(overview?.gainPercent, signed: true), symbol: "arrow.up.right",
        detailColor: WorkbenchFormat.percentColor(overview?.gainPercent))
    }
    DataWarnings(title: "Bewertungshinweise", messages: valuationWarnings(overview))
    Panel {
      VStack(alignment: .leading, spacing: 12) {
        PanelTitle(
          title: "Vermögensentwicklung", subtitle: "Marktwert und Kapitalflüsse im Zeitverlauf"
        ) {
          PeriodPicker(model: model)
        }
        if let firstAction = FirstBookingAction(model.document) {
          EmptyPanel(
            title: "Deine erste Portfolioübersicht",
            message: firstAction == .addAccount
              ? "Importiere vorhandene Daten oder lege ein Konto für deine Buchungen an."
              : "Importiere vorhandene Daten oder erfasse deine erste Einzahlung.",
            symbol: "chart.line.uptrend.xyaxis"
          ) {
            HStack {
              Button(action: onImport) {
                Label("Daten importieren", systemImage: "square.and.arrow.down")
              }
              .buttonStyle(.borderedProminent)
              Button(action: onFirstBooking) {
                Label(
                  firstAction == .addAccount ? "Konto anlegen" : "Einzahlung erfassen",
                  systemImage: firstAction == .addAccount ? "building.columns" : "plus")
              }
              if model.document.portfolios.isEmpty {
                Button("Depot anlegen", action: onAddPortfolio)
              }
            }
          }
        } else {
          WealthChart(points: overview?.timeline ?? [], currency: currency)
        }
      }.padding(15)
    }
    Panel {
      VStack(alignment: .leading, spacing: 8) {
        PanelTitle(title: "Positionen", subtitle: "Offene Wertpapierbestände zum Stichtag") {
          Button("Alle Wertpapiere", action: onAllPositions)
        }.padding([.horizontal, .top], 14)
        HoldingsTable(
          holdings: overview?.holdings ?? [], document: model.document, onSecurity: onSecurity,
          limit: 7)
      }
    }
    DataWarnings(title: "Importhinweise", messages: model.document.warnings)
  }
}

struct ReportScopePicker: View {
  @ObservedObject var model: AppModel
  var body: some View {
    let document = model.document
    if !document.accounts.isEmpty || !document.portfolios.isEmpty {
      Picker("Berichtsbereich", selection: $model.reportScopeSelection) {
        Text("Gesamtes Portfolio").tag(ReportScopeSelection.client)
        if let groups = document.portfolioGroups, !groups.isEmpty {
          Section("Kontengruppen") {
            ForEach(groups) { Text($0.name).tag(ReportScopeSelection.group($0.id)) }
          }
        }
        if !document.portfolios.isEmpty {
          Section("Depots mit Verrechnungskonto") {
            ForEach(document.portfolios) {
              Text($0.name).tag(ReportScopeSelection.portfolio($0.id))
            }
          }
        }
        if !document.accounts.isEmpty {
          Section("Konten") {
            ForEach(document.accounts) { Text($0.name).tag(ReportScopeSelection.account($0.id)) }
          }
        }
      }
      .frame(maxWidth: 280)
      .help("Gemeinsamer Filter für Übersicht und Berichte")
    }
  }
}

struct PeriodPicker: View {
  @ObservedObject var model: AppModel

  var body: some View {
    VStack(alignment: .trailing, spacing: 5) {
      Picker("Zeitraum", selection: $model.period) {
        Text("1 M").tag(ReportPeriod.month)
        Text("3 M").tag(ReportPeriod.quarter)
        Text("Lfd. Jahr").tag(ReportPeriod.yearToDate)
        Text("1 J").tag(ReportPeriod.year)
        Text("Gesamt").tag(ReportPeriod.all)
        Text("Eigener").tag(ReportPeriod.custom)
      }.pickerStyle(.segmented).labelsHidden().frame(maxWidth: 333)
      if model.period == .custom {
        DatePicker(
          "Von", selection: $model.customStartDate, in: ...model.valuationDate,
          displayedComponents: .date
        )
        .help("Der erste Tag des eigenen Berichtszeitraums")
      }
    }
  }
}

func valuationWarnings(_ overview: Overview?) -> [String] {
  (overview?.warnings ?? [])
    + (overview?.holdings.flatMap { holding in holding.warnings.map { "\(holding.name): \($0)" } }
      ?? [])
}

struct HoldingsTable: View {
  let holdings: [Holding]
  let document: PortfolioDocument
  let onSecurity: (String) -> Void
  var limit: Int = 100_000

  private struct Item: Identifiable {
    let id: String
    let holding: Holding
    let ticker: String?
  }

  private var rows: [Item] {
    let securities = Dictionary(
      document.securities.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    let commonCurrency = Set(holdings.map(\.currency)).count == 1
    let sorted = holdings.sorted { lhs, rhs in
      if commonCurrency, let left = WorkbenchFormat.decimal(lhs.value),
        let right = WorkbenchFormat.decimal(rhs.value), left != right
      {
        return left > right
      }
      return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
    }
    return sorted.prefix(limit).map { holding in
      Item(
        id: "\(holding.securityId)/\(holding.portfolioId ?? "")", holding: holding,
        ticker: securities[holding.securityId]?.ticker)
    }
  }

  var body: some View {
    if holdings.isEmpty {
      EmptyPanel(
        "Keine offenen Positionen",
        "Bestände erscheinen nach einem Import oder einer Wertpapierbuchung.")
    } else {
      Table(rows) {
        TableColumn("Wertpapier") { row in
          Button {
            onSecurity(row.holding.securityId)
          } label: {
            HStack {
              SymbolTile(name: row.holding.name, code: row.ticker)
              Text(row.holding.name).fontWeight(.medium).lineLimit(1)
            }
          }.buttonStyle(.plain)
        }.width(min: 170)
        TableColumn("Stück") { row in
          Text(WorkbenchFormat.number(row.holding.shares)).monospacedDigit()
        }.width(min: 61, ideal: 80)
        TableColumn("Kurs") { row in
          Text(WorkbenchFormat.money(row.holding.price, row.holding.currency)).monospacedDigit()
        }.width(min: 75, ideal: 95)
        TableColumn("Marktwert") { row in
          Text(WorkbenchFormat.money(row.holding.value, row.holding.currency)).monospacedDigit()
        }.width(min: 90, ideal: 115)
        TableColumn("Kursgewinn") { row in
          Text(WorkbenchFormat.percent(row.holding.gainPercent, signed: true))
            .foregroundStyle(WorkbenchFormat.percentColor(row.holding.gainPercent))
            .monospacedDigit()
        }.width(min: 80, ideal: 92)
      }
      .tableStyle(.inset(alternatesRowBackgrounds: true))
      .frame(height: min(310, CGFloat(min(limit, holdings.count) * 37 + 30)))
    }
  }
}
