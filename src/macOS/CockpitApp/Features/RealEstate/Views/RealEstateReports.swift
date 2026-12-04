import AppCharts
import AppContracts
import AppPresentation
import DesignSystem
import Foundation
import PortfolioCore
import SwiftUI

func estateMoney(_ value: Decimal?, _ currency: String) -> String {
  value.map { $0.formatted(.currency(code: currency).locale(WorkbenchFormat.locale)) } ?? "—"
}

struct EstateHoldingMetrics: View {
  let totals: RealEstateSummary?
  let currency: String
  let day: String
  let loading: Bool
  let showsConstructionDebt: Bool

  var body: some View {
    let outstanding = ("Debt in holdings", totals?.debt, "Confirmed balances", "building.columns")
    let construction = ("Construction debt", totals?.constructionDebt, "Confirmed before handover", "hammer")
    let value = ("Property value", totals?.value, "Held properties", "house")
    let equity = ("Property equity", totals?.equity, "Market value less outstanding debt", "chart.line.uptrend.xyaxis")
    let cash = ("Cash flow from holdings", totals?.cashFlow,
      L10n.text("Recorded · %@", estateMonthLabel(day)), "wallet.bifold")
    ViewThatFits(in: .horizontal) {
      HStack {
        card(value)
        card(outstanding)
        if showsConstructionDebt { card(construction) }
        card(equity)
        card(cash)
      }
      VStack {
        HStack {
          card(value)
          card(equity)
          card(cash)
        }
        HStack {
          card(outstanding)
          if showsConstructionDebt { card(construction) }
        }
      }
    }
    if let totals, totals.equity == nil {
      Label(L10n.text("One or more property values, loan balances or FX rates are missing."),
        systemImage: "exclamationmark.triangle").foregroundStyle(.secondary)
    }
  }

  private func card(_ item: (String, Decimal?, String, String)) -> some View {
    MetricCard(title: L10n.text(item.0), value: estateMoney(item.1, currency),
      detail: L10n.text(item.2), symbol: item.3, isLoading: loading)
      .frame(minWidth: 155)
  }
}

struct EstateReportError: View {
  let message: String
  @Environment(\.hidesFinancialValues) private var hidden

  var body: some View {
    if hidden {
      Label(L10n.text("Could not calculate report"), systemImage: "exclamationmark.triangle")
        .foregroundStyle(.secondary)
    } else {
      DataWarnings(title: L10n.text("Could not calculate report"), messages: [message])
    }
  }
}

private struct EstateProjectionLoadingPreviewKey: EnvironmentKey {
  static let defaultValue = false
}

extension EnvironmentValues {
  package var previewsEstateProjectionLoading: Bool {
    get { self[EstateProjectionLoadingPreviewKey.self] }
    set { self[EstateProjectionLoadingPreviewKey.self] = newValue }
  }
}

struct EstateCalculatedReport<Key: Hashable & Sendable, Value: Sendable, Content: View>: View {
  let key: Key
  let document: DocumentStamp
  let interval: StaticString
  var enabled = true
  let calculate: @Sendable () throws -> Value
  @ViewBuilder let content: (EstateReportPhase<Value>) -> Content
  @StateObject private var loader = EstateReportLoader<Key, Value>()

  var body: some View {
    content(enabled ? loader.phase(for: key) : .loading)
      .task(id: enabled ? key : nil) {
        guard enabled else { return }
        await loader.load(key, document: document, interval: interval, calculate: calculate)
      }
  }
}

package struct EstateCombinedOverview: View {
  let document: PortfolioDocument
  let day: String
  let revision: Int64
  let openProperties: () -> Void
  let openPortfolio: () -> Void
  let openGap: (CombinedWealth.Gap) -> Void
  let openAllocation: () -> Void

  @State private var result: (ValuationRequest, CombinedWealthReport?)?
  @State private var historyResult: (HistoryRequest, CombinedWealthReport.History?)?
  @State private var classificationResult: (ClassificationRequest, TaxonomyAllocation?)?
  @State private var period: ReportPeriod = .year
  @State private var dates: ClosedRange<Date>?
  @State private var taxonomyID: String?
  @State private var trend = Trend.net
  @Environment(\.previewsReportLoading) private var previewsLoading

  private enum Trend: String, CaseIterable {
    case net, components

    var title: String {
      switch self {
      case .net: L10n.text("Net worth")
      case .components: L10n.text("By asset type")
      }
    }
  }

  package init(document: PortfolioDocument, day: String, revision: Int64,
    openProperties: @escaping () -> Void, openPortfolio: @escaping () -> Void,
    openGap: @escaping (CombinedWealth.Gap) -> Void, openAllocation: @escaping () -> Void,
    startsWithComponents: Bool = false
  ) {
    self.document = document
    self.day = day
    self.revision = revision
    self.openProperties = openProperties
    self.openPortfolio = openPortfolio
    self.openGap = openGap
    self.openAllocation = openAllocation
    _taxonomyID = State(initialValue: document.taxonomies.count == 1 ? document.taxonomies.first?.id : nil)
    _trend = State(initialValue: startsWithComponents ? .components : .net)
  }

  private var request: Request {
    if period == .custom, let dates {
      return Request(through: WorkbenchFormat.iso(dates.upperBound), from: WorkbenchFormat.iso(dates.lowerBound),
        revision: revision, taxonomy: taxonomyID)
    }
    let from = WorkbenchFormat.day(day).flatMap { period.startDate(ending: $0) }.map { WorkbenchFormat.iso($0) }
    return Request(through: day, from: from, revision: revision, taxonomy: taxonomyID)
  }

  private var currency: String { document.baseCurrency }

  package var body: some View {
    let request = request
    let current = previewsLoading ? nil : result.flatMap { $0.0 == request.valuation ? $0 : nil }
    let snapshot = current?.1
    let through = request.through
    let loadedHistory = historyResult.flatMap { $0.0 == request.history ? $0 : nil }
    let loadedClassification = classificationResult.flatMap { $0.0 == request.classification ? $0 : nil }
    VStack(alignment: .leading, spacing: WorkbenchStyle.pageSpacing) {
      PageTitle(title: L10n.text("Combined overview"), subtitle: WorkbenchFormat.dayLabel(through) + " · " + currency) {
        Button(L10n.text("Open securities and accounts"), systemImage: "chart.line.uptrend.xyaxis", action: openPortfolio)
        Button(L10n.text("Open real estate"), systemImage: "house", action: openProperties)
          .cockpitProminentButtonStyle()
      }
      wealthMetrics(snapshot?.wealth, loading: current == nil)
      if let snapshot {
        valuationStatus(snapshot.wealth)
        let gaps = snapshot.gaps + (loadedHistory?.1?.gaps ?? []).filter { historical in
          !snapshot.gaps.contains { $0.target == historical.target && $0.kind == historical.kind }
        }
        if !gaps.isEmpty { dataGaps(gaps) }
      } else if current != nil {
        Label(L10n.text("The portfolio valuation is unavailable."), systemImage: "exclamationmark.triangle")
          .foregroundStyle(.secondary)
      }
      trendPanel(loadedHistory, request: request, snapshotFailed: current != nil && snapshot == nil)
        .task(id: snapshot.map { _ in request.history }) {
          if let snapshot { await loadHistory(request.history, snapshot: snapshot) }
        }
      WorkbenchColumns(minimumPrimaryWidth: 414, secondaryWidth: 336) {
        composition(snapshot?.wealth, allocation: loadedClassification?.1,
          loading: current == nil || (snapshot != nil && request.classification != nil && loadedClassification == nil))
          .task(id: snapshot.flatMap { _ in request.classification }) {
            if let snapshot, let classification = request.classification {
              await loadClassification(classification, snapshot: snapshot)
            }
          }
        ownership(snapshot?.wealth, day: through, loading: current == nil)
      }
    }
    .task(id: request.valuation) { await loadValuation(request.valuation) }
  }

  private func trendPanel(_ loaded: (HistoryRequest, CombinedWealthReport.History?)?,
    request: Request, snapshotFailed: Bool
  ) -> some View {
    let failed = snapshotFailed || (loaded != nil && loaded?.1 == nil)
    let showsComponents = trend == .components
    let height = showsComponents ? CombinedWealthTrendChart.componentHeight * 2 : CombinedWealthTrendChart.netHeight
    return Panel {
      VStack(alignment: .leading, spacing: 10) {
        ChartPanelHeader {
          PanelTitle(L10n.text("Wealth trend"), dateRange(request))
        } controls: {
          trendControls
        }
        FinancialContent(minHeight: height) {
          if failed {
            ContentUnavailableView(L10n.text("Wealth history is unavailable."), systemImage: "exclamationmark.triangle")
              .frame(minHeight: height)
          } else if let history = loaded?.1 {
            CombinedWealthTrendChart(history: history.points, showsComponents: showsComponents,
              currency: currency, from: request.from, through: request.through)
          } else if showsComponents {
            ChartLoadingPlaceholder(height: CombinedWealthTrendChart.componentHeight, showsDetails: false)
            ChartLoadingPlaceholder(height: CombinedWealthTrendChart.componentHeight, showsCaption: false)
          } else {
            ChartLoadingPlaceholder(height: CombinedWealthTrendChart.netHeight)
          }
        }
      }
      .padding(WorkbenchStyle.panelInset)
    }
  }

  private func wealthMetrics(_ wealth: CombinedWealth?, loading: Bool) -> some View {
    let metrics: [(String, Decimal?, String, String)] = [
      ("Net worth", wealth?.netWorth, "chart.line.uptrend.xyaxis", "Assets less property debt"),
      ("Gross assets", wealth?.grossAssets, "square.stack.3d.up", "Securities, accounts and property"),
      ("Outstanding debt", wealth?.outstandingDebt, "building.columns", "Includes debt before handover"),
      ("Property equity", wealth?.estate.equity, "house", "Property value less outstanding debt")
    ]
    return ViewThatFits(in: .horizontal) {
      HStack(spacing: 12) {
        ForEach(metrics.indices, id: \.self) { index in
          metric(metrics[index], loading: loading).frame(minWidth: 235)
        }
      }
      VStack(spacing: 12) {
        HStack(spacing: 12) {
          metric(metrics[0], loading: loading).frame(minWidth: 220)
          metric(metrics[1], loading: loading).frame(minWidth: 220)
        }
        HStack(spacing: 12) {
          metric(metrics[2], loading: loading).frame(minWidth: 220)
          metric(metrics[3], loading: loading).frame(minWidth: 220)
        }
      }
      VStack(spacing: 12) {
        ForEach(metrics.indices, id: \.self) { index in metric(metrics[index], loading: loading) }
      }
    }
  }

  private func metric(_ item: (String, Decimal?, String, String), loading: Bool)
    -> some View
  {
    let (title, amount, symbol, detail) = item
    return MetricCard(title: L10n.text(title), value: estateMoney(amount, currency), detail: L10n.text(detail),
      symbol: symbol, isLoading: loading)
  }

  @ViewBuilder private func valuationStatus(_ wealth: CombinedWealth) -> some View {
    if wealth.netWorth == nil {
      let missing = [
        wealth.securities == nil ? L10n.text("Securities valuation") : nil,
        wealth.cash == nil ? L10n.text("Cash valuation") : nil,
        wealth.estate.value == nil ? L10n.text("Property valuation") : nil,
        wealth.estate.debt == nil ? L10n.text("Outstanding debt") : nil
      ].compactMap { $0 }
      Label(L10n.text("Net worth is incomplete. Check %@.", missing.joined(separator: " · ")),
        systemImage: "exclamationmark.triangle").foregroundStyle(.secondary)
    }
  }

  private func dataGaps(_ gaps: [CombinedWealth.Gap]) -> some View {
    reportPanel(L10n.text("Valuation gaps")) {
      ForEach(gaps) { gap in
        let name = gap.name.isEmpty ? L10n.text("Portfolio") : gap.name
        let date = WorkbenchFormat.dayLabel(gap.day)
        let action = gapAction(gap.kind)
        HStack {
          VStack(alignment: .leading, spacing: 2) {
            Text(name).fontWeight(.medium)
            Text(date + " · " + gapReason(gap)).foregroundStyle(.secondary)
          }
          Spacer()
          Button(action) { openGap(gap) }
            .accessibilityLabel([action, name, gap.currencyPair, date].compactMap { $0 }.joined(separator: ", "))
        }
      }
    }
  }

  private func gapAction(_ kind: CombinedWealth.Gap.Kind) -> String {
    switch kind {
    case .quote: L10n.text("Review security quote")
    case .exchangeRate: L10n.text("Review exchange rate")
    case .appraisal: L10n.text("Review property valuation")
    case .balance: L10n.text("Review loan balance")
    case .unavailable: L10n.text("Review valuation")
    }
  }

  private func gapReason(_ gap: CombinedWealth.Gap) -> String {
    switch gap.kind {
    case .quote: L10n.text("Missing security quote")
    case .exchangeRate: L10n.text("Missing exchange rate %@", gap.currencyPair ?? "")
    case .appraisal: L10n.text("Missing property valuation")
    case .balance: L10n.text("Missing or unverified loan balance")
    case .unavailable: L10n.text("Historical valuation data is incomplete")
    }
  }

  private var trendControls: some View {
    let date = WorkbenchFormat.day(day) ?? .now
    return ViewThatFits(in: .horizontal) {
      HStack(spacing: 8) {
        trendPicker
        periodControl(date)
      }
      VStack(alignment: .leading, spacing: 8) {
        trendPicker
        periodControl(date)
      }
    }
  }

  private var trendPicker: some View {
    Picker(L10n.text("Wealth trend"), selection: $trend) {
      ForEach(Trend.allCases, id: \.self) { value in Text(value.title).tag(value) }
    }.labelsHidden().pickerStyle(.segmented).fixedSize()
      .accessibilityIdentifier("estate.overview.trend.mode")
  }

  private func periodControl(_ date: Date) -> some View {
    ChartPeriodControl(period: $period, dates: dates ?? (date...date), applyDates: { dates = $0 }) {
      SelectionFieldLabel(title: $0.title, symbol: "calendar")
    }
  }

  private func dateRange(_ request: Request) -> String {
    request.from.map { WorkbenchFormat.dayLabel($0) + " – " + WorkbenchFormat.dayLabel(request.through) }
      ?? L10n.text("Through %@", WorkbenchFormat.dayLabel(request.through))
  }

  private typealias AssetLine = EstateAssetComposition.Line

  private func composition(_ wealth: CombinedWealth?, allocation: TaxonomyAllocation?, loading: Bool) -> some View {
    reportPanel(L10n.text("Asset composition")) {
      if !document.taxonomies.isEmpty { classificationPicker }
      EstateAssetComposition(lines: wealth.map { compositionItems($0, allocation: allocation) },
        grossAssets: wealth?.grossAssets, currency: currency, loading: loading)
        .id(taxonomyID)
      Button(L10n.text("Open classifications"), systemImage: "chart.pie", action: openAllocation)
      if !loading && wealth != nil && taxonomyID != nil && allocation == nil {
        Text(L10n.text("Classification is unavailable. Showing the default asset composition."))
          .font(.caption).foregroundStyle(.secondary)
      }
    }
  }

  private var classificationPicker: some View {
    let values: [String?] = [nil] + document.taxonomies.map { Optional($0.id) }
    return EstateChoice<String?>(title: L10n.text("Classification"), symbol: "chart.pie", selection: $taxonomyID,
      values: values) { id in
      document.taxonomies.first { $0.id == id }?.name ?? L10n.text("Default composition")
    }
  }

  private func compositionItems(_ wealth: CombinedWealth, allocation: TaxonomyAllocation?) -> [AssetLine] {
    var items: [AssetLine] = []
    if let allocation {
      let values = Dictionary(allocation.items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
      func line(_ node: Classification) -> AssetLine? {
        guard let value = values[node.id] else { return nil }
        return AssetLine(id: "category-" + node.id, name: value.name,
          amount: WorkbenchFormat.decimal(value.actualValue), children: node.children.compactMap(line))
      }
      if let taxonomy = document.taxonomies.first(where: { $0.id == taxonomyID }) {
        items = taxonomy.root.children.compactMap(line)
      } else {
        items = allocation.items.filter { $0.depth == 1 }.map { category in
          AssetLine(id: "category-" + category.id, name: category.name,
            amount: WorkbenchFormat.decimal(category.actualValue))
        }
      }
      let amounts = items.compactMap(\.amount)
      if amounts.count == items.count,
        let root = WorkbenchFormat.decimal(allocation.items.first(where: { $0.depth == 0 })?.actualValue) {
        let direct = root - amounts.reduce(0, +)
        if direct != 0 { items.append(AssetLine(id: "root", name: L10n.text("Assigned at the root"), amount: direct)) }
      }
      let unassigned = WorkbenchFormat.decimal(allocation.unassignedValue)
      if !allocation.unassignedPositions.isEmpty || unassigned != 0 {
        items.append(AssetLine(id: "unassigned", name: L10n.text("Unassigned assets"), amount: unassigned))
      }
    } else {
      items = [AssetLine(id: "securities", name: L10n.text("Securities"), amount: wealth.securities),
        AssetLine(id: "cash", name: L10n.text("Cash"), amount: wealth.cash)]
    }
    items.append(AssetLine(id: "property", name: L10n.text("Real estate"), amount: wealth.estate.value))
    return items
  }

  private func ownership(_ wealth: CombinedWealth?, day: String, loading: Bool) -> some View {
    reportPanel(L10n.text("Securities, accounts and property"), subtitle: WorkbenchFormat.dayLabel(day)) {
      valueLine("Securities", wealth?.securities, currency, loading: loading)
      valueLine("Cash", wealth?.cash, currency, loading: loading)
      valueLine("Securities and accounts", wealth?.financialAssets, currency, loading: loading)
      Divider()
      valueLine("Property value", wealth?.estate.value, currency, loading: loading)
      valueLine("Outstanding debt", wealth?.estate.debt, currency, loading: loading)
      valueLine("Property equity", wealth?.estate.equity, currency, loading: loading)
      valueLine("Month-to-date property cash flow", wealth?.estate.cashFlow, currency, loading: loading)
      estateValueLine("Properties held", wealth?.propertiesHeld.formatted() ?? "—", loading: loading)
      if let wealth, wealth.estate.constructionDebt != 0 {
        valueLine("Confirmed construction debt", wealth.estate.constructionDebt, currency, loading: loading)
      }
      if let wealth, wealth.propertiesPlanned > 0 {
        LabeledContent(L10n.text("Properties in planning"), value: wealth.propertiesPlanned.formatted())
        Text(L10n.text("Acquired properties enter the holdings overview after activation. Confirmed construction debt is included immediately."))
          .font(.caption).foregroundStyle(.secondary)
      }
    }
  }

  private func loadValuation(_ request: ValuationRequest) async {
    guard result?.0 != request else { return }
    let input = document
    let report = await calculate { try CombinedWealthReport(document: input, day: request.through) }
    if !Task.isCancelled, self.request.valuation == request { result = (request, report) }
  }

  private func loadHistory(_ request: HistoryRequest, snapshot: CombinedWealthReport) async {
    guard historyResult?.0 != request else { return }
    let history = await calculate { try snapshot.history(from: request.from) }
    if !Task.isCancelled, self.request.history == request { historyResult = (request, history) }
  }

  private func loadClassification(_ request: ClassificationRequest, snapshot: CombinedWealthReport) async {
    guard classificationResult?.0 != request else { return }
    let allocation = await calculate { try snapshot.classification(request.id) }
    if !Task.isCancelled, self.request.classification == request { classificationResult = (request, allocation) }
  }

  private func calculate<Value: Sendable>(_ work: @escaping @Sendable () throws -> Value) async -> Value? {
    let worker = Task.detached(priority: .userInitiated) {
      try Task.checkCancellation()
      return try work()
    }
    return try? await withTaskCancellationHandler { try await worker.value } onCancel: { worker.cancel() }
  }

  private struct Request {
    let through: String
    let from: String?
    let revision: Int64
    let taxonomy: String?

    var valuation: ValuationRequest { .init(through: through, revision: revision) }
    var history: HistoryRequest { .init(valuation: valuation, from: from) }
    var classification: ClassificationRequest? { taxonomy.map { .init(valuation: valuation, id: $0) } }
  }

  private struct ValuationRequest: Hashable, Sendable {
    let through: String
    let revision: Int64
  }

  private struct HistoryRequest: Hashable, Sendable {
    let valuation: ValuationRequest
    let from: String?
  }

  private struct ClassificationRequest: Hashable, Sendable {
    let valuation: ValuationRequest
    let id: String
  }
}

