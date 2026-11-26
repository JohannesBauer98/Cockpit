import AppCharts
import AppContracts
import AppPresentation
import DesignSystem
import Foundation
import PortfolioCore
import SwiftUI

struct EstateInventory: View {
  let document: PortfolioDocument
  let stamp: DocumentStamp
  let date: Date
  @Binding var search: String
  @Binding var filter: String
  @Binding var category: String?
  @Binding var chartPeriod: ReportPeriod
  @Binding var chartDates: ClosedRange<Date>?
  @ObservedObject var snapshot: EstateReportLoader<EstateReportKey, EstateInventoryReport>
  @ObservedObject var history: EstateReportLoader<EstateReportKey, RealEstateHoldingsHistory>
  let open: (UUID) -> Void
  let actions: (RealEstateProperty) -> AnyView
  @Environment(\.previewsReportLoading) private var previewsLoading

  private var day: String { WorkbenchFormat.iso(date) }
  private var properties: [RealEstateProperty] { document.realEstate ?? [] }
  private var historyKey: EstateReportKey {
    let through = chartPeriod == .custom ? chartDates.map { WorkbenchFormat.iso($0.upperBound) } ?? day : day
    let start = chartPeriod == .custom ? chartDates?.lowerBound : chartPeriod.startDate(ending: date)
    return EstateReportKey(document: stamp, day: through, from: start.map { WorkbenchFormat.iso($0) })
  }

  var body: some View {
    let key = EstateReportKey(document: stamp, day: day)
    let report = previewsLoading ? .loading : snapshot.phase(for: key)
    let query = WorkbenchFormat.trimmed(search)
    let visible = properties.filter { matches($0, values: report.value?.holdings[$0.id], query: query) }
    let indexed = Dictionary(visible.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    VStack(alignment: .leading, spacing: WorkbenchStyle.pageSpacing) {
      EstateHoldingMetrics(totals: report.value?.totals, currency: document.baseCurrency,
        day: key.day, loading: report.isLoading)
      inventoryFilters
      if let error = report.error { EstateReportError(message: error) }
      if properties.isEmpty {
        Panel { ContentUnavailableView(L10n.text("Add your first property"), systemImage: "house") }
      } else {
        let headers = ["Property", "Status", "Property value", "Outstanding debt", "Equity", "Cash flow"].map { L10n.text($0) }
        if report.isLoading && (filter == "free" || filter == "financed") {
          reportPanel(L10n.text("My properties")) {
            ReportTableLoading(titles: headers, rowCount: min(4, properties.count), rowHeight: 36)
          }
        } else {
          EstateTable(title: L10n.text("My properties"), headers: headers,
            rows: visible.map { row($0, values: report.value?.holdings[$0.id], loading: report.isLoading) },
            financialColumns: [2, 3, 4, 5], open: open, actions: { id in
              indexed[id].map(actions) ?? AnyView(EmptyView())
            })
        }
        charts(report)
      }
    }
    .task(id: key) { [document] in
      await snapshot.load(key, document: key.document, interval: "Inventory snapshot") {
        try EstateInventoryReport(document: document, at: key.day)
      }
    }
  }

  private var inventoryFilters: some View {
    let hasFilters = !search.isEmpty || category != nil || filter != "all"
    let onReset: (() -> Void)? = hasFilters ? { resetInventory() } : nil
    return EstateFilterPanel(searchLabel: L10n.text("Search properties"), search: $search, reset: onReset) {
      inventoryStatusFilter
      inventoryCategoryFilter
    }
  }

  private var inventoryStatusFilter: some View {
    let statuses = [RealEstateStatus.planning, .archived, .sold]
    return EstateChoice<String>(title: L10n.text("Status"), symbol: "line.3.horizontal.decrease",
      selection: $filter, values: ["all", "financed", "free"] + statuses.map(\.rawValue)) { value in
        switch value {
        case "financed": L10n.text("Financed")
        case "free": L10n.text("Debt-free")
        default: RealEstateStatus(rawValue: value)?.title ?? L10n.text("Active properties")
        }
      }
  }

  private var inventoryCategoryFilter: some View {
    let categories = Set(properties.map(\.category).filter { !$0.isEmpty }).sorted()
    let values: [String?] = [nil] + categories.map { Optional($0) }
    return EstateChoice<String?>(title: L10n.text("Type"), symbol: "building.2", selection: $category,
      values: values) { $0 ?? L10n.text("All property types") }
  }

  private func resetInventory() {
    search = ""
    category = nil
    filter = "all"
  }

  private func charts(_ report: EstateReportPhase<EstateInventoryReport>) -> some View {
    let key = historyKey
    let trend = previewsLoading ? .loading : history.phase(for: key)
    return VStack(alignment: .leading, spacing: 10) {
      HStack {
        Spacer()
        ChartPeriodControl(period: $chartPeriod, dates: chartDates ?? (date...date), applyDates: { chartDates = $0 }) {
          SelectionFieldLabel(title: $0.title, symbol: "calendar")
        }
      }
      WorkbenchColumns(minimumPrimaryWidth: 442, secondaryWidth: 325, equalHeights: true) {
        EstateTimeChart(title: L10n.text("Property holdings over time"),
          subtitle: L10n.text("Confirmed valuations and outstanding debt"), currency: document.baseCurrency,
          points: trend.value.map { estateHistoryPoints($0) } ?? [], style: .step,
          loading: trend.isLoading, failure: trend.error, loadingLegendItems: 3)
        EstateBreakdownChart(title: L10n.text("Financing by property"),
          subtitle: L10n.text("Properties with known values and nonnegative equity"),
          firstLabel: L10n.text("Equity"), secondLabel: L10n.text("Outstanding debt"), unit: document.baseCurrency,
          rows: (report.value?.financing ?? []).map {
            .init(id: $0.id.uuidString, name: $0.name, first: $0.equity, second: $0.debt)
          }, loading: report.isLoading, failure: report.error)
      }
    }
    .task(id: key) { [document] in
      await history.load(key, document: key.document, interval: "Inventory history") {
        try RealEstateHoldingsHistory(document: document, through: key.day, from: key.from)
      }
    }
  }

  private func row(_ property: RealEstateProperty, values: EstateHoldingValues?, loading: Bool) -> EstateTableRow {
    let pending = loading && property.status != .planning
    return EstateTableRow(id: property.id, cells: [
      .init(text: property.name, label: property.category),
      .init(text: estateHoldingStatus(property, values: values, loading: loading),
        pill: property.status == .owned && values?.debt != nil),
      .money(values?.value, currency: property.currency, loading: pending),
      .money(values?.debt, currency: property.currency, loading: pending),
      .money(values?.equity, currency: property.currency, loading: pending),
      .money(values?.cash, currency: property.currency, loading: pending)
    ], icon: "house")
  }

  private func matches(_ property: RealEstateProperty, values: EstateHoldingValues?, query: String) -> Bool {
    guard (category == nil || category == property.category),
      query.isEmpty || property.name.localizedCaseInsensitiveContains(query)
        || property.address.localizedCaseInsensitiveContains(query) || property.category.localizedCaseInsensitiveContains(query)
    else { return false }
    switch filter {
    case "all": return [.owned, .planning].contains(property.status)
    case "free": return property.status == .owned && values?.debt == 0
    case "financed": return property.status == .owned && values?.hasConfirmedLoan == true && values?.debt != 0
    default: return property.status.rawValue == filter
    }
  }
}

struct EstatePropertyDetail: View {
  let property: RealEstateProperty
  let document: PortfolioDocument
  let key: EstateReportKey
  @ObservedObject var snapshot: EstateReportLoader<EstateReportKey, EstatePropertyReport>
  @ObservedObject var history: EstateReportLoader<EstateReportKey, RealEstateHoldingsHistory>
  let back: () -> Void
  let editRecord: (RealEstateEntry) -> Void
  let selectSection: (RealEstateSection) -> Void
  let openWorkbookActual: () -> Void
  @Environment(\.hidesFinancialValues) private var hidden

  var body: some View {
    let report = snapshot.phase(for: key)
    VStack(alignment: .leading, spacing: WorkbenchStyle.pageSpacing) {
      Button(L10n.text("Back to holdings"), systemImage: "chevron.left", action: back)
        .buttonStyle(.plain).foregroundStyle(WorkbenchStyle.teal)
      metrics(report)
      if let error = report.error { EstateReportError(message: error) }
      WorkbenchColumns(minimumPrimaryWidth: 445, secondaryWidth: 310, equalHeights: true) {
        chart(report)
        reportPanel(L10n.text("Property details"), subtitle: property.address) {
          LabeledContent(L10n.text("Status"), value: estateHoldingStatus(property, values: report.value?.values, loading: report.isLoading))
          if let day = property.handoverDay {
            LabeledContent(L10n.text("Handover date"), value: WorkbenchFormat.dayLabel(day))
          }
          LabeledContent(L10n.text("Ownership (%)")) {
            FinancialValue(WorkbenchFormat.number(property.sharePercent) + " %")
          }
          if let yield = report.value?.grossYield {
            LabeledContent(L10n.text("Gross rental yield")) {
              FinancialValue(WorkbenchFormat.percent(NSDecimalNumber(decimal: yield).doubleValue))
            }
          }
          if let acquisition = property.entries.first(where: { $0.kind == .acquisition }) {
            Button(L10n.text("Acquisition")) { editRecord(acquisition) }.disabled(hidden)
          }
          if let sale = property.entries.first(where: { $0.kind == .sale }) {
            Button(L10n.text("Sale")) { editRecord(sale) }.disabled(hidden)
          }
        }
      }
      reportPanel(L10n.text("Management")) {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), alignment: .leading)], alignment: .leading) {
          ForEach(RealEstateSection.allCases.filter { $0 != .inventory }) { item in
            Button(item.title, systemImage: item.icon) { selectSection(item) }.help(item.title)
          }
        }
      }
      let next = nextSteps(report.value)
      if !next.isEmpty {
        reportPanel(L10n.text("Next steps")) {
          ForEach(next, id: \.0) { title, section in
            Button(L10n.text(title), systemImage: section.icon) { selectSection(section) }.estateActionStyle()
          }
        }
      }
      if property.sourceSheets?.contains(where: { $0.id.hasSuffix("-Ist") }) == true {
        Menu(L10n.text("Excel migration")) {
          Button(L10n.text("Record a payment from Excel"), systemImage: "tablecells") {
            openWorkbookActual()
          }.disabled(hidden)
        }
      }
    }
    .task(id: key) { [property, document] in
      await snapshot.load(key, document: key.document, interval: "Property snapshot") {
        EstatePropertyReport(property: property, document: document, at: key.day)
      }
    }
  }

  private func nextSteps(_ report: EstatePropertyReport?) -> [(String, RealEstateSection)] {
    guard let report, property.status == .owned || property.status == .planning else { return [] }
    var items: [(String, RealEstateSection)] = []
    if property.status == .planning {
      if !property.entries.contains(where: { $0.kind == .acquisition }) { items.append(("Enter acquisition and price", .planning)) }
      if property.entries.contains(where: { $0.kind == .milestone && $0.planned }) {
        items.append(("Review upcoming installments", .construction))
      }
    } else {
      if report.values.value == nil { items.append(("Record the first valuation", .values)) }
      if report.values.debt == nil { items.append(("Review confirmed loan balances", .financing)) }
    }
    if !property.entries.contains(where: { $0.kind == .unit }) { items.append(("Add the first unit", .units)) }
    if !property.entries.contains(where: { $0.kind == .lease || $0.kind == .rentPlan }) {
      items.append(("Set up rent and operating costs", .planning))
    }
    return items
  }

  private func metrics(_ report: EstateReportPhase<EstatePropertyReport>) -> some View {
    let plan = report.value?.forecast
    let values = report.value?.values
    return HStack {
      if property.status == .planning {
        let loans = property.entries.filter { $0.kind == .loan && $0.planned }.compactMap { $0.number("amount") }
        let forecast = property.entries.first { $0.kind == .rentPlan }
        metric("Total investment", plan?.investment, "Purchase price and closing costs", "house", loading: report.isLoading)
        metric("Loan commitments", loans.isEmpty ? nil : loans.reduce(0, +), "Planned", "building.columns")
        metric("Monthly base and parking rent", forecast?.number("amount").map { $0 + (forecast?.number("parking") ?? 0) },
          "Planned", "key")
        metric("Funding buffer", plan?.purchaseFundingBuffer, "Before construction and operating costs", "wallet.bifold",
          loading: report.isLoading)
      } else {
        metric("Property value", values?.value, WorkbenchFormat.dayLabel(values?.valuationDay), "house", loading: report.isLoading)
        metric("Outstanding debt", values?.debt, "Confirmed balances", "building.columns", loading: report.isLoading)
        metric("Equity", values?.equity, estateHoldingStatus(property, values: values, loading: report.isLoading),
          "chart.line.uptrend.xyaxis", loading: report.isLoading)
        metric("Cash flow", values?.cash, String(key.day.prefix(7)), "wallet.bifold", loading: report.isLoading)
      }
    }
  }

  private func metric(_ title: String, _ value: Decimal?, _ detail: String, _ symbol: String, loading: Bool = false) -> some View {
    MetricCard(title: L10n.text(title), value: estateMoney(value, property.currency),
      detail: L10n.text(detail), symbol: symbol, isLoading: loading)
  }

  @ViewBuilder private func chart(_ report: EstateReportPhase<EstatePropertyReport>) -> some View {
    if property.status == .planning {
      let years = report.value?.forecast?.years ?? []
      EstateTimeChart(title: L10n.text("Forecast value and debt"), subtitle: L10n.text("Calculated year-end values"),
        currency: property.currency, points: estateNativeForecast(years), yearDates: true,
        incomplete: years.contains { $0.debt == nil || $0.value == nil }, loading: report.isLoading, failure: report.error,
        loadingLegendItems: 3)
    } else {
      let phase = history.phase(for: key)
      EstateTimeChart(title: L10n.text("Value history"), subtitle: WorkbenchFormat.dayLabel(key.day),
        currency: property.currency, points: phase.value.map { estateHistoryPoints($0) } ?? [], style: .step,
        loading: phase.isLoading, failure: phase.error)
        .task(id: key) { [document, property] in
          await history.load(key, document: key.document, interval: "Property history") {
            var input = document
            input.realEstate = [property]
            input.baseCurrency = property.currency
            return try RealEstateHoldingsHistory(document: input, through: key.day, from: nil)
          }
        }
    }
  }
}

func estateHoldingStatus(_ property: RealEstateProperty, values: EstateHoldingValues?, loading: Bool) -> String {
  guard property.status == .owned, !loading else { return property.status.title }
  if let debt = values?.debt { return L10n.text(debt == 0 ? "Debt-free" : "Financed") }
  return L10n.text("Balance unconfirmed")
}
