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
  var entirePortfolio = false
  let push: (PhoneRoute) -> Void

  var body: some View {
    PhoneCard {
      ForEach(rows.map(Item.init)) { item in
        let holding = item.holding
        let portfolio = model.document.portfolios.first { $0.id == holding.portfolioId }?.name
        Button { push(.holding(item.id, entirePortfolio: entirePortfolio)) } label: {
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
  @Environment(\.previewsReportLoading) private var previewsReportLoading
  @Environment(\.assetVisibility) private var visibility
  @Environment(\.hidesFinancialValues) private var hidden
  @State private var search = ""
  @State private var sort = Sort.marketValue
  @State private var limit = 40
  var entirePortfolio = false
  let push: (PhoneRoute) -> Void

  private enum Sort: String, CaseIterable, Identifiable {
    case marketValue = "Market Value"
    case name = "Name"
    var id: Self { self }
  }

  var body: some View {
    let overview = previewsReportLoading ? nil : (entirePortfolio ? model.homeOverview : model.overview)
    let pending = previewsReportLoading || (model.reporting && overview == nil)
    if overview != nil || pending {
      let holdings = visibility.visibleHoldings(overview?.holdings ?? [], in: model.document)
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
          Button { push(entirePortfolio ? .overviewReportSettings : .reportSettings) } label: {
            Label(L10n.text("Report settings"), systemImage: "calendar")
          }
        } label: {
          PhoneCompactLabel(title: L10n.text("Filters"), symbol: "slider.horizontal.3", iconOnly: true)
        }.accessibilityIdentifier("phone.holdings.filters")
      }
      Text([L10n.text("As of: %@", WorkbenchFormat.dayLabel(overview?.date ?? model.options.date)),
        (entirePortfolio ? ReportScopeSelection.client : model.reportScopeSelection).title(in: model.document)].joined(separator: " · "))
        .font(.caption).foregroundStyle(.secondary)
        .accessibilityIdentifier("phone.holdings.scope")
      DataWarnings(title: L10n.text("Valuation Notes"), messages: valuationWarnings(overview))
      if pending {
        PhoneCard { PhoneLoadingRows(count: 6, rowHeight: 58, loadingLabel: L10n.text("Calculating holdings")) }
      } else if filtered.isEmpty {
        PhoneEmpty(title: L10n.text("No visible positions"), symbol: "briefcase")
      } else {
        PhoneHoldingRows(rows: Array(filtered.prefix(limit)), entirePortfolio: entirePortfolio, push: push)
        if filtered.count > limit {
          PhoneAction(title: L10n.text("Show more"), symbol: "ellipsis", prominent: false) { limit += 40 }
        }
      }
    } else { PhoneReportState(entirePortfolio: entirePortfolio) }
  }
}

struct PhoneHoldingDetail: View {
  @EnvironmentObject private var model: PhoneModel
  let key: PhoneHoldingKey
  var entirePortfolio = false
  let push: (PhoneRoute) -> Void

  var body: some View {
    if let overview = entirePortfolio ? model.homeOverview : model.overview,
      let holding = overview.holdings.first(where: key.matches)
    {
      identity(holding, date: WorkbenchFormat.dayLabel(overview.date))
      valuation(holding)
      PhoneCard {
        PhonePanelHeading(title: L10n.text("Holdings and Valuation"))
          .padding([.horizontal, .top], 13).padding(.bottom, 8)
        Divider().padding(.horizontal, 13)
        PhoneRow(title: L10n.text("Shares"), value: WorkbenchFormat.number(holding.shares), compact: true)
        Divider().padding(.horizontal, 13)
        PhoneRow(title: L10n.text("Quote"), value: WorkbenchFormat.quote(holding.price, holding.currency), compact: true)
        Divider().padding(.horizontal, 13)
        PhoneRow(title: L10n.text("Cost Basis", key: "holding.costBasis"),
          value: WorkbenchFormat.money(holding.costBasis, holding.currency),
          compact: true)
      }
      if !holding.warnings.isEmpty {
        PhoneMessages(title: L10n.text("Valuation Notes"), messages: holding.warnings, symbol: "exclamationmark.triangle")
      }
      PhoneRowLink(title: L10n.text("Open Security"), symbol: "chart.line.uptrend.xyaxis") {
        push(.security(key.securityID))
      }.background(WorkbenchStyle.teal.opacity(0.10), in: RoundedRectangle(cornerRadius: WorkbenchStyle.panelCorner))
        .accessibilityIdentifier("phone.holding.security")
    } else { PhoneReportState(entirePortfolio: entirePortfolio) }
  }

  private func identity(_ holding: Holding, date: String) -> some View {
    PhoneCard {
      HStack(spacing: 12) {
        Group {
          if let ticker = model.security(key.securityID)?.ticker, !ticker.isEmpty {
            Text(ticker).lineLimit(1).minimumScaleFactor(0.6)
          } else {
            Image(systemName: "chart.bar.xaxis")
          }
        }.font(.caption.weight(.bold)).foregroundStyle(WorkbenchStyle.teal)
          .frame(width: 44, height: 44)
          .background(WorkbenchStyle.teal.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
          .accessibilityHidden(true)
        PhonePanelHeading(title: holding.name, subtitle: L10n.text("Holdings as of %@", date))
      }.padding(13)
    }
  }

  private func valuation(_ holding: Holding) -> some View {
    PhoneCard {
      VStack(alignment: .leading, spacing: 12) {
        PhoneMetric(title: L10n.text("Market Value"), value: WorkbenchFormat.money(holding.value, holding.currency),
          valueFont: .largeTitle.weight(.semibold))
        PhoneHoldingGain(holding: holding)
      }.padding(13)
    }
  }
}

private struct PhoneHoldingGain: View {
  @Environment(\.hidesFinancialValues) private var hidden
  let holding: Holding

  var body: some View {
    let tint = hidden ? Color.secondary : WorkbenchFormat.percentColor(holding.gainPercent)
    PhoneControlGroup {
      Text(L10n.text("Capital Gain")).font(.subheadline)
        .frame(maxWidth: .infinity, alignment: .leading)
      ViewThatFits(in: .horizontal) {
        HStack(spacing: 8) {
          amount.fixedSize(horizontal: true, vertical: false)
          percentage(tint: tint).fixedSize(horizontal: true, vertical: false)
        }
        VStack(alignment: .leading, spacing: 5) { amount; percentage(tint: tint) }
      }
      .font(.subheadline.weight(.semibold)).monospacedDigit()
      .foregroundStyle(tint)
    }
    .padding(10)
    .background(tint.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
  }

  private var amount: some View {
    let prefix = (WorkbenchFormat.decimal(holding.gain) ?? 0) > 0 ? "+" : ""
    return FinancialValue(prefix + WorkbenchFormat.money(holding.gain, holding.currency))
      .accessibilityHint(L10n.text("Absolute gain"))
  }

  private func percentage(tint: Color) -> some View {
    FinancialValue(WorkbenchFormat.percent(holding.gainPercent, signed: true))
      .padding(.horizontal, 7).padding(.vertical, 3)
      .background(tint.opacity(0.08), in: Capsule())
      .accessibilityHint(L10n.text("Gain (%)"))
  }
}
