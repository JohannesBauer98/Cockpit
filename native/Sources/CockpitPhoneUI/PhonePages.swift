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
  @Environment(\.hidesFinancialValues) private var hidden
  let push: (PhoneRoute) -> Void
  @State private var showsReturn = false

  var body: some View {
    PhoneControlGroup {
      Button { push(.reportSettings) } label: {
        PhoneCompactLabel(title: model.reportScopeSelection.title(in: model.document), symbol: "scope")
      }.buttonStyle(.plain)
      Spacer(minLength: 0)
      HStack(spacing: 6) {
        Button { push(.marketData) } label: {
          PhoneCompactLabel(title: L10n.text("Data freshness"), symbol: "clock.badge.checkmark", iconOnly: true)
        }.buttonStyle(.plain).accessibilityIdentifier("phone.overview.market-data")
        Button { push(.documents) } label: {
          PhoneCompactLabel(title: L10n.text("Portfolios"), symbol: "folder", iconOnly: true)
        }.buttonStyle(.plain).accessibilityIdentifier("phone.overview.portfolios")
      }
    }
    if let overview = model.overview {
      hero(overview)
      PhoneMetricPair(
        first: PhoneMetric(title: L10n.text("Securities"), value: WorkbenchFormat.money(overview.securitiesValue, overview.baseCurrency)),
        second: PhoneMetric(title: L10n.text("Cash"), value: WorkbenchFormat.money(overview.cashValue, overview.baseCurrency)))
      let visible = visibility.visibleHoldings(overview.holdings, in: model.document)
      let holdings = hidden ? visible.sorted {
        $0.name.localizedStandardCompare($1.name) == .orderedAscending
      } : visible
      PhoneSection(L10n.text("Holdings", key: "report.balances")) {
        if holdings.isEmpty {
          PhoneEmpty(title: L10n.text(overview.holdings.isEmpty ? "No Open Holdings" : "No visible positions"),
            symbol: "chart.bar.xaxis",
            detail: overview.holdings.isEmpty ? L10n.text("Holdings appear after an import or a securities transaction.")
              : L10n.text("Show inactive securities in Settings."))
          if model.document.transactions.isEmpty {
            if model.document.accounts.contains(where: { $0.retired != true }) {
              PhoneAction(title: L10n.text("New transaction"), symbol: "plus", prominent: false) {
                push(.editBooking(nil))
              }
            } else {
              PhoneAction(title: L10n.text("Add account"), symbol: "plus", prominent: false) {
                push(.editEntity(.account, nil))
              }.accessibilityIdentifier("phone.overview.first-account")
            }
          }
        } else {
          PhoneHoldingRows(rows: Array(holdings.prefix(6)), push: push)
          PhoneAction(title: L10n.text("All holdings"), symbol: "list.bullet", prominent: false) {
            push(.holdings)
          }.accessibilityIdentifier("phone.overview.holdings")
        }
      }
      PhoneCard {
        PhoneRow(title: L10n.text("Capital Gain"),
          detail: overview.gainPercent.map { L10n.text("%@ vs. cost basis", WorkbenchFormat.percent($0, signed: true)) }
            ?? L10n.text("Market value minus cost basis"),
          symbol: "chart.line.uptrend.xyaxis",
          value: WorkbenchFormat.money(overview.gain, overview.baseCurrency))
          .accessibilityIdentifier("phone.overview.gain")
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
      let warnings = valuationWarnings(overview)
      if !warnings.isEmpty {
        PhoneMessages(title: L10n.text("Valuation Notes"), messages: warnings, symbol: "exclamationmark.triangle")
      }
      if !model.document.warnings.isEmpty {
        PhoneMessages(title: L10n.text("Import notes"), messages: model.document.warnings, symbol: "exclamationmark.triangle")
      }
    } else {
      PhoneReportState()
    }
  }

  private func hero(_ overview: Overview) -> some View {
    PhoneCard {
      VStack(alignment: .leading, spacing: 8) {
        PhoneControlGroup {
          VStack(alignment: .leading, spacing: 4) {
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
          }.layoutPriority(1)
          Spacer(minLength: 0)
          Button { push(.reportSettings) } label: {
            PhoneCompactLabel(title: model.period.title, symbol: "calendar")
          }.buttonStyle(.plain).accessibilityIdentifier("phone.report.settings")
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
    PhoneControlGroup {
      shortcut(.performance)
      shortcut(.transfer)
    }
    group(L10n.text("Portfolio"), sections: [.accounts, .groups, .watchlists, .plans])
    group(L10n.text("Analysis"), sections: [.dashboards, .allocation, .payments, .trades, .currencies])
    group(L10n.text("Manage"), sections: [.settings])
    PhoneCard {
      link(L10n.text("Switch portfolio"), symbol: "folder", route: .documents)
      Divider().padding(.leading, 54)
      link(L10n.text("Get started"), symbol: "sparkles", route: .onboarding)
    }
  }

  private func shortcut(_ section: AppSection) -> some View {
    Button { push(.section(section)) } label: {
      PhoneCompactLabel(title: section.phoneTitle, symbol: section.icon)
        .frame(maxWidth: .infinity, alignment: .leading)
    }.buttonStyle(.plain).accessibilityIdentifier("phone.section.\(section.rawValue)")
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
  let section: AppSection
  @Binding var tradeFilters: PhoneTradeFilters
  let push: (PhoneRoute) -> Void

  var body: some View {
    switch section {
    case .securities: PhoneSecuritiesDirectory(push: push)
    case .accounts: PhoneLedgerList(push: push)
    case .groups: entities(.group)
    case .watchlists: PhoneWatchlists(push: push)
    case .plans: entities(.plan)
    case .transactions: PhoneBookingList(push: push)
    case .allocation: PhoneAllocation(showsClassifications: $showsClassifications, taxonomy: $selectedTaxonomy, push: push)
    case .trades: PhoneTrades(filters: $tradeFilters, push: push)
    case .payments: PhonePayments(push: push)
    case .currencies: PhoneCurrencies()
    default: EmptyView()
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
  var showsScope = true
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
    if showsScope {
      PhoneSection(L10n.text("Report scope")) {
        PhoneCard {
          Picker(L10n.text("Scope"), selection: $model.reportScopeSelection) {
            Text(L10n.text("Entire Portfolio")).tag(ReportScopeSelection.client)
            ForEach(model.document.accounts) { Text($0.name).tag(ReportScopeSelection.account($0.id)) }
            ForEach(model.document.portfolios) { Text($0.name).tag(ReportScopeSelection.portfolio($0.id)) }
            ForEach(model.document.portfolioGroups ?? []) { Text($0.name).tag(ReportScopeSelection.group($0.id)) }
          }.padding(13).accessibilityIdentifier("phone.report.scope")
          costBasis
        }
      }
      PhoneAction(title: L10n.text("Recalculate"), symbol: "arrow.clockwise", prominent: false) {
        model.refresh()
      }.disabled(model.reporting).accessibilityIdentifier("phone.report.recalculate")
    } else {
      PhoneCard { costBasis }
    }
  }

  private var costBasis: some View {
    Picker(L10n.text("Cost basis"), selection: $model.costMethod) {
      Text("FIFO").tag("fifo")
      Text(L10n.text("Moving average")).tag("movingAverage")
    }.padding(13)
  }
}

struct PhonePerformance: View {
  @EnvironmentObject private var model: PhoneModel
  @Binding var selection: String
  let push: (PhoneRoute) -> Void
  var body: some View {
    Button { push(.reportSettings) } label: {
      PhoneCompactLabel(title: model.period.title, symbol: "calendar")
    }.buttonStyle(.plain)
    if let overview = model.overview {
      PhoneMetricPair(first: PhoneMetric(title: L10n.text("Time-weighted return"), value: WorkbenchFormat.percent(overview.twr, signed: true)),
        second: PhoneMetric(title: "IRR", value: WorkbenchFormat.percent(overview.irr, signed: true)))
      PhoneSection(L10n.text("Return over time")) {
        PhoneCard {
          PhonePerformanceProfile(selection: $selection, overview: overview,
            openProfiles: { push(.chartProfiles(.performance)) }).padding(12)
        }
      }
    } else { PhoneReportState() }
    PhoneCard {
      PhoneRowLink(title: L10n.text("Benchmark"), symbol: "chart.xyaxis.line") {
        push(.benchmark)
      }.accessibilityIdentifier("phone.performance.benchmark")
      Divider().padding(.leading, 54)
      PhoneRowLink(title: L10n.text("Risk and Return"), symbol: "chart.dots.scatter") {
        push(.riskReturn)
      }.accessibilityIdentifier("phone.performance.risk")
    }
    if let overview = model.overview {
      PhoneSection(L10n.text("Risk & Return")) {
        let risk = calculateRisk(overview.timeline)
        PhoneCard {
          PhoneRow(title: L10n.text("Volatility"), value: WorkbenchFormat.percent(risk.annualizedVolatilityPercent))
          PhoneRow(title: L10n.text("Max drawdown"), value: WorkbenchFormat.percent(risk.maxDrawdownPercent))
          PhoneRow(title: L10n.text("Absolute gain"), value: WorkbenchFormat.money(overview.gain, overview.baseCurrency))
        }
      }
      PhoneSection(L10n.text("Analysis")) {
        PhoneCard {
          ForEach(PhonePerformanceBreakdownPage.allCases) { page in
            Button { push(.performanceBreakdown(page)) } label: {
              PhoneRow(title: page.title, symbol: page.icon, next: true)
            }.buttonStyle(.plain).accessibilityIdentifier("phone.performance.\(page.rawValue)")
          }
        }
      }
    }
  }
}

struct PhoneAllocation: View {
  @EnvironmentObject private var model: PhoneModel
  @Binding var showsClassifications: Bool
  @Binding var taxonomy: String
  @State private var currency = ""
  @State private var completed: ClassificationQuery?
  @State private var evaluated: Result<TaxonomyAllocation, Error>?
  @Environment(\.assetVisibility) private var visibility
  @Environment(\.hidesFinancialValues) private var hidden
  let push: (PhoneRoute) -> Void
  private struct ClassificationQuery: Equatable {
    let stamp: DocumentStamp
    let scope: ReportScopeSelection
    let options: OverviewOptions
    let id: String
  }
  var body: some View {
    Button { push(.reportSettings) } label: {
      PhoneCompactLabel(title: model.reportScopeSelection.title(in: model.document), symbol: "scope")
    }.buttonStyle(.plain)
    Picker(L10n.text("View"), selection: $showsClassifications) {
      Text(L10n.text("Market Values")).tag(false)
      Text(L10n.text("Classifications")).tag(true)
    }.pickerStyle(.segmented).labelsHidden()
    if showsClassifications {
      classifications
    } else if let overview = model.overview {
      PhoneMetricPair(first: PhoneMetric(title: L10n.text("Securities"), value: WorkbenchFormat.money(overview.securitiesValue, overview.baseCurrency)),
        second: PhoneMetric(title: L10n.text("Cash"), value: WorkbenchFormat.money(overview.cashValue, overview.baseCurrency)))
      marketDistribution(overview.holdings)
      DataWarnings(title: L10n.text("Valuation Notes"), messages: valuationWarnings(overview))
    } else { PhoneReportState() }
  }

  private var classifications: some View {
    let current = model.document.taxonomies.first { $0.id == taxonomy } ?? model.document.taxonomies.first
    var options = model.options
    options.from = options.date
    let query = current.map { ClassificationQuery(stamp: model.stamp, scope: model.reportScopeSelection,
      options: options, id: $0.id) }
    return PhoneSection(L10n.text("Classifications")) {
      if let current {
        let result = model.isPreview
          ? query.map { key in Result { try Self.evaluateClassification(key, document: model.document) } }
          : completed == query ? evaluated : nil
        PhoneCard {
          Picker(L10n.text("Taxonomy"), selection: Binding(get: { current.id }, set: { taxonomy = $0 })) {
            ForEach(model.document.taxonomies) { Text($0.name).tag($0.id) }
          }.padding(13)
          Button(L10n.text("Edit Classification")) { push(.taxonomyEditor(current.id)) }.padding(13)
          DisclosureGroup(L10n.text("Categories and Assignments")) {
            let names = ledgerNames(model.document)
            let invisible = visibility.hiddenSecurityIDs(in: model.document)
              .union(visibility.hiddenPortfolioIDs(in: model.document))
            ForEach(taxonomyNodes(current.root), id: \.0.id) { category, depth in
              PhoneRow(title: category.name, symbol: "folder").padding(.leading, CGFloat(min(4, depth)) * 8)
              ForEach(category.assignments.filter { !invisible.contains($0.vehicleId) }, id: \.vehicleId) { assignment in
                let percent = WorkbenchFormat.decimal(assignment.weight).map { NSDecimalNumber(decimal: $0).doubleValue / 100 }
                PhoneRow(title: names[assignment.vehicleId] ?? assignment.vehicleId,
                  value: WorkbenchFormat.percent(percent), sensitive: false).padding(.leading, CGFloat(min(5, depth + 1)) * 8)
              }
            }
          }.padding(13)
        }
        if case .success(let allocation) = result {
          ForEach([false, true], id: \.self) { target in
            PhoneSection(L10n.text(target ? "Desired Distribution" : "Current Distribution")) {
              PhoneCard {
                TaxonomyDistributionChart(allocation: allocation, taxonomy: current, isTarget: target).padding(13)
              }
            }
          }
          PhoneCard {
            ForEach(allocation.items) { item in
              DisclosureGroup {
                FinancialContent(minHeight: 48) {
                  PhoneRow(title: L10n.text("Actual Value"), detail: WorkbenchFormat.percent(item.actualPercent),
                    value: WorkbenchFormat.money(item.actualValue, allocation.currency))
                  PhoneRow(title: L10n.text("Target Value"), detail: WorkbenchFormat.percent(item.targetPercent),
                    value: WorkbenchFormat.money(item.targetValue, allocation.currency))
                  let points = TaxonomyDistribution.percentagePointDifference(item)
                  PhoneRow(title: L10n.text("Deviation"), detail: points.map {
                    L10n.text("%@ pp", $0.formatted(.number.precision(.fractionLength(2)).locale(WorkbenchFormat.locale)))
                  }, value: WorkbenchFormat.money(item.difference, allocation.currency))
                  if let difference = WorkbenchFormat.decimal(item.difference), difference != 0 {
                    PhoneRow(title: L10n.text("Adjustment to Target"),
                      detail: L10n.text(difference < 0 ? "Add to target" : "Reduce to target"),
                      value: WorkbenchFormat.money(NSDecimalNumber(decimal: abs(difference)).stringValue, allocation.currency))
                  }
                }
              } label: {
                PhoneRow(title: item.name,
                  detail: hidden ? nil : L10n.text("Target: %@", WorkbenchFormat.percent(item.targetPercent)),
                  value: WorkbenchFormat.percent(item.actualPercent))
              }.padding(.leading, CGFloat(min(4, item.depth)) * 8).padding(.trailing, 13)
            }
          }
          DataWarnings(title: L10n.text("Classification Notes"), messages: allocation.warnings)
        } else if case .failure(let error) = result {
          DataWarnings(title: L10n.text("Could Not Calculate Allocation"), messages: [error.localizedDescription])
        } else {
          ProgressView(L10n.text("Calculating…")).frame(maxWidth: .infinity, minHeight: 80)
        }
        if model.reportScopeSelection == .client {
          PhoneAction(title: L10n.text("Rebalancing"), symbol: "scale.3d", prominent: false) { push(.rebalancing) }
        } else {
          Label(L10n.text("Select the entire portfolio to rebalance it."), systemImage: "info.circle")
            .font(.caption).foregroundStyle(.secondary)
        }
      }
      PhoneAction(title: L10n.text("New Classification"), symbol: "plus", prominent: false) { push(.taxonomyEditor(nil)) }
    }.task(id: query) {
      guard !model.isPreview, let query else { return }
      let document = model.document
      do {
        let allocation = try await calculateReport { try Self.evaluateClassification(query, document: document) }
        guard !Task.isCancelled else { return }
        evaluated = .success(allocation)
      } catch {
        guard !Task.isCancelled else { return }
        evaluated = .failure(error)
      }
      completed = query
    }
  }

  nonisolated private static func evaluateClassification(_ query: ClassificationQuery,
                                                          document: PortfolioDocument) throws -> TaxonomyAllocation {
    let context = try query.scope.prepare(in: document, options: query.options)
    return try calculateTaxonomyAllocation(context.document, taxonomyId: query.id, options: context.options)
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

  @State private var completed: Query?
  @State private var report: Result?
  @State private var reportError: String?

  private struct Query: Equatable, Sendable {
    let stamp: DocumentStamp
    let scope: ReportScopeSelection
    let options: OverviewOptions
    let mode: PaymentMode
    let gross: Bool
  }

  private struct Result: Sendable {
    let payments: PaymentReport
    let from: String
    let to: String
  }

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
    let query = Query(stamp: model.stamp, scope: model.reportScopeSelection, options: model.options,
      mode: mode, gross: gross)
    VStack(alignment: .leading, spacing: 15) {
      PhoneCard {
        ViewThatFits(in: .horizontal) {
          HStack { paymentControls }
          VStack(alignment: .leading) { paymentControls }
        }.padding([.horizontal, .top], 12)
        Picker(L10n.text("Payment View"), selection: $view) {
          ForEach(Presentation.allCases) { Text(L10n.legacyText($0.rawValue)).tag($0) }
        }.pickerStyle(.segmented).labelsHidden().padding(12)
      }
      PhoneDividendRefresh(securityID: nil, push: push)
      if completed != query {
        ProgressView(L10n.text("Calculating Series")).padding(13)
      } else if let report {
        results(report.payments, matrix: makeMatrix(report.payments, from: report.from, to: report.to))
        if !report.payments.warnings.isEmpty {
          PhoneMessages(title: L10n.text("Payment Notes"), messages: report.payments.warnings,
            symbol: "exclamationmark.triangle")
        }
      } else {
        PhoneMessages(title: L10n.text("Could Not Calculate Payments"),
          messages: reportError.map { [$0] } ?? [], symbol: "exclamationmark.triangle")
      }
    }
    .task(id: query) {
      let request = ReportAnalysisRequest(document: model.document, scope: query.scope, options: query.options)
      do {
        let result = try await calculateReport {
          let context = try request.prepare()
          let options = reportOptionsWithStart(context)
          guard let from = options.from else {
            throw ViewInputError(L10n.text("The start of the reporting period is unknown."))
          }
          let payments = try calculatePayments(context.document, options: options, mode: query.mode, gross: query.gross)
          return Result(payments: payments, from: from, to: options.date)
        }
        guard !Task.isCancelled else { return }
        report = result
        reportError = nil
      } catch {
        guard !Task.isCancelled else { return }
        report = nil
        reportError = error.localizedDescription
      }
      completed = query
    }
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
            }.pickerStyle(.menu).padding(13).accessibilityIdentifier("phone.payments.year")
            PaymentCalendarGrid(matrix: matrix,
              months: matrix.periods.filter { calendar.component(.year, from: $0.start) == selected },
              currency: report.currency, minimumCellWidth: 106)
              .padding([.horizontal, .bottom], 13)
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

struct PhoneCSVExportRequest: Identifiable {
  let id = UUID()
  let filename: String
  let document: PhoneExport

  init(filename: String, contents: String) {
    self.filename = filename
    document = PhoneExport(Data(contents.utf8))
  }
}

struct PhoneCSVExport: View {
  let title: String
  let filename: String
  let contents: () -> String
  @State private var request: PhoneCSVExportRequest?

  var body: some View {
    PhoneAction(title: title, symbol: "square.and.arrow.up", prominent: false) {
      request = PhoneCSVExportRequest(filename: filename, contents: contents())
    }.phoneCSVExporter($request)
  }
}

private struct PhoneCSVExporter: ViewModifier {
  @EnvironmentObject private var model: PhoneModel
  @Binding var request: PhoneCSVExportRequest?
  @State private var presenting = false
  @State private var savedFilename: String?

  func body(content: Content) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      content
      if let savedFilename {
        FinancialContent(minHeight: 48) {
          PhoneRow(title: L10n.text("Saved in Files"), detail: savedFilename, symbol: "checkmark.circle")
            .accessibilityIdentifier("phone.csv.saved")
        }
      }
    }
    .fileExporter(isPresented: $presenting, document: request?.document,
      contentTypes: [.commaSeparatedText], defaultFilename: request?.filename, onCompletion: { result in
        request = nil
        switch result {
        case .success(let url): savedFilename = url.lastPathComponent
        case .failure(let error): model.error = error.localizedDescription
        }
      }, onCancellation: { request = nil })
    .onChange(of: request?.id) { _, id in
      if id != nil {
        savedFilename = nil
        presenting = true
      }
    }
  }
}

extension View {
  func phoneCSVExporter(_ request: Binding<PhoneCSVExportRequest?>) -> some View {
    modifier(PhoneCSVExporter(request: request))
  }
}
