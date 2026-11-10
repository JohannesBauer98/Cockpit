import AppCharts
import AppContracts
import AppPresentation
import PaymentsState
import PortfolioCore
import SwiftUI
import UniformTypeIdentifiers

struct PhoneOverview: View {
  @EnvironmentObject private var model: PhoneModel
  @Environment(\.assetVisibility) private var visibility
  let push: (PhoneRoute) -> Void
  @State private var showsReturn = false

  var body: some View {
    HStack {
      Button { push(.documents) } label: {
        Label(L10n.text("Portfolios"), systemImage: "folder")
      }.buttonStyle(.bordered)
      Spacer()
      Button { push(.reportSettings) } label: {
        Label(model.period.title, systemImage: "calendar")
      }.buttonStyle(.bordered)
    }.font(.subheadline.weight(.medium))
    if let overview = model.overview {
      hero(overview)
      PhoneMetricPair(
        first: PhoneMetric(title: L10n.text("Securities"), value: WorkbenchFormat.money(overview.securitiesValue, overview.baseCurrency)),
        second: PhoneMetric(title: L10n.text("Cash"), value: WorkbenchFormat.money(overview.cashValue, overview.baseCurrency)))
      let holdings = visibility.visibleHoldings(overview.holdings, in: model.document)
      PhoneSection(L10n.text("Holdings", key: "report.balances")) {
        if holdings.isEmpty {
          PhoneEmpty(title: L10n.text("No holdings"), symbol: "chart.bar.xaxis")
        } else {
          PhoneCard {
            ForEach(Array(holdings.prefix(6).enumerated()), id: \.offset) { _, holding in
              Button { push(.security(holding.securityId)) } label: {
                PhoneRow(title: model.security(holding.securityId)?.name ?? holding.securityId,
                  detail: holding.currency, symbol: "chart.bar.xaxis",
                  value: WorkbenchFormat.money(holding.value, holding.currency), next: true)
              }.buttonStyle(.plain)
            }
          }
        }
      }
      PhoneSection(L10n.text("Asset Mix")) {
        PhoneCard {
          OverviewAssetMixChart(overview: overview).padding(13)
          PhoneRow(title: L10n.text("Securities"), value: WorkbenchFormat.money(overview.securitiesValue, overview.baseCurrency))
          PhoneRow(title: L10n.text("Accounts"), value: WorkbenchFormat.money(overview.cashValue, overview.baseCurrency))
          PhoneAction(title: L10n.text("Open Allocation"), symbol: "arrow.right", prominent: false) {
            push(.section(.allocation))
          }.padding(13)
        }
      }
      PhoneAction(title: L10n.text("Import & Export"), symbol: "arrow.down.doc", prominent: false) {
        push(.section(.transfer))
      }
      if !overview.warnings.isEmpty {
        PhoneMessages(title: L10n.text("Data warnings"), messages: overview.warnings, symbol: "exclamationmark.triangle")
      }
    } else {
      PhoneReportState()
    }
  }

  private func hero(_ overview: Overview) -> some View {
    PhoneCard {
      VStack(alignment: .leading, spacing: 12) {
        VStack(alignment: .leading, spacing: 5) {
          Text(showsReturn ? L10n.text("Time-Weighted Rate of Return") : L10n.text("Total Assets"))
            .font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            .accessibilityAddTraits(.isHeader)
          Group {
            if showsReturn {
              Text(WorkbenchFormat.percent(overview.twr, signed: true))
            } else {
              FinancialValue(WorkbenchFormat.money(overview.totalValue, overview.baseCurrency))
            }
          }.font(.largeTitle.weight(.semibold)).monospacedDigit()
          Text(model.reportScopeSelection.title(in: model.document))
            .font(.caption).foregroundStyle(.secondary)
        }
        Picker(L10n.text("Chart Metric"), selection: $showsReturn) {
          Text(L10n.text("Portfolio Value")).tag(false)
          Text(L10n.text("Return")).tag(true)
        }.pickerStyle(.segmented).labelsHidden()
        Divider()
        WealthChart(points: overview.timeline, currency: overview.baseCurrency, returnSeries: showsReturn,
          valueLabel: L10n.text("Total Assets"), chartHeight: 218)
      }.padding(14)
    }
  }
}

struct PhoneReportState: View {
  @EnvironmentObject private var model: PhoneModel
  var body: some View {
    if model.reporting {
      ProgressView(L10n.text("Calculating…")).frame(maxWidth: .infinity).padding(28)
    } else if let message = model.reportError {
      PhoneMessages(title: L10n.text("Report unavailable"), messages: [message], symbol: "exclamationmark.circle")
    } else {
      PhoneEmpty(title: L10n.text("No report available"), symbol: "chart.bar")
    }
  }
}

struct PhoneMenu: View {
  let push: (PhoneRoute) -> Void

  var body: some View {
    group(L10n.text("Portfolio"), sections: [.accounts, .groups, .watchlists, .plans])
    group(L10n.text("Analysis"), sections: [.dashboards, .performance, .allocation, .payments, .trades, .currencies])
    group(L10n.text("Manage"), sections: [.transfer, .settings])
    PhoneCard {
      link(L10n.text("Switch portfolio"), symbol: "folder", route: .documents)
      Divider().padding(.leading, 54)
      link(L10n.text("Get started"), symbol: "sparkles", route: .onboarding)
    }
  }

  private func group(_ title: String, sections: [AppSection]) -> some View {
    PhoneSection(title) {
      PhoneCard {
        ForEach(sections) { section in
          link(section.phoneTitle, symbol: section.icon, route: .section(section))
            .accessibilityIdentifier("phone.section.\(section.rawValue)")
          if section != sections.last { Divider().padding(.leading, 54) }
        }
      }
    }
  }
  private func link(_ title: String, symbol: String, route: PhoneRoute) -> some View {
    Button { push(route) } label: { PhoneRow(title: title, symbol: symbol, next: true) }
      .buttonStyle(.plain)
  }
}

struct PhoneSectionPage: View {
  @Binding var showsClassifications: Bool
  @Binding var selectedTaxonomy: String
  @EnvironmentObject private var model: PhoneModel
  @Environment(\.assetVisibility) private var visibility
  let section: AppSection
  let push: (PhoneRoute) -> Void
  @State private var filter = ""

  var body: some View {
    switch section {
    case .securities: securities
    case .accounts: accounts
    case .groups: entities(.group)
    case .watchlists: entities(.watchlist)
    case .plans: entities(.plan)
    case .transactions: PhoneBookingList(push: push)
    case .performance: PhonePerformance(push: push)
    case .allocation: PhoneAllocation(showsClassifications: $showsClassifications, taxonomy: $selectedTaxonomy, push: push)
    case .trades: PhoneTrades(push: push)
    case .payments: PhonePayments(push: push)
    case .currencies: PhoneCurrencies()
    case .dashboards: PhoneDashboards(push: push)
    default: EmptyView()
    }
  }

  private var securities: some View {
    let rows = visibility.securities(in: model.document).filter { row in
      filter.isEmpty || [row.name, row.isin ?? "", row.ticker ?? ""].contains {
        $0.localizedCaseInsensitiveContains(filter)
      }
    }
    return VStack(alignment: .leading, spacing: 15) {
      PhoneField(label: L10n.text("Search securities"), value: $filter)
      PhoneAction(title: L10n.text("Add security"), symbol: "plus") { push(.editEntity(.security, nil)) }
      PhoneSection(L10n.text("Securities")) {
        if rows.isEmpty { PhoneEmpty(title: L10n.text("No securities found"), symbol: "magnifyingglass") }
        else {
          PhoneCard {
            ForEach(rows) { security in
              Button { push(.security(security.id)) } label: {
                PhoneRow(title: security.name, detail: [security.ticker, security.isin, security.currency].compactMap { $0 }.joined(separator: " · "),
                  symbol: "chart.line.uptrend.xyaxis",
                  value: WorkbenchFormat.quote(security.latest?.value ?? security.prices.max(by: { $0.date < $1.date })?.value, security.currency), next: true)
              }.buttonStyle(.plain)
              Divider().padding(.leading, 54)
            }
          }
        }
      }
    }
  }

  @ViewBuilder private var accounts: some View {
    PhoneMetricPair(first: PhoneMetric(title: L10n.text("Cash"), value: WorkbenchFormat.money(model.overview?.cashValue, model.document.baseCurrency)),
      second: PhoneMetric(title: L10n.text("Securities"), value: WorkbenchFormat.money(model.overview?.securitiesValue, model.document.baseCurrency)))
    PhoneSection(L10n.text("Cash accounts")) {
      if visibility.accounts(in: model.document).isEmpty { PhoneEmpty(title: L10n.text("No accounts"), symbol: "building.columns") }
      else {
        PhoneCard {
          ForEach(visibility.accounts(in: model.document)) { account in
            let balance = model.overview?.balances.first { $0.accountId == account.id }?.balance
            Button { push(.account(account.id)) } label: {
              PhoneRow(title: account.name, detail: account.currency, symbol: "building.columns",
                value: WorkbenchFormat.money(balance, account.currency), next: true)
            }.buttonStyle(.plain)
          }
        }
      }
      PhoneAction(title: L10n.text("Add account"), symbol: "plus", prominent: false) { push(.editEntity(.account, nil)) }
    }
    PhoneSection(L10n.text("Securities accounts")) {
      if visibility.portfolios(in: model.document).isEmpty { PhoneEmpty(title: L10n.text("No securities accounts"), symbol: "briefcase") }
      else {
        PhoneCard {
          ForEach(visibility.portfolios(in: model.document)) { portfolio in
            Button { push(.portfolio(portfolio.id)) } label: {
              PhoneRow(title: portfolio.name, detail: model.document.accounts.first { $0.id == portfolio.referenceAccountId }?.name,
                symbol: "briefcase", next: true)
            }.buttonStyle(.plain)
          }
        }
      }
      PhoneAction(title: L10n.text("Add securities account"), symbol: "plus", prominent: false) {
        push(.editEntity(.portfolio, nil))
      }
    }
  }

  private func entities(_ entity: PhoneEntity) -> some View {
    let rows = entity.rows(model.document)
    return VStack(alignment: .leading, spacing: 15) {
      PhoneAction(title: L10n.text("Add %@", entity.title), symbol: "plus") { push(.editEntity(entity, nil)) }
      if rows.isEmpty { PhoneEmpty(title: L10n.text("Nothing here yet"), symbol: entity.icon) }
      else {
        PhoneCard {
          ForEach(rows) { row in
            Button { push(entity.route(row.id)) } label: {
              PhoneRow(title: row.name, detail: row.detail, symbol: entity.icon, next: true)
            }.buttonStyle(.plain)
            Divider().padding(.leading, 54)
          }
        }
      }
    }
  }
}

struct PhoneReportSettings: View {
  @EnvironmentObject private var model: PhoneModel
  var body: some View {
    PhoneSection(L10n.text("Reporting period")) {
      PhoneCard {
        Picker(L10n.text("Period"), selection: $model.period) {
          ForEach(ReportPeriod.allCases) { Text($0.title).tag($0) }
        }.padding(13)
        Divider()
        DatePicker(L10n.text("Valuation date"), selection: $model.valuationDate, displayedComponents: .date).padding(13)
        if model.period == .custom {
          DatePicker(L10n.text("Start date"), selection: $model.customStartDate,
                     in: ...model.valuationDate, displayedComponents: .date).padding(13)
        }
      }
    }
    PhoneSection(L10n.text("Report scope")) {
      PhoneCard {
        Picker(L10n.text("Scope"), selection: $model.reportScopeSelection) {
          Text(L10n.text("Entire Portfolio")).tag(ReportScopeSelection.client)
          ForEach(model.document.accounts) { Text($0.name).tag(ReportScopeSelection.account($0.id)) }
          ForEach(model.document.portfolios) { Text($0.name).tag(ReportScopeSelection.portfolio($0.id)) }
          ForEach(model.document.portfolioGroups ?? []) { Text($0.name).tag(ReportScopeSelection.group($0.id)) }
        }.padding(13)
        Picker(L10n.text("Cost basis"), selection: $model.costMethod) {
          Text("FIFO").tag("fifo")
          Text(L10n.text("Moving average")).tag("movingAverage")
        }.padding(13)
      }
    }
  }
}

struct PhonePerformance: View {
  @EnvironmentObject private var model: PhoneModel
  let push: (PhoneRoute) -> Void
  var body: some View {
    PhoneAction(title: model.period.title, symbol: "calendar", prominent: false) { push(.reportSettings) }
    if let overview = model.overview {
      PhoneMetricPair(first: PhoneMetric(title: L10n.text("Time-weighted return"), value: WorkbenchFormat.percent(overview.twr, signed: true)),
        second: PhoneMetric(title: "IRR", value: WorkbenchFormat.percent(overview.irr, signed: true)))
      PhoneSection(L10n.text("Return over time")) {
        PhoneCard {
          WealthChart(points: overview.timeline, currency: overview.baseCurrency, returnSeries: true,
            chartHeight: 218).padding(14)
        }
      }
      PhoneSection(L10n.text("Risk & Return")) {
        let risk = calculateRisk(overview.timeline)
        PhoneCard {
          PhoneRow(title: L10n.text("Volatility"), value: WorkbenchFormat.percent(risk.annualizedVolatilityPercent))
          PhoneRow(title: L10n.text("Max drawdown"), value: WorkbenchFormat.percent(risk.maxDrawdownPercent))
          PhoneRow(title: L10n.text("Absolute gain"), value: WorkbenchFormat.money(overview.gain, overview.baseCurrency))
        }
      }
    } else { PhoneReportState() }
  }
}

struct PhoneAllocation: View {
  @EnvironmentObject private var model: PhoneModel
  @Binding var showsClassifications: Bool
  @Binding var taxonomy: String
  @State private var currency = ""
  @Environment(\.assetVisibility) private var visibility
  @Environment(\.hidesFinancialValues) private var hidden
  let push: (PhoneRoute) -> Void
  var body: some View {
    Picker(L10n.text("View"), selection: $showsClassifications) {
      Text(L10n.text("Market Values")).tag(false)
      Text(L10n.text("Classifications")).tag(true)
    }.pickerStyle(.segmented).labelsHidden()
    PhoneAction(title: model.reportScopeSelection.title(in: model.document),
      symbol: "scope", prominent: false) { push(.reportSettings) }
    if showsClassifications {
      classifications
    } else if let overview = model.overview {
      PhoneMetricPair(first: PhoneMetric(title: L10n.text("Securities"), value: WorkbenchFormat.money(overview.securitiesValue, overview.baseCurrency)),
        second: PhoneMetric(title: L10n.text("Cash"), value: WorkbenchFormat.money(overview.cashValue, overview.baseCurrency)))
      marketDistribution(overview.holdings)
    } else { PhoneReportState() }
  }

  private var classifications: some View {
    let current = model.document.taxonomies.first { $0.id == taxonomy } ?? model.document.taxonomies.first
    return PhoneSection(L10n.text("Classifications")) {
      if let current {
        PhoneCard {
          Picker(L10n.text("Taxonomy"), selection: Binding(get: { current.id }, set: { taxonomy = $0 })) {
            ForEach(model.document.taxonomies) { Text($0.name).tag($0.id) }
          }.padding(13)
          Button(L10n.text("Edit Classification")) { push(.taxonomyEditor(current.id)) }.padding(13)
        }
        if let report = try? model.reportScopeSelection.prepare(in: model.document, options: model.options),
           let allocation = try? calculateTaxonomyAllocation(report.document, taxonomyId: current.id, options: report.options) {
          ForEach([false, true], id: \.self) { target in
            PhoneSection(L10n.text(target ? "Desired Distribution" : "Current Distribution")) {
              PhoneCard {
                TaxonomyDistributionChart(allocation: allocation, taxonomy: current, isTarget: target).padding(13)
              }
            }
          }
          PhoneCard {
            ForEach(allocation.items) { item in
              PhoneRow(title: item.name,
                detail: hidden ? nil : L10n.text("Target: %@", WorkbenchFormat.percent(item.targetPercent)),
                value: WorkbenchFormat.percent(item.actualPercent))
                .padding(.leading, CGFloat(min(4, item.depth)) * 8)
            }
          }
        } else {
          PhoneEmpty(title: L10n.text("Classification could not be calculated"), symbol: "exclamationmark.triangle")
        }
        PhoneAction(title: L10n.text("Rebalancing"), symbol: "scale.3d", prominent: false) { push(.rebalancing) }
      }
      PhoneAction(title: L10n.text("New Classification"), symbol: "plus", prominent: false) { push(.taxonomyEditor(nil)) }
    }
  }

  private func marketDistribution(_ allHoldings: [Holding]) -> some View {
    let holdings = visibility.visibleHoldings(allHoldings, in: model.document)
    let currencies = Set(holdings.map(\.currency)).sorted()
    let base = model.document.baseCurrency
    let selected = currencies.contains(currency) ? currency : currencies.contains(base) ? base : currencies.first ?? base
    let amounts = holdings.filter { $0.currency == selected }.reduce(into: [String: Decimal]()) { grouped, holding in
      guard let value = WorkbenchFormat.decimal(holding.value), value > 0 else { return }
      grouped[holding.securityId, default: 0] += value
    }
    let rows = amounts.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }
    let featured = rows.prefix(AllocationStyle.holdingColors.count)
    let remaining = rows.dropFirst(featured.count).reduce(Decimal.zero) { $0 + $1.value }
    let slices = featured.enumerated().map { index, row in
      AllocationRingChart.Slice(id: row.key, title: model.security(row.key)?.name ?? row.key,
        amount: row.value, color: AllocationStyle.holdingColors[index])
    }
    let other = AllocationRingChart.Slice(id: "", title: L10n.text("Other Holdings"), amount: remaining,
      color: AllocationStyle.other)
    let names = ledgerNames(model.document)
    let visibleRows = hidden ? rows.sorted { (names[$0.key] ?? $0.key).localizedStandardCompare(names[$1.key] ?? $1.key) == .orderedAscending } : rows
    return PhoneSection(L10n.text("Market Value Distribution")) {
      PhoneCard {
        if currencies.count > 1 {
          Picker(L10n.text("Quote currency"), selection: Binding(get: { selected }, set: { currency = $0 })) {
            ForEach(currencies, id: \.self) { Text($0).tag($0) }
          }.padding(13)
        }
        if rows.isEmpty {
          EmptyPanel(L10n.text("No Valued Holdings"),
            L10n.text("This allocation requires securities with a positive market value."), symbol: "chart.pie")
        } else {
          AllocationRingChart(slices: remaining > 0 ? slices + [other] : slices, currency: selected,
            title: L10n.text("Donut chart of market value allocation"), totalLabel: L10n.text("Total Market Value"),
            height: 224, emphasizesTotal: true).padding(12)
        }
        ForEach(visibleRows, id: \.key) { row in
          Button { push(.security(row.key)) } label: {
            PhoneRow(title: names[row.key] ?? row.key,
              value: row.value.formatted(.currency(code: selected).locale(WorkbenchFormat.locale)), next: true)
          }.buttonStyle(.plain)
        }
      }
    }
  }
}

struct PhoneTrades: View {
  @EnvironmentObject private var model: PhoneModel
  let push: (PhoneRoute) -> Void
  var body: some View {
    if let context = try? model.reportScopeSelection.prepare(in: model.document, options: model.options),
       let trades = try? collectClosedTrades(context.document, options: context.options) {
      PhoneMetricPair(first: PhoneMetric(title: L10n.text("Closed trades"), value: String(trades.trades.count), sensitive: false),
        second: PhoneMetric(title: L10n.text("Open trades"), value: String(trades.openTrades.count), sensitive: false))
      PhoneSection(L10n.text("Closed trades")) {
        if trades.trades.isEmpty { PhoneEmpty(title: L10n.text("No closed trades"), symbol: "arrow.left.arrow.right") }
        else {
          PhoneCard {
            ForEach(Array(trades.trades.enumerated()), id: \.offset) { _, trade in
              tradeRow(trade.securityId, date: trade.end, value: trade.profitLoss, currency: trade.currency)
            }
          }
        }
      }
      PhoneSection(L10n.text("Open trades")) {
        if trades.openTrades.isEmpty { PhoneEmpty(title: L10n.text("No open trades"), symbol: "arrow.left.arrow.right") }
        else {
          PhoneCard {
            ForEach(Array(trades.openTrades.enumerated()), id: \.offset) { _, trade in
              tradeRow(trade.securityId, date: trade.start, value: trade.profitLoss, currency: trade.currency)
            }
          }
        }
      }
      if !trades.warnings.isEmpty {
        PhoneMessages(title: L10n.text("Warnings"), messages: trades.warnings, symbol: "exclamationmark.triangle")
      }
    } else { PhoneReportState() }
  }
  private func tradeRow(_ security: String, date: String, value: String?, currency: String) -> some View {
    Button { push(.security(security)) } label: {
      PhoneRow(title: model.security(security)?.name ?? L10n.text("Security"), detail: WorkbenchFormat.dayLabel(date),
               symbol: "arrow.left.arrow.right", value: WorkbenchFormat.money(value, currency), next: true)
    }.buttonStyle(.plain)
  }
}

struct PhonePayments: View {
  @EnvironmentObject private var model: PhoneModel
  @Environment(\.assetVisibility) private var visibility
  let push: (PhoneRoute) -> Void
  @State private var mode: PaymentMode = .earnings
  @State private var gross = true
  @State private var view: Presentation
  @State private var grouping: PaymentGrouping = .month
  @State private var cumulative = false
  @State private var consolidateRetired = false
  @State private var year: Int?

  private enum Presentation: String, CaseIterable, Identifiable {
    case chart = "Verlauf"
    case matrix = "Matrix"
    case calendar = "Kalender"
    case bookings = "Buchungen"
    var id: Self { self }
  }

  init(push: @escaping (PhoneRoute) -> Void, showsMatrix: Bool = false) {
    self.push = push
    _view = State(initialValue: showsMatrix ? .matrix : .chart)
  }

  var body: some View {
    PhoneCard {
      ViewThatFits(in: .horizontal) {
        HStack { paymentControls }
        VStack(alignment: .leading) { paymentControls }
      }.padding([.horizontal, .top], 12)
      Picker(L10n.text("Payment View"), selection: $view) {
        ForEach(Presentation.allCases) { Text(L10n.legacyText($0.rawValue)).tag($0) }
      }.pickerStyle(.segmented).labelsHidden().padding(12)
    }
    if let context = try? model.reportScopeSelection.prepare(in: model.document, options: model.options) {
      let options = reportOptionsWithStart(context)
      if let start = options.from,
         let report = try? calculatePayments(context.document, options: options, mode: mode, gross: gross) {
        results(report, matrix: makeMatrix(report, from: start, to: options.date))
        if !report.warnings.isEmpty {
          PhoneMessages(title: L10n.text("Payment Notes"), messages: report.warnings, symbol: "exclamationmark.triangle")
        }
      } else {
        PhoneEmpty(title: L10n.text("Could Not Calculate Payments"), symbol: "exclamationmark.triangle")
      }
    } else { PhoneReportState() }
  }

  @ViewBuilder private var paymentControls: some View {
    Picker(L10n.text("Payment Type"), selection: $mode) {
      ForEach(PaymentMode.allCases, id: \.self) { Text($0.title).tag($0) }
    }
    Button { push(.reportSettings) } label: {
      Label(model.period.title, systemImage: "calendar")
    }.buttonStyle(.bordered)
    if view != .bookings || mode.usesGross {
      Menu {
        if mode.usesGross { Toggle(L10n.text("Gross"), isOn: $gross) }
        if view == .chart || view == .matrix {
          Picker(L10n.text("Grouping"), selection: $grouping) {
            ForEach(PaymentGrouping.allCases) { Text(L10n.legacyText($0.rawValue)).tag($0) }
          }
        }
        if view == .chart && grouping != .year {
          Toggle(L10n.text("Cumulative by Year"), isOn: $cumulative)
        }
        if view == .matrix {
          Toggle(L10n.text("Group Inactive Assets"), isOn: $consolidateRetired)
        }
      } label: {
        Image(systemName: "slider.horizontal.3")
          .frame(minWidth: 44, minHeight: 44)
      }.accessibilityLabel(L10n.text("More actions for %@", L10n.text("Payments")))
    }
  }

  private func makeMatrix(_ report: PaymentReport, from: String, to: String) -> PaymentMatrix {
    let document = model.document
    let retired = view == .matrix && consolidateRetired
      ? Set(document.securities.filter { $0.retired == true }.map(\.id) +
            document.accounts.filter { $0.retired == true }.map(\.id)) : []
    return PaymentMatrix(report.entries.map {
      PaymentSample(vehicleId: $0.vehicleId, date: $0.date, amount: $0.amount, transactionId: $0.transactionId)
    }, from: from, to: to, grouping: view == .calendar ? .month : grouping,
       names: ledgerNames(document), retired: retired, hidden: visibility.hiddenSecurityIDs(in: document))
  }

  @ViewBuilder private func results(_ report: PaymentReport, matrix: PaymentMatrix) -> some View {
    if matrix.totals.isEmpty {
      PhoneEmpty(title: L10n.text("No Payments in This Period"), symbol: "banknote")
    } else {
      switch view {
      case .chart:
        PhoneSection(mode.title) {
          PhoneCard {
            PhoneRow(title: L10n.text("Total"), value: matrix.total.formatted(report.currency))
            PaymentsChart(matrix: matrix, grouping: grouping, currency: report.currency,
              cumulative: cumulative && grouping != .year).padding(14)
          }
        }
      case .matrix:
        PhoneRow(title: L10n.text("Total"), value: matrix.total.formatted(report.currency))
        PhoneCSVExport(title: L10n.text("Export CSV"), filename: "Cockpit-Payments.csv") {
          matrix.csv(report.currency)
        }
        ForEach(matrix.rows) { row in
          PhoneSection(row.displayName) {
            PhoneCard {
              ForEach(matrix.periods.filter { row.cells[$0.id] != nil }) { period in
                PhoneRow(title: period.label, value: row.cells[period.id]?.formatted(report.currency))
              }
              PhoneRow(title: L10n.text("Total"), value: row.total.formatted(report.currency))
            }
          }
        }
      case .calendar:
        let calendar = WorkbenchFormat.calendar
        let years = Set(matrix.periods.map { calendar.component(.year, from: $0.start) }).sorted(by: >)
        let selected = year.flatMap { years.contains($0) ? $0 : nil } ?? years.first
        if let selected {
          PhoneCard {
            Picker(L10n.text("Year"), selection: Binding(get: { selected }, set: { year = $0 })) {
              ForEach(years, id: \.self) { Text(String($0)).tag($0) }
            }.padding(13)
            ForEach(matrix.periods.filter { calendar.component(.year, from: $0.start) == selected }) { period in
              PhoneRow(title: period.label, value: (matrix.totals[period.id] ?? .zero).formatted(report.currency))
            }
          }
        }
      case .bookings:
        PhoneSection(L10n.text("Related Transactions")) {
          PhoneBookingRows(rows: model.document.transactions.filter { matrix.transactionIds.contains($0.id) }
            .sorted { $0.date > $1.date }, push: push)
        }
      }
    }
  }
}

struct PhoneCurrencies: View {
  @EnvironmentObject private var model: PhoneModel
  @State private var amount = "100"
  @State private var pair: CurrencyPair?
  @State private var window: CurrencyHistoryWindow = .year
  @State private var converter = false
  @State private var index: [CurrencyRateSeries]?
  @State private var from = ""
  @State private var to = ""
  @State private var date = Date()

  var body: some View {
    let rates = model.document.exchangeRates ?? []
    let series = model.isPreview ? CurrencyRateSeries.index(rates) : index
    let base = model.document.baseCurrency
    PhoneAction(title: L10n.text("Update ECB rates"), symbol: "arrow.clockwise") {
      model.updateExchangeRates()
    }.disabled(model.updating)
    if model.updating { ProgressView(L10n.text("Loading ECB rates")) }
    Picker(L10n.text("Currency view"), selection: $converter) {
      Text(L10n.text("Exchange Rates")).tag(false)
      Text(L10n.text("Converter")).tag(true)
    }.pickerStyle(.segmented).labelsHidden()
    Group {
      if let series {
        let preferred = CurrencyRateSeries.preferred(in: series, base: base)
        let selected = series.first { $0.id == pair } ?? series.first { $0.id == preferred }
        if converter {
          conversion(base: base, quote: selected?.id.quote ?? base,
            currencies: Set(series.flatMap { [$0.id.base, $0.id.quote] } + [base]).sorted())
        } else if let selected {
          history(selected, series: series)
        } else {
          PhoneEmpty(title: L10n.text("No saved exchange rates"), symbol: "dollarsign.arrow.circlepath",
            detail: L10n.text("Load historical reference rates from the European Central Bank."))
        }
      } else {
        ProgressView(L10n.text("Loading currency pairs")).frame(maxWidth: .infinity)
      }
    }.task(id: rates) {
      guard !model.isPreview else { return }
      let value = await Task.detached(priority: .userInitiated) { CurrencyRateSeries.index(rates) }.value
      guard !Task.isCancelled else { return }
      index = value
    }
  }

  private func history(_ selected: CurrencyRateSeries, series: [CurrencyRateSeries]) -> some View {
    let rows = selected.rows(in: window)
    return PhoneCard {
      Picker(L10n.text("Currency pair"), selection: Binding(get: { selected.id }, set: { pair = $0 })) {
        ForEach(series) { Text($0.id.label).tag($0.id) }
      }.padding(13)
      Picker(L10n.text("Quote period"), selection: $window) {
        ForEach(CurrencyHistoryWindow.allCases) { Text($0.title).tag($0) }
      }.padding(13)
      CurrencyHistoryChart(rows: rows, pair: selected.id)
        .id(selected.id).id(window).padding(14)
      PhoneCSVExport(title: L10n.text("Period as CSV …"),
        filename: "Exchange-Rates-\(selected.id.base)-\(selected.id.quote).csv") {
        selected.csv(rows)
      }.disabled(rows.isEmpty).padding(13)
      DisclosureGroup(L10n.text("Exchange Rates")) {
        LazyVStack {
          ForEach(Array(rows.reversed())) { row in
            PhoneRow(title: WorkbenchFormat.dayLabel(row.id),
              value: formattedReferenceRate(row.rate), sensitive: false)
          }
        }
      }.padding(13)
    }
  }

  private func conversion(base: String, quote: String, currencies: [String]) -> some View {
    let source = currencies.contains(from) ? from : base
    let target = currencies.contains(to) ? to : quote
    return PhoneCard {
      Picker(L10n.text("Base Currency"), selection: Binding(get: { source }, set: { from = $0 })) {
        ForEach(currencies, id: \.self) { Text($0).tag($0) }
      }.padding(13)
      Picker(L10n.text("Target currency"), selection: Binding(get: { target }, set: { to = $0 })) {
        ForEach(currencies, id: \.self) { Text($0).tag($0) }
      }.padding(13)
      DatePicker(L10n.text("Date"), selection: $date, displayedComponents: .date).padding(13)
      FinancialContent(minHeight: 70) {
        PhoneField(label: L10n.text("Amount"), value: $amount, decimal: true).padding(13)
        PhoneRow(title: target, value: convert(source, target))
      }
    }
  }

  private func convert(_ source: String, _ target: String) -> String {
    guard let normalized = try? CurrencyConversionInput.amount(amount),
      let fx = try? PortfolioFX(model.document),
      let converted = try? fx.convert(normalized, from: source, to: target, date: WorkbenchFormat.iso(date))
    else { return "—" }
    return WorkbenchFormat.money(converted, target)
  }
}

private struct PhoneCSVExport: View {
  @EnvironmentObject private var model: PhoneModel
  let title: String
  let filename: String
  let contents: () -> String
  @State private var document: PhoneExport?
  @State private var presenting = false

  var body: some View {
    PhoneAction(title: title, symbol: "square.and.arrow.up", prominent: false) {
      document = PhoneExport(Data(contents().utf8))
      presenting = true
    }.fileExporter(isPresented: $presenting, document: document,
      contentType: .commaSeparatedText, defaultFilename: filename) {
        if case .failure(let error) = $0 { model.error = error.localizedDescription }
        document = nil
      }
  }
}
