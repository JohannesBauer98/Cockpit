import AppCharts
import AppContracts
import AppPresentation
import PortfolioCore
import SwiftUI

func phoneHoldingNamePrecedes(_ lhs: Holding, _ rhs: Holding) -> Bool {
  let comparison = lhs.name.localizedStandardCompare(rhs.name)
  if comparison != .orderedSame { return comparison == .orderedAscending }
  return (lhs.portfolioId ?? "", lhs.securityId) < (rhs.portfolioId ?? "", rhs.securityId)
}

func phoneOverviewWithRankedHoldings(_ overview: Overview, document: PortfolioDocument) -> Overview {
  guard overview.holdings.count > 1 else { return overview }
  let singleCurrency = Set(overview.holdings.map(\.currency)).count == 1
  let fx = singleCurrency ? nil : try? PortfolioFX(document)
  let ranked = overview.holdings.map { holding -> (holding: Holding, value: Decimal?) in
    if singleCurrency || holding.currency == overview.baseCurrency {
      return (holding, WorkbenchFormat.decimal(holding.value))
    }
    guard let amount = holding.value else { return (holding, nil) }
    if WorkbenchFormat.decimal(amount) == 0 { return (holding, 0) }
    let converted = try? fx?.convert(amount, from: holding.currency, to: overview.baseCurrency, date: overview.date)
    return (holding, WorkbenchFormat.decimal(converted))
  }.sorted { left, right in
    switch (left.value, right.value) {
    case (.some(let a), .some(let b)) where a != b: return a > b
    case (.some, nil): return true
    case (nil, .some): return false
    default: return phoneHoldingNamePrecedes(left.holding, right.holding)
    }
  }
  var result = overview
  result.holdings = ranked.map(\.holding)
  return result
}

struct PhoneHoldingKey: Hashable {
  let securityID: String
  let portfolioID: String?

  init(_ holding: Holding) {
    securityID = holding.securityId
    portfolioID = holding.portfolioId
  }

  func matches(_ holding: Holding) -> Bool { self == PhoneHoldingKey(holding) }
}

struct PhoneHoldingRows: View {
  @EnvironmentObject private var model: PhoneModel
  let rows: [Holding]
  let push: (PhoneRoute) -> Void

  var body: some View {
    PhoneCard {
      ForEach(rows.map(Item.init)) { item in
        let holding = item.holding
        let portfolio = model.document.portfolios.first { $0.id == holding.portfolioId }?.name
        Button { push(.holding(item.id)) } label: {
          PhoneRow(title: holding.name, detail: portfolio ?? holding.currency,
            symbol: "chart.bar.xaxis", value: WorkbenchFormat.money(holding.value, holding.currency), next: true)
        }.buttonStyle(.plain).accessibilityIdentifier("phone.holding.\(holding.securityId)")
        if let last = rows.last, !item.id.matches(last) {
          Divider().padding(.leading, 54)
        }
      }
    }
  }

  private struct Item: Identifiable {
    let holding: Holding
    var id: PhoneHoldingKey { PhoneHoldingKey(holding) }
  }
}

struct PhoneHoldings: View {
  @EnvironmentObject private var model: PhoneModel
  @Environment(\.assetVisibility) private var visibility
  @Environment(\.hidesFinancialValues) private var hidden
  @State private var search = ""
  @State private var sort = Sort.marketValue
  @State private var limit = 40
  let push: (PhoneRoute) -> Void

  private enum Sort: String, CaseIterable, Identifiable {
    case marketValue = "Market Value"
    case name = "Name"
    var id: Self { self }
  }

  var body: some View {
    if let overview = model.overview {
      let holdings = visibility.visibleHoldings(overview.holdings, in: model.document)
      let names = ledgerNames(model.document)
      let canSortByValue = !hidden && Set(holdings.map(\.currency)).count == 1
      let applied = canSortByValue ? sort : .name
      let filtered = holdings.filter { holding in
        search.isEmpty || holding.name.localizedStandardContains(search)
          || holding.portfolioId.flatMap { names[$0] }?.localizedStandardContains(search) == true
      }.sorted { lhs, rhs in
        if applied == .marketValue {
          let left = WorkbenchFormat.decimal(lhs.value) ?? 0
          let right = WorkbenchFormat.decimal(rhs.value) ?? 0
          if left != right { return left > right }
        }
        return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
      }
      HStack(spacing: 8) {
        PhoneSearchField(title: L10n.text("Search Securities or Portfolios"),
          prompt: L10n.text("Search Securities or Portfolios"), text: $search)
          .accessibilityIdentifier("phone.holdings.search")
          .onChange(of: search) { limit = 40 }
        Menu {
          if canSortByValue {
            Picker(L10n.text("Sort by"), selection: $sort) {
              ForEach(Sort.allCases) { Text(L10n.text($0.rawValue)).tag($0) }
            }
          }
          Button { push(.reportSettings) } label: {
            Label(L10n.text("Report settings"), systemImage: "calendar")
          }
        } label: {
          PhoneCompactLabel(title: L10n.text("Filters"), symbol: "slider.horizontal.3", iconOnly: true)
        }.accessibilityIdentifier("phone.holdings.filters")
      }
      Text([L10n.text("As of: %@", WorkbenchFormat.dayLabel(overview.date)),
        model.reportScopeSelection.title(in: model.document)].joined(separator: " · "))
        .font(.caption).foregroundStyle(.secondary)
        .accessibilityIdentifier("phone.holdings.scope")
      DataWarnings(title: L10n.text("Valuation Notes"), messages: valuationWarnings(overview))
      if filtered.isEmpty {
        PhoneEmpty(title: L10n.text("No visible positions"), symbol: "briefcase")
      } else {
        PhoneHoldingRows(rows: Array(filtered.prefix(limit)), push: push)
        if filtered.count > limit {
          PhoneAction(title: L10n.text("Show more"), symbol: "ellipsis", prominent: false) { limit += 40 }
        }
      }
    } else { PhoneReportState() }
  }
}

struct PhoneHoldingDetail: View {
  @EnvironmentObject private var model: PhoneModel
  let key: PhoneHoldingKey
  let push: (PhoneRoute) -> Void

  var body: some View {
    if let overview = model.overview, let holding = overview.holdings.first(where: key.matches) {
      let date = WorkbenchFormat.dayLabel(overview.date)
      PhoneCard {
        PhoneRow(title: holding.name, detail: L10n.text("Holdings as of %@", date), symbol: "chart.bar.xaxis")
        PhoneRow(title: L10n.text("Shares"), value: WorkbenchFormat.number(holding.shares))
        PhoneRow(title: L10n.text("Quote"), value: WorkbenchFormat.quote(holding.price, holding.currency))
        PhoneRow(title: L10n.text("Market Value"), value: WorkbenchFormat.money(holding.value, holding.currency))
        PhoneRow(title: L10n.text("Cost Basis"), value: WorkbenchFormat.money(holding.costBasis, holding.currency))
        PhoneRow(title: L10n.text("Absolute gain"), value: WorkbenchFormat.money(holding.gain, holding.currency))
        PhoneRow(title: L10n.text("Gain (%)"), value: WorkbenchFormat.percent(holding.gainPercent, signed: true))
      }
      if !holding.warnings.isEmpty {
        PhoneMessages(title: L10n.text("Valuation Notes"), messages: holding.warnings, symbol: "exclamationmark.triangle")
      }
      PhoneAction(title: L10n.text("Security Details"), symbol: "chart.line.uptrend.xyaxis", prominent: false) {
        push(.security(key.securityID))
      }.accessibilityIdentifier("phone.holding.security")
    } else { PhoneReportState() }
  }
}
