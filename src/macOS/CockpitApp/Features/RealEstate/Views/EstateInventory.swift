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
  @ObservedObject var snapshot: EstateReportLoader<EstateReportKey, EstateInventoryReport>
  let open: (UUID) -> Void
  let navigate: (RealEstateSection, UUID) -> Void
  let actions: (RealEstateProperty) -> AnyView
  @Environment(\.previewsReportLoading) private var previewsLoading
  @Environment(\.hidesFinancialValues) private var hidden

  private var day: String { WorkbenchFormat.iso(date) }
  private var properties: [RealEstateProperty] { document.realEstate ?? [] }
  var body: some View {
    let key = EstateReportKey(document: stamp, day: day)
    let report = previewsLoading ? .loading : snapshot.phase(for: key)
    let query = WorkbenchFormat.trimmed(search)
    let visible = properties.filter { matches($0, values: report.value?.holdings[$0.id], query: query) }
    let indexed = Dictionary(visible.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    VStack(alignment: .leading, spacing: WorkbenchStyle.pageSpacing) {
      inventoryFilters
      EstateHoldingMetrics(totals: report.value?.totals, currency: document.baseCurrency,
        day: key.day, loading: report.isLoading, showsConstructionDebt: properties.contains { $0.isBeforeHandover(at: day) })
      if let value = report.value, !hidden { attention(value, visible: Set(indexed.keys)) }
      if let error = report.error { EstateReportError(message: error) }
      if properties.isEmpty {
        Panel { ContentUnavailableView(L10n.text("Add your first property"), systemImage: "house") }
      } else {
        portfolioTables(visible, indexed: indexed, report: report)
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

  @ViewBuilder private func portfolioTables(_ visible: [RealEstateProperty], indexed: [UUID: RealEstateProperty],
    report: EstateReportPhase<EstateInventoryReport>
  ) -> some View {
    let held = visible.filter { $0.belongsToHoldings(at: day) }
    let building = visible.filter { $0.isBeforeHandover(at: day) }
    let other = visible.filter { !$0.belongsToHoldings(at: day) && !$0.isBeforeHandover(at: day) }
    if !held.isEmpty || (visible.isEmpty && !report.isLoading) {
      inventoryTable(L10n.text("Held properties"), held, indexed: indexed, report: report)
    }
    if !building.isEmpty {
      EstateTable(title: L10n.text("Properties in construction"),
        headers: ["Property", "Handover date", "Purchase price paid", "Next installment", "Construction debt"].map { L10n.text($0) },
        rows: building.map { constructionRow($0, values: report.value?.holdings[$0.id], loading: report.isLoading) },
        financialColumns: [2, 3, 4], open: open, actions: { id in
          indexed[id].map(actions) ?? AnyView(EmptyView())
        }, loading: report.isLoading, openOnSelection: true)
    }
    if !other.isEmpty {
      inventoryTable(L10n.text("Other properties"), other, indexed: indexed, report: report)
    }
    if report.isLoading && visible.isEmpty {
      inventoryTable(L10n.text("My properties"), [], indexed: indexed, report: report)
    }
  }

  private func inventoryTable(_ title: String, _ properties: [RealEstateProperty],
    indexed: [UUID: RealEstateProperty], report: EstateReportPhase<EstateInventoryReport>
  ) -> some View {
    EstateTable(title: title, subtitle: L10n.text("Amounts at the ownership share"),
      headers: ["Property", "Use", "Property market value", "Outstanding debt", "Equity", "Cash flow"].map { L10n.text($0) }, rows: properties.map { row($0, values: report.value?.holdings[$0.id], loading: report.isLoading) },
      financialColumns: [2, 3, 4, 5], open: open, actions: { id in
        indexed[id].map(actions) ?? AnyView(EmptyView())
      }, loading: report.isLoading, openOnSelection: true)
  }

  @ViewBuilder private func attention(_ report: EstateInventoryReport, visible: Set<UUID>) -> some View {
    let rent = report.openRent.flatMap { visible.contains($0.property.id) ? $0 : nil }
    let installment = report.nextInstallment.flatMap { visible.contains($0.property.id) ? $0 : nil }
    if rent != nil || installment != nil {
      reportPanel(L10n.text("Items to watch")) {
        if let rent { notice(rent, title: "Rent outstanding", section: .rental) }
        if rent != nil && installment != nil { Divider() }
        if let installment { notice(installment, title: "Next installment", section: .construction) }
      }
    }
  }

  private func notice(_ item: EstateInventoryReport.Notice, title: String, section: RealEstateSection) -> some View {
    HStack(spacing: 10) {
      Image(systemName: section.icon).foregroundStyle(WorkbenchStyle.teal).accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 3) {
        HStack {
          Text(L10n.text(title)).fontWeight(.semibold)
          FinancialValue(estateMoney(item.amount, item.property.currency)).monospacedDigit()
        }
        Text([item.property.name, item.title, WorkbenchFormat.dayLabel(item.day)].joined(separator: " · "))
          .font(.caption).foregroundStyle(.secondary)
      }
      Spacer()
      Button(section.title) { navigate(section, item.property.id) }.estateActionStyle()
    }
  }

  private func row(_ property: RealEstateProperty, values: EstateHoldingValues?, loading: Bool) -> EstateTableRow {
    let usage = values?.usage
    let status = if let usage, usage.vacant > 0 { L10n.text("%lld vacant", usage.vacant) }
      else if let usage, usage.active > 0, usage.rented + usage.ownerUsed == usage.active { L10n.text("Fully occupied") }
      else { property.status.title }
    let note = if let usage, usage.active > 0 {
      L10n.text("%lld of %lld rented", usage.rented, usage.active)
    } else { "" }
    return EstateTableRow(id: property.id, cells: [
      propertyCell(property),
      .init(text: status, pill: usage?.vacant == 0, label: note.isEmpty ? nil : note),
      .money(values?.value, currency: property.currency,
        label: values?.valuationDay.map { WorkbenchFormat.dayLabel($0) }, loading: loading),
      .money(values?.debt, currency: property.currency, loading: loading),
      .money(values?.equity, currency: property.currency, loading: loading),
      .money(values?.cash, currency: property.currency, loading: loading)
    ], icon: "house")
  }

  private func constructionRow(_ property: RealEstateProperty, values: EstateHoldingValues?, loading: Bool) -> EstateTableRow {
    let handover = property.handoverDay ?? property.plannedConstructionEnd
    let ratio = values?.construction?.paidFraction.map { NSDecimalNumber(decimal: $0) }
    let next = values?.construction?.next
    return EstateTableRow(id: property.id, cells: [
      propertyCell(property),
      .init(text: WorkbenchFormat.dayLabel(handover), label: handover == nil ? nil : L10n.text("Planned"), sortKey: handover),
      .init(text: WorkbenchFormat.percent(ratio.map { $0.doubleValue * 100 }, fractionDigits: 0...1),
        rawAmount: ratio?.stringValue, sensitive: true, loading: loading),
      .money(next?.amounts.outstandingPayment, currency: property.currency,
        label: next.map { WorkbenchFormat.dayLabel($0.milestone.day) }, loading: loading),
      .money(values?.debt, currency: property.currency, loading: loading)
    ], icon: "hammer")
  }

  private func propertyCell(_ property: RealEstateProperty) -> EstateCell {
    let details = [property.address, property.category].filter { !$0.isEmpty }.joined(separator: " · ")
    return .init(text: property.name, label: details.isEmpty ? nil : details)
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
  let addRecord: (RealEstateKind) -> Void
  let selectSection: (RealEstateSection) -> Void
  let openWorkbookActual: () -> Void
  @Environment(\.hidesFinancialValues) private var hidden
  @Environment(\.previewsReportLoading) private var previewsLoading

  var body: some View {
    let report = previewsLoading ? .loading : snapshot.phase(for: key)
    VStack(alignment: .leading, spacing: WorkbenchStyle.pageSpacing) {
      WorkbenchBackButton(L10n.text("Back to holdings"), action: back)
      metrics(report)
      if let error = report.error { EstateReportError(message: error) }
      let next = nextSteps(report.value)
      if !next.isEmpty {
        reportPanel(L10n.text("Next steps")) {
          ForEach(next, id: \.title) { step in
            Button(L10n.text(step.title), systemImage: step.section.icon) {
              if let kind = step.kind { addRecord(kind) }
              else { selectSection(step.section) }
            }
            .estateActionStyle()
            .disabled(hidden && step.kind != nil)
          }
        }
      }
      WorkbenchColumns(minimumPrimaryWidth: 445, secondaryWidth: 310, equalHeights: true) {
        if property.isBeforeHandover(at: key.day) { constructionProgress(report) }
        else if EstateValuationChange.hasComparableHistory([property], from: "", through: key.day) { chart }
        else if let latest = EstateValuationChange(properties: [property], through: key.day) {
          reportPanel(L10n.text("Latest confirmed valuation"), subtitle: WorkbenchFormat.dayLabel(latest.entry.day)) {
            valueLine("Property market value", latest.entry.number("amount"), property.currency)
            if let source = latest.entry.values["source"], !source.isEmpty {
              estateValueLine("Source", source)
            }
            Button(L10n.text("Open valuations")) { selectSection(.values) }.estateActionStyle()
          }
        }
        reportPanel(L10n.text("Property details"), subtitle: property.address) {
          LabeledContent(L10n.text("Status"), value: estateHoldingStatus(property, at: key.day,
            values: report.value?.values, loading: report.isLoading))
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
            valueLine("Purchase price", acquisition.number("amount"), property.currency)
            Button(L10n.text("Acquisition")) { editRecord(acquisition) }.disabled(hidden)
          } else {
            Button(L10n.text("Enter acquisition and price")) { addRecord(.acquisition) }.disabled(hidden)
          }
          if let sale = property.entries.first(where: { $0.kind == .sale }) {
            Button(L10n.text("Sale")) { editRecord(sale) }.disabled(hidden)
          }
        }
      }
      relatedSections(report.value?.values.usage)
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

  private func nextSteps(_ report: EstatePropertyReport?) -> [(title: String, section: RealEstateSection, kind: RealEstateKind?)] {
    guard let report, property.status == .owned || property.status == .planning else { return [] }
    var items: [(String, RealEstateSection, RealEstateKind?)] = []
    if !property.isBeforeHandover(at: key.day) {
      if report.values.value == nil { items.append(("Record the first valuation", .values, .valuation)) }
      if report.values.debt == nil { items.append(("Review confirmed loan balances", .financing, nil)) }
    }
    if !property.entries.contains(where: { $0.kind == .unit }) {
      items.append(("Add the first unit", .units, .unit))
    }
    return items
  }

  private func metrics(_ report: EstateReportPhase<EstatePropertyReport>) -> some View {
    let values = report.value?.values
    let building = property.isBeforeHandover(at: key.day)
    return HStack {
      if building {
        metric("Purchase price", values?.construction?.price, "Before closing costs",
          "house", loading: report.isLoading, featured: true)
        metric("Purchase price paid", values?.construction?.paid, "Confirmed purchase payments",
          "checkmark", loading: report.isLoading)
        metric("Construction debt", values?.debt, "Confirmed before handover",
          "building.columns", loading: report.isLoading)
      } else {
        metric("Property value", values?.value, WorkbenchFormat.dayLabel(values?.valuationDay),
          "house", loading: report.isLoading, featured: true)
        metric("Outstanding debt", values?.debt, "Confirmed balances", "building.columns", loading: report.isLoading)
        metric("Equity", values?.equity, "At the ownership share", "chart.line.uptrend.xyaxis", loading: report.isLoading)
        metric("Cash flow", values?.cash, estateMonthLabel(key.day), "wallet.bifold", loading: report.isLoading)
      }
    }
  }

  private func constructionProgress(_ report: EstateReportPhase<EstatePropertyReport>) -> some View {
    let progress = report.value?.values.construction
    return reportPanel(L10n.text("Purchase price installments")) {
      FinancialContent(minHeight: 76) {
        if let fraction = progress?.paidFraction {
          let share = NSDecimalNumber(decimal: fraction).doubleValue
          estateValueLine("Purchase price paid", WorkbenchFormat.percent(share * 100, fractionDigits: 0...1))
          ProgressView(value: min(1, max(0, share))).tint(WorkbenchStyle.teal)
            .accessibilityLabel(L10n.text("Purchase price paid"))
        } else {
          valueLine("Purchase price paid", nil, property.currency, loading: report.isLoading)
        }
      }
      if let next = progress?.next {
        valueLine("Next installment", next.amounts.outstandingPayment, property.currency)
        Text(WorkbenchFormat.dayLabel(next.milestone.day) + " · " + next.milestone.name).foregroundStyle(.secondary)
      }
      Button(L10n.text("Open construction phase")) { selectSection(.construction) }.estateActionStyle()
    }
  }

  private func relatedSections(_ usage: EstateUnitUsage?) -> some View {
    let sections: [RealEstateSection] = property.isBeforeHandover(at: key.day)
      ? [.units, .financing, .values, .journal] : [.units, .rental, .cashFlow, .financing, .values, .journal]
    return reportPanel(L10n.text("Related property views")) {
      ForEach(sections) { item in
        HStack(spacing: 10) {
          Image(systemName: item.icon).foregroundStyle(WorkbenchStyle.teal).accessibilityHidden(true)
          VStack(alignment: .leading, spacing: 2) {
            Text(item.title).fontWeight(.medium)
            if item == .units, let usage {
              Text(L10n.text("%lld units recorded", usage.active + usage.planned)).font(.caption).foregroundStyle(.secondary)
            } else if item == .rental, let usage {
              Text(L10n.text("%lld rented · %lld vacant", usage.rented, usage.vacant))
                .font(.caption).foregroundStyle(.secondary)
            }
          }
          Spacer()
          Button(L10n.text("Open %@", item.title)) { selectSection(item) }.estateActionStyle()
        }
        if item != sections.last { Divider() }
      }
    }
  }

  private func metric(_ title: String, _ value: Decimal?, _ detail: String, _ symbol: String, loading: Bool = false, featured: Bool = false) -> some View {
    MetricCard(title: L10n.text(title), value: estateMoney(value, property.currency),
      detail: L10n.text(detail), symbol: symbol, featured: featured, isLoading: loading)
  }

  private var chart: some View {
    let phase = previewsLoading ? .loading : history.phase(for: key)
    return EstateTimeChart(title: L10n.text("Value history"), subtitle: WorkbenchFormat.dayLabel(key.day),
      currency: property.currency, points: phase.value.map { estateHistoryPoints($0, valueOnly: true) } ?? [], style: .step,
      loading: phase.isLoading, failure: phase.error)
      .task(id: key) { [document, property] in
        await history.load(key, document: key.document, interval: "Property history") {
          var input = document
          input.realEstate = [property]
          input.baseCurrency = property.currency
          return try RealEstateHoldingsHistory(document: input, through: key.day, from: nil, valueOnly: true)
        }
      }
  }
}

func estateHoldingStatus(_ property: RealEstateProperty, at day: String, values: EstateHoldingValues?, loading: Bool) -> String {
  if property.isBeforeHandover(at: day) { return L10n.text("Under construction") }
  guard property.status == .owned, !loading else { return property.status.title }
  if let debt = values?.debt { return L10n.text(debt == 0 ? "Debt-free" : "Financed") }
  return L10n.text("Balance unconfirmed")
}
