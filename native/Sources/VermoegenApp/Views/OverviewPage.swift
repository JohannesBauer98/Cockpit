import Foundation
import PortfolioCore
import SwiftUI

struct OverviewPage: View {
  @ObservedObject var model: AppModel
  let onSecurity: (String) -> Void
  let onImport: () -> Void
  let onAllPositions: () -> Void

  var body: some View {
    let overview = model.overview
    let currency = overview?.baseCurrency ?? model.document.baseCurrency
    PageTitle(title: "Übersicht", subtitle: "Vermögen, Bestände und Entwicklung auf einen Blick.") {
      PortfolioPicker(model: model)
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
        detail: "Verrechnungskonten", symbol: "wallet.bifold")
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
        if model.document.transactions.isEmpty {
          EmptyPanel(
            title: "Deine erste Portfolioübersicht",
            message: "Importiere eine Portfolio-Performance-Datei oder erfasse eigene Buchungen.",
            symbol: "chart.line.uptrend.xyaxis"
          ) {
            Button(action: onImport) { Label("Zum Import", systemImage: "arrow.right") }
              .buttonStyle(.borderedProminent)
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

struct PortfolioPicker: View {
  @ObservedObject var model: AppModel
  var body: some View {
    if !model.document.portfolios.isEmpty {
      Picker("Depot für die Bewertung", selection: $model.selectedPortfolioId) {
        Text("Alle Depots").tag(String?.none)
        ForEach(model.document.portfolios) { portfolio in
          Text(portfolio.name).tag(Optional(portfolio.id))
        }
      }.labelsHidden().frame(maxWidth: 220)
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
