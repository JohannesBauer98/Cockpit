import Foundation
import PortfolioCore
import SwiftUI

struct OverviewPage: View {
  @ObservedObject var model: AppModel
  @Environment(\.assetVisibility) private var visibility
  let onSecurity: (String) -> Void
  let onImport: () -> Void
  let onFirstBooking: () -> Void
  let onAddPortfolio: () -> Void
  let onAllPositions: () -> Void
  let onAllocation: () -> Void

  var body: some View {
    let overview = model.overview
    let currency = overview?.baseCurrency ?? model.document.baseCurrency
    let firstAction = FirstBookingAction(model.document)
    PageTitle(title: "Übersicht", subtitle: "Vermögen, Bestände und Entwicklung im gewählten Bereich.") {
      ReportScopePicker(model: model)
    }
    if let firstAction {
      Panel {
        VStack(alignment: .leading, spacing: 8) {
          PanelTitle(title: "Vermögensentwicklung", subtitle: nil) {
            PeriodPicker(model: model)
          }
          EmptyPanel(
            title: "Deine erste Portfolioübersicht",
            message: firstAction == .addAccount
              ? "Importiere vorhandene Daten oder lege ein Konto für deine Buchungen an."
              : "Importiere vorhandene Daten oder erfasse deine erste Einzahlung.",
            symbol: "chart.line.uptrend.xyaxis"
          ) {
            HStack(spacing: 8) {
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
          .padding(.vertical, 18)
        }
        .padding(WorkbenchStyle.panelInset)
      }
      positions(overview?.holdings ?? [])
    } else {
      OverviewHistoryPanel(model: model, overview: overview, currency: currency)
      DataWarnings(title: "Bewertungshinweise", messages: valuationWarnings(overview))
      LazyVGrid(
        columns: Array(repeating: GridItem(.flexible(minimum: 132), spacing: 12), count: 3),
        spacing: 12
      ) {
        MetricCard(
          title: "Wertpapiere", value: WorkbenchFormat.money(overview?.securitiesValue, currency),
          detail: "Marktwert der Positionen", symbol: "chart.xyaxis.line")
        MetricCard(
          title: "Konten", value: WorkbenchFormat.money(overview?.cashValue, currency),
          detail: "Saldo im Berichtsbereich", symbol: "wallet.bifold")
        MetricCard(
          title: "Kursgewinn", value: WorkbenchFormat.money(overview?.gain, currency),
          detail: overview?.gainPercent == nil
            ? "Marktwert abzüglich Einstandswert"
            : "\(WorkbenchFormat.percent(overview?.gainPercent, signed: true)) zum Einstand",
          symbol: "chart.line.uptrend.xyaxis",
          detailColor: WorkbenchFormat.percentColor(overview?.gainPercent))
      }
      if let overview {
        ViewThatFits(in: .horizontal) {
          HStack(alignment: .top, spacing: WorkbenchStyle.pageSpacing) {
            positions(overview.holdings).frame(minWidth: 525)
            OverviewAssetMix(overview: overview, onAllocation: onAllocation)
              .frame(minWidth: 240, idealWidth: 270, maxWidth: 320)
          }
          VStack(spacing: WorkbenchStyle.pageSpacing) {
            positions(overview.holdings)
            OverviewAssetMix(overview: overview, onAllocation: onAllocation)
          }
        }
      } else {
        positions([])
      }
    }
    DataWarnings(title: "Importhinweise", messages: model.document.warnings)
  }

  private func positions(_ holdings: [Holding]) -> some View {
    let visible = visibility.visibleHoldings(holdings, in: model.document)
    return Panel {
      VStack(alignment: .leading, spacing: 10) {
        PanelTitle(title: "Positionen", subtitle: "\(visible.count) offene Bestände zum Stichtag") {
          Button("Alle Wertpapiere", action: onAllPositions)
        }.padding([.horizontal, .top], WorkbenchStyle.panelInset)
        HoldingsTable(
          holdings: holdings, document: model.document, onSecurity: onSecurity)
      }
    }
  }
}

private struct OverviewHistoryPanel: View {
  @ObservedObject var model: AppModel
  let overview: Overview?
  let currency: String
  @State private var showsReturn = false

  var body: some View {
    Panel {
      VStack(alignment: .leading, spacing: 13) {
        ViewThatFits(in: .horizontal) {
          HStack(alignment: .top, spacing: 20) {
            headline
            Spacer(minLength: 8)
            chartControls
          }
          VStack(alignment: .leading, spacing: 12) {
            headline
            chartControls
          }
        }
        Divider()
        if model.busy && overview == nil {
          ProgressView("Vermögensentwicklung wird berechnet")
            .frame(maxWidth: .infinity, minHeight: 260)
        } else {
          WealthChart(
            points: overview?.timeline ?? [], currency: currency, returnSeries: showsReturn,
            valueLabel: "Gesamtvermögen", chartLabel: "Vermögensentwicklung", chartHeight: 260)
        }
      }
      .padding(WorkbenchStyle.panelInset)
    }
  }

  private var headline: some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(showsReturn ? "Zeitgewichtete Rendite" : "Gesamtvermögen")
        .font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
        .accessibilityAddTraits(.isHeader)
      FinancialValue(
        showsReturn
          ? WorkbenchFormat.percent(overview?.twr, signed: true)
          : WorkbenchFormat.money(overview?.totalValue, currency)
      )
      .font(.system(size: 43, weight: .semibold))
      .monospacedDigit().tracking(-1.15).lineLimit(1).minimumScaleFactor(0.65)
      Text(
        showsReturn
          ? "\(model.period.title) · zeitgewichtet (TTWROR)"
          : "Stand \(WorkbenchFormat.dayLabel(overview?.date ?? WorkbenchFormat.iso(model.valuationDate))) · \(currency)"
      )
      .font(.caption).foregroundStyle(.secondary)
    }
    .accessibilityElement(children: .combine)
  }

  private var chartControls: some View {
    VStack(alignment: .trailing, spacing: 7) {
      Picker("Diagrammkennzahl", selection: $showsReturn) {
        Text("Vermögen").tag(false)
        Text("Rendite").tag(true)
      }
      .pickerStyle(.segmented)
      .labelsHidden()
      .frame(width: 166)
      PeriodPicker(model: model)
    }
  }
}

private struct OverviewAssetMix: View {
  @Environment(\.hidesFinancialValues) private var hidesFinancialValues
  let overview: Overview
  let onAllocation: () -> Void

  private struct Slice: Identifiable {
    let label: String
    let value: String?
    let color: Color
    var id: String { label }
    var amount: Decimal? { WorkbenchFormat.decimal(value) }
  }

  var body: some View {
    let slices = [
      Slice(label: "Wertpapiere", value: overview.securitiesValue, color: WorkbenchChartStyle.primary),
      Slice(label: "Konten", value: overview.cashValue, color: WorkbenchChartStyle.muted),
    ]
    let total = WorkbenchFormat.decimal(overview.totalValue)
    let amounts = slices.compactMap(\.amount)
    let showChart = amounts.count == slices.count && amounts.allSatisfy { $0 >= 0 }
      && total.map { $0 > 0 } == true
    Panel {
      VStack(alignment: .leading, spacing: 12) {
        PanelTitle("Vermögensmix", "Wertpapiere und Kontensalden")
        if showChart || hidesFinancialValues {
          AllocationRingChart(
            slices: slices.compactMap { slice in
              guard let amount = slice.amount, amount > 0 else { return nil }
              return AllocationRingChart.Slice(
                id: slice.id, title: slice.label, amount: amount, color: slice.color)
            },
            currency: overview.baseCurrency, title: "Vermögensmix", height: 114)
        }
        VStack(spacing: 8) {
          ForEach(slices) { slice in
            HStack {
              Circle().fill(slice.color).frame(width: 8, height: 8).accessibilityHidden(true)
              Text(slice.label)
              Spacer(minLength: 4)
              FinancialValue(WorkbenchFormat.money(slice.value, overview.baseCurrency))
                .monospacedDigit().fontWeight(.medium)
            }
            .font(.subheadline)
            .accessibilityElement(children: .combine)
          }
        }
        Divider()
        Button(action: onAllocation) {
          Label("Allokation öffnen", systemImage: "arrow.right")
        }.buttonStyle(.link)
      }
      .padding(WorkbenchStyle.panelInset)
    }
  }
}

struct ReportScopePicker: View {
  @ObservedObject var model: AppModel
  @Environment(\.assetVisibility) private var visibility

  var body: some View {
    let document = model.document
    let labels = BookingImportLabels(document)
    let portfolios = visibility.portfolios(in: document)
    let hiddenSelection: Bool = {
      if case .portfolio(let id) = model.reportScopeSelection {
        return !portfolios.contains { $0.id == id }
      }
      return false
    }()
    if !document.accounts.isEmpty || !document.portfolios.isEmpty {
      Picker(
        "Berichtsbereich",
        selection: Binding(
          get: { hiddenSelection ? .client : model.reportScopeSelection },
          set: { model.reportScopeSelection = $0 })
      ) {
        Text("Gesamtes Portfolio").tag(ReportScopeSelection.client)
        if let groups = document.portfolioGroups, !groups.isEmpty {
          Section("Kontengruppen") {
            ForEach(groups) { Text($0.name).tag(ReportScopeSelection.group($0.id)) }
          }
        }
        if !portfolios.isEmpty {
          Section("Depots mit Verrechnungskonto") {
            ForEach(portfolios) {
              Text("Depot · \(assetStatusLabel(labels.portfolio($0.id), retired: $0.retired))")
                .tag(ReportScopeSelection.portfolio($0.id))
            }
          }
        }
        if !document.accounts.isEmpty {
          Section("Konten") {
            ForEach(document.accounts) {
              Text("Konto · \(labels.account($0.id))").tag(ReportScopeSelection.account($0.id))
            }
          }
        }
      }
      .frame(maxWidth: 280)
      .help("Gemeinsamer Filter für Übersicht und Berichte")
      .onChange(of: hiddenSelection, initial: true) { _, hidden in
        if hidden { model.reportScopeSelection = .client }
      }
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
  @Environment(\.assetVisibility) private var visibility
  @Environment(\.hidesFinancialValues) private var hidesFinancialValues
  @State private var sortOrder: [KeyPathComparator<Item>]?
  @State private var privateNameOrder: SortOrder = .forward
  let holdings: [Holding]
  let document: PortfolioDocument
  let onSecurity: (String) -> Void

  private struct Item: Identifiable {
    let id: String
    let holding: Holding
    let ticker: String?
    let shares: Decimal?
    let price: Decimal?
    let value: Decimal?
  }

  private func rows(_ holdings: [Holding]) -> [Item] {
    let securities = Dictionary(
      document.securities.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    return holdings.map { holding in
      Item(
        id: "\(holding.securityId)/\(holding.portfolioId ?? "")", holding: holding,
        ticker: securities[holding.securityId]?.ticker,
        shares: WorkbenchFormat.decimal(holding.shares), price: WorkbenchFormat.decimal(holding.price),
        value: WorkbenchFormat.decimal(holding.value))
    }
  }

  var body: some View {
    let visible = visibility.visibleHoldings(holdings, in: document)
    if visible.isEmpty {
      if holdings.isEmpty {
        EmptyPanel(
          "Keine offenen Positionen",
          "Bestände erscheinen nach einem Import oder einer Wertpapierbuchung.")
      } else {
        EmptyPanel(
          "Keine sichtbaren Positionen",
          "Mit „Inaktive anzeigen“ kannst du die ausgeblendeten Bestände einblenden.")
      }
    } else {
      let nameSort = KeyPathComparator(\Item.holding.name, comparator: .localizedStandard)
      let defaultSort = Set(visible.map(\.currency)).count == 1
        ? KeyPathComparator(\Item.value, order: .reverse)
        : nameSort
      let sorting = Binding(
        get: {
          guard hidesFinancialValues else { return sortOrder ?? [defaultSort] }
          return [KeyPathComparator(
            \Item.holding.name, comparator: .localizedStandard, order: privateNameOrder)]
        },
        set: { comparators in
          if hidesFinancialValues {
            if let name = comparators.first(where: { $0.keyPath == \Item.holding.name }) {
              privateNameOrder = name.order
            }
          } else {
            sortOrder = comparators
          }
        })
      let sortedRows = rows(visible).sorted(using: sorting.wrappedValue + [nameSort])
      Table(sortedRows, sortOrder: sorting) {
        TableColumn("Wertpapier", sortUsing: nameSort) { row in
          Button {
            onSecurity(row.holding.securityId)
          } label: {
            HStack {
              SymbolTile(name: row.holding.name, code: row.ticker)
              Text(row.holding.name).fontWeight(.medium).lineLimit(1)
            }
          }.buttonStyle(.plain)
        }.width(min: 170)
        TableColumn("Stück", sortUsing: KeyPathComparator(\Item.shares)) { row in
          FinancialValue(WorkbenchFormat.number(row.holding.shares)).monospacedDigit()
            .frame(maxWidth: .infinity, alignment: .trailing)
        }.width(min: 61, ideal: 80)
        TableColumn("Kurs", sortUsing: KeyPathComparator(\Item.price)) { row in
          FinancialValue(
            WorkbenchFormat.money(row.holding.price, row.holding.currency)
          ).monospacedDigit()
            .frame(maxWidth: .infinity, alignment: .trailing)
        }.width(min: 75, ideal: 95)
        TableColumn("Marktwert", sortUsing: KeyPathComparator(\Item.value)) { row in
          FinancialValue(
            WorkbenchFormat.money(row.holding.value, row.holding.currency)
          ).monospacedDigit()
            .fontWeight(.medium)
            .frame(maxWidth: .infinity, alignment: .trailing)
        }.width(min: 90, ideal: 115)
        TableColumn("Kursgewinn", sortUsing: KeyPathComparator(\Item.holding.gainPercent)) { row in
          FinancialValue(WorkbenchFormat.percent(row.holding.gainPercent, signed: true))
            .foregroundStyle(
              hidesFinancialValues ? Color.secondary
                : WorkbenchFormat.percentColor(row.holding.gainPercent))
            .monospacedDigit()
            .frame(maxWidth: .infinity, alignment: .trailing)
        }.width(min: 80, ideal: 92)
      }
      .tableStyle(.inset(alternatesRowBackgrounds: true))
      .frame(height: tableHeight(visible.count, rowHeight: 37, maxHeight: 310))
    }
  }
}
