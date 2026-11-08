import AppContracts
import AppInterface
import Charts
import DesignSystem
import Foundation
import PortfolioCore
import SwiftUI

package func widgetTitle(_ widget: DashboardWidget) -> String {
  widget.label ?? DashboardWidgetKind(rawValue: widget.type)?.label
    ?? L10n.text("Imported Element")
}

package struct DashboardGroup: Identifiable {
  package var id: Int { first }
  package let first: Int
  package let heading: DashboardWidget?
  package let widgets: [(offset: Int, element: DashboardWidget)]

  package init(
    first: Int, heading: DashboardWidget? = nil, widgets: [(offset: Int, element: DashboardWidget)]
  ) {
    self.first = first
    self.heading = heading
    self.widgets = widgets
  }
}

package func dashboardGroups(_ column: DashboardColumn)
  -> [DashboardGroup]
{
  var result: [DashboardGroup] = []
  var heading: DashboardWidget?
  var offset = 0
  var content: [(offset: Int, element: DashboardWidget)] = []
  for (index, widget) in column.widgets.enumerated() {
    if DashboardWidgetKind(rawValue: widget.type) == .collapsibleSection {
      if heading != nil || !content.isEmpty {
        result.append(
          DashboardGroup(first: offset, heading: heading, widgets: content))
      }
      heading = widget
      offset = index
      content = []
    } else {
      content.append((index, widget))
    }
  }
  if heading != nil || !content.isEmpty {
    result.append(DashboardGroup(first: offset, heading: heading, widgets: content))
  }
  return result
}

package struct DashboardsPage: View {
  @ObservedObject package var model: FeatureModel
  @Environment(\.assetVisibility) private var visibility
  package let onSecurity: (String) -> Void
  @State private var selection = ""
  @State private var editor: EditableItem<Dashboard>?
  @State private var results: [DashboardPosition: DashboardReportResult] = [:]
  @State private var expanded: [String: Bool] = [:]
  @State private var completed: AnalysisKey?
  @State private var failure: String?
  @State private var showingProfiles = false

  private var dashboard: Dashboard? {
    model.document.dashboards.first { $0.id == selection } ?? model.document.dashboards.first
  }

  private var key: AnalysisKey {
    AnalysisKey(model, selection: "\(dashboard?.id ?? "")/\(visibility.includes(retired: true))")
  }
  private var pending: Bool { completed != key }

  package var body: some View {
    if let editor {
      DashboardEditor(row: editor.row, model: model, onClose: { self.editor = nil }) { id in
        selection = id
        expanded = [:]
      }
      .id(editor.id)
    } else {
      ScrollView {
        VStack(alignment: .leading, spacing: WorkbenchStyle.pageSpacing) { dashboardPage }
      }
      .task(id: key) { await load() }
      .sheet(isPresented: $showingProfiles) {
        ChartProfilesSheet(model: model, initialSet: .assets, initialProfileId: nil, onSave: { _ in })
      }
    }
  }

  @ViewBuilder private var dashboardPage: some View {
    if let dashboard {
      ContextPageTitle(
        title: dashboard.name, subtitle: "Dashboards", switchLabel: L10n.text("Switch dashboard")
      ) {
        ForEach(model.document.dashboards) { item in
          Button {
            selection = item.id
            expanded = [:]
          } label: {
            if item.id == dashboard.id { Label(item.name, systemImage: "checkmark") }
            else { Text(item.name) }
          }
        }
        Divider()
        Button { editor = EditableItem(row: nil) } label: {
          Label(L10n.text("Add Dashboard"), systemImage: "plus")
        }
      } options: {
        MoreActionsMenu(L10n.text("More actions for %@", dashboard.name)) {
          Button { editor = EditableItem(row: dashboard) } label: {
            Label(L10n.text("Edit Dashboard"), systemImage: "pencil")
          }
          Button { showingProfiles = true } label: {
            Label(L10n.text("Chart Profiles"), systemImage: "slider.horizontal.3")
          }
        }
      } actions: { ReportScopePicker(model: model) }
      if !pending, let failure {
        DataWarnings(
          title: L10n.text("Could Not Calculate Dashboard"), messages: [failure])
      }
      if dashboard.columns.allSatisfy({ $0.widgets.isEmpty }) {
        Panel {
          EmptyPanel(
            L10n.text("This Dashboard Is Empty"),
            L10n.text("Add elements to view metrics and charts."),
            symbol: "rectangle.3.group")
        }
      } else {
        dashboardLayout(dashboard)
      }
    } else {
      PageTitle(title: "Dashboards", subtitle: L10n.text("Custom views for metrics and charts.")) {
        MoreActionsMenu(L10n.text("More actions for %@", "Dashboards")) {
          Button { showingProfiles = true } label: {
            Label(L10n.text("Chart Profiles"), systemImage: "slider.horizontal.3")
          }
        }
        Button { editor = EditableItem(row: nil) } label: {
          Label(L10n.text("Add Dashboard"), systemImage: "plus")
        }.buttonStyle(.borderedProminent)
      }
      Panel {
        EmptyPanel(
          L10n.text("No Dashboards"),
          L10n.text(
            "Create a dashboard or import a view from Portfolio Performance."),
          symbol: "rectangle.3.group")
      }
    }
  }

  private func dashboardLayout(_ dashboard: Dashboard) -> some View {
    ViewThatFits(in: .horizontal) {
      HStack(alignment: .top, spacing: 12) {
        ForEach(Array(dashboard.columns.enumerated()), id: \.offset) { index, column in
          dashboardColumn(column, index: index).frame(minWidth: 225, maxWidth: .infinity)
            .layoutPriority(Double(column.weight))
        }
      }
      VStack(alignment: .leading, spacing: 12) {
        ForEach(Array(dashboard.columns.enumerated()), id: \.offset) { index, column in
          dashboardColumn(column, index: index)
        }
      }
    }
  }

  private func dashboardColumn(_ column: DashboardColumn, index: Int) -> some View {
    VStack(alignment: .leading, spacing: 9) {
      ForEach(dashboardGroups(column)) { group in
        if let heading = group.heading {
          let title = widgetTitle(heading)
          let initial = heading.configuration["COLLAPSED"]?.lowercased() != "true"
          DisclosureGroup(
            isExpanded: Binding(get: { expanded[title] ?? initial }, set: { expanded[title] = $0 })
          ) {
            VStack(alignment: .leading, spacing: 9) {
              ForEach(group.widgets, id: \.offset) { position, widget in
                render(widget, position: DashboardPosition(column: index, widget: position))
              }
            }.padding(.top, 8)
          } label: {
            Text(title).font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
          }
        } else {
          ForEach(group.widgets, id: \.offset) { position, widget in
            render(widget, position: DashboardPosition(column: index, widget: position))
          }
        }
      }
    }
  }

  @ViewBuilder private func render(_ widget: DashboardWidget, position: DashboardPosition)
    -> some View
  {
    switch DashboardWidgetKind(rawValue: widget.type) {
    case .heading:
      Text(widgetTitle(widget)).font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
    case .description:
      FinancialValue(widget.label ?? "").font(.subheadline).textSelection(.enabled)
    case .spacer:
      Color.clear.frame(
        height: CGFloat(min(300, max(0, Int(widget.configuration["HEIGHT"] ?? "") ?? 20)))
      )
      .accessibilityHidden(true)
    case .currentDate:
      Panel {
        Text(
          widgetTitle(widget) + " "
            + Date.now.formatted(
              .dateTime.day().month(.wide).year().locale(AppLanguage.current.locale))
        )
        .font(.headline).padding(13)
      }
    case let kind?:
      Panel {
        VStack(alignment: .leading, spacing: 8) {
          PanelTitle(widgetTitle(widget))
          if kind.needsPeriod,
            let interval = interval(
              for: widget, dashboard: dashboard, date: model.valuationDate)
          {
            Text(
              "\(WorkbenchFormat.dayLabel(interval.start)) – \(WorkbenchFormat.dayLabel(interval.end))"
            )
            .font(.caption2).foregroundStyle(.secondary)
          }
          if pending {
            ProgressView().controlSize(.small).accessibilityLabel(L10n.text("Calculating"))
          } else if let result = results[position] {
            DashboardReportView(
              report: result.report, kind: kind, configuration: widget.configuration,
              currency: model.document.baseCurrency, onSecurity: onSecurity)
            DataWarnings(title: L10n.text("Valuation Notes"), messages: result.warnings)
          }
        }.padding(13)
      }
    case nil:
      Panel {
        VStack(alignment: .leading, spacing: 8) {
          PanelTitle(widgetTitle(widget))
          unsupportedDashboardWidget(widget)
        }.padding(13)
      }
    }
  }

  @MainActor private func load() async {
    guard let dashboard else {
      results = [:]
      return
    }
    let key = key
    failure = nil
    do {
      results = try await dashboardReports(for: dashboard, model: model, visibility: visibility)
    } catch {
      guard !Task.isCancelled else { return }
      results = [:]
      failure = error.localizedDescription
    }
    if !Task.isCancelled { completed = key }
  }

  package init(model: FeatureModel, onSecurity: @escaping (String) -> Void) {
    self.model = model
    self.onSecurity = onSecurity
  }
}

package func unsupportedDashboardWidget(_ widget: DashboardWidget) -> some View {
  Text(
    L10n.text(
      "This Portfolio Performance element is not yet available here. Its XML configuration is preserved."
    )
  )
  .font(.caption).foregroundStyle(.secondary).help(widget.type)
}

@MainActor
package func dashboardReports(
  for dashboard: Dashboard, model: FeatureModel, visibility: AssetVisibility
) async throws -> [DashboardPosition: DashboardReportResult] {
  let date = model.valuationDate
  let document = model.document
  let hiddenSecurities = visibility.hiddenSecurityIDs(in: document)
  let hiddenPortfolios = visibility.hiddenPortfolioIDs(in: document)
  let scope = model.reportScopeSelection
  let costMethod = model.costMethod
  return try await calculateReport {
    let reportScope = try scope.resolve(in: document)
    let filtered = try materializePortfolioReport(document, scope: reportScope)
    var cache = DashboardReportCache(
      document: filtered, costMethod: costMethod, original: document, reportScope: reportScope,
      hiddenSecurities: hiddenSecurities, hiddenPortfolios: hiddenPortfolios)
    var values: [DashboardPosition: DashboardReportResult] = [:]
    for (column, group) in dashboard.columns.enumerated() {
      for (position, widget) in group.widgets.enumerated() {
        try Task.checkCancellation()
        guard let kind = DashboardWidgetKind(rawValue: widget.type),
          ![.heading, .description, .spacer, .currentDate, .collapsibleSection].contains(kind)
        else { continue }
        let position = DashboardPosition(column: column, widget: position)
        guard let selected = interval(for: widget, dashboard: dashboard, date: date)
        else {
          values[position] = DashboardReportResult(
            report: .unavailable(
              L10n.text("The imported period could not be evaluated.")))
          continue
        }
        values[position] = cache.evaluate(widget, kind: kind, interval: selected)
      }
    }
    return values
  }
}

package func interval(for widget: DashboardWidget, dashboard: Dashboard?, date: Date)
  -> DashboardInterval?
{
  let code =
    widget.configuration["REPORTING_PERIOD"] ?? dashboard?.configuration["REPORTING_PERIOD"]
    ?? "L1Y0"
  guard let kind = DashboardWidgetKind(rawValue: widget.type) else { return nil }
  if kind == .earnings {
    let year = WorkbenchFormat.calendar.component(.year, from: date)
    return DashboardInterval(start: "\(year - 1)-12-31", end: "\(year)-12-31")
  }
  if kind == .holdingsChart || kind == .latestPrice || kind == .website || kind == .dividendEvents
    || kind == .limitExceeded || kind == .followUp
  {
    let day = WorkbenchFormat.iso(date)
    return DashboardInterval(start: day, end: day)
  }
  if kind.isEarningsChart {
    let year = WorkbenchFormat.calendar.component(.year, from: date)
    let first =
      widget.configuration["START_YEAR"].flatMap(Int.init)
      ?? (year - (kind == .yearlyEarnings ? 10 : 4))
    guard (1900...year).contains(first) else { return nil }
    return DashboardInterval(start: "\(first - 1)-12-31", end: WorkbenchFormat.iso(date))
  }
  guard let interval = DashboardInterval.parse(code, relativeTo: date) else {
    return nil
  }
  return kind.needsCompleteMonths
    ? interval.completeMonths() : interval
}

package struct DashboardReportView: View {
  package let report: DashboardReport
  package let kind: DashboardWidgetKind
  package let configuration: [String: String]
  package let currency: String
  package var compact = false
  package let onSecurity: (String) -> Void

  package var body: some View {
    switch report {
    case .number, .earnings, .chart, .website:
      reportContent
    case .rows where ![.topContributors, .topContributorsReturn, .limitExceeded].contains(kind):
      reportContent
    default:
      FinancialContent { reportContent }
    }
  }

  @ViewBuilder private var reportContent: some View {
    switch report {
    case .number(let value):
      FinancialValue(formatDashboardNumber(value)).font(.title2.weight(.semibold))
        .monospacedDigit()
      if let detail = value.detail {
        FinancialValue(detail).font(.caption).foregroundStyle(.secondary)
      }
    case .rows(let rows):
      if rows.isEmpty {
        Text(L10n.text("No entries in the period.")).font(.caption).foregroundStyle(.secondary)
      }
      ForEach(Array(rows.prefix(compact ? 3 : rows.count).enumerated()), id: \.offset) { _, row in
        HStack(alignment: .firstTextBaseline, spacing: 7) {
          if let id = row.securityId {
            Button(row.title) { onSecurity(id) }.buttonStyle(.link).lineLimit(2)
              .accessibilityHint(L10n.text("Opens the security details"))
          } else {
            Text(row.title).lineLimit(2).help(row.title)
          }
          Spacer()
          FinancialValue(formatDashboardNumber(row.value)).monospacedDigit()
            .lineLimit(1)
        }.font(.subheadline).accessibilityElement(children: .combine)
        if let detail = row.value.detail {
          FinancialValue(detail).font(.caption2).foregroundStyle(.secondary)
        }
      }
    case .chart(let value, let isReturn):
      let height = dashboardChartHeight(configuration["HEIGHT"])
      DashboardSeriesChart(
        output: value, isReturn: isReturn, currency: currency,
        showYAxis: configuration["SHOW_Y_AXIS"]?.lowercased() != "false",
        height: compact ? 55 + height / 3 : height,
        showsMonetaryTrend: kind == .assetChart)
    case .heatmap(let points, let style):
      if points.isEmpty {
        Text(L10n.text("No data to value in this period.")).font(.caption).foregroundStyle(
          .secondary)
      } else {
        let peak = points.map { abs($0.value) }.filter(\.isFinite).max() ?? 0
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 83), spacing: 5)], spacing: 5) {
          ForEach(points) { point in
            ChartHeatmapCell(
              title: point.label,
              value: formatDashboardNumber(
                DashboardNumber(value: point.value, style: style)),
              tint: WorkbenchChartStyle.heatmapTint(point.value, scale: peak),
              caption: point.label)
          }
        }
      }
    case .yearlyHeatmap(let matrix):
      DashboardYearlyHeatmapView(matrix: matrix)
    case .monthlyHeatmap(let matrix):
      DashboardMonthlyHeatmapView(matrix: matrix)
    case .investmentHeatmap(let rows, let currency, let showAverage):
      DashboardInvestmentHeatmapView(rows: rows, currency: currency, showAverage: showAverage)
    case .allocation(let value, let kind):
      DashboardAllocationChart(value: value, kind: kind)
    case .pie(let slices, let currency):
      let chart = slices.enumerated().compactMap { index, slice -> AllocationRingChart.Slice? in
        guard slice.value > 0, let amount = WorkbenchFormat.decimal(String(slice.value)) else {
          return nil
        }
        return AllocationRingChart.Slice(
          id: slice.id, title: slice.name, amount: amount,
          color: WorkbenchChartStyle.seriesColor(at: index))
      }
      if chart.isEmpty {
        Text(L10n.text("No positive positions on the valuation date.")).font(.caption)
          .foregroundStyle(
            .secondary)
      } else {
        AllocationRingChart(
          slices: chart, currency: currency,
          title: L10n.text("Allocation", key: "allocation.breakdown"))
        dashboardRingLegend(chart, currency: currency)
      }
    case .earnings(let months, let currency, let total, let layout, let currentMonth):
      FinancialValue(total.map { WorkbenchFormat.money($0, currency) } ?? "—").font(.headline)
        .monospacedDigit()
      ForEach(months) { month in
        DashboardEarningsMonthView(
          month: month, currency: currency,
          expanded: layout == "EXPAND_ALL"
            || (layout == "EXPAND_CURRENT_MONTH" && month.month == currentMonth))
      }
    case .website(let url):
      Link(destination: url) {
        Label(L10n.text("Open Website in Browser"), systemImage: "arrow.up.right.square")
      }
    case .unavailable(let reason):
      Text(reason).font(.caption).foregroundStyle(.secondary)
    }
  }

  package init(
    report: DashboardReport, kind: DashboardWidgetKind, configuration: [String: String],
    currency: String, compact: Bool = false, onSecurity: @escaping (String) -> Void
  ) {
    self.report = report
    self.kind = kind
    self.configuration = configuration
    self.currency = currency
    self.compact = compact
    self.onSecurity = onSecurity
  }
}

package struct DashboardEarningsMonthView: View {
  package let month: DashboardEarningsMonth
  package let currency: String
  @State private var expanded: Bool

  package init(month: DashboardEarningsMonth, currency: String, expanded: Bool) {
    self.month = month
    self.currency = currency
    _expanded = State(initialValue: expanded)
  }

  package var body: some View {
    DisclosureGroup(isExpanded: $expanded) {
      if month.hasHiddenRows {
        Text(L10n.text("The monthly total includes hidden assets."))
          .font(.caption).foregroundStyle(.secondary)
      }
      ForEach(Array(month.rows.enumerated()), id: \.offset) { _, row in
        HStack {
          Text(row.title).lineLimit(2)
          Spacer()
          FinancialValue(formatDashboardNumber(row.value)).monospacedDigit()
        }.font(.caption)
      }
    } label: {
      HStack {
        Text(month.month)
        Spacer()
        FinancialValue(month.total.map { WorkbenchFormat.money($0, currency) } ?? "—")
          .monospacedDigit()
      }.font(.subheadline)
    }
  }
}

package func formatDashboardNumber(_ number: DashboardNumber) -> String {
  if case .text(let label) = number.style { return label }
  guard let value = number.value else { return "—" }
  if value.isInfinite { return value < 0 ? "−∞" : "∞" }
  guard value.isFinite else { return "—" }
  switch number.style {
  case .currency(let currency): return WorkbenchFormat.money(value, currency)
  case .percentage: return WorkbenchFormat.percent(value)
  case .ratio:
    return value.formatted(.number.precision(.fractionLength(2)).locale(WorkbenchFormat.locale))
  case .rate:
    return value.formatted(.number.precision(.fractionLength(2...8)).locale(WorkbenchFormat.locale))
  case .days:
    return value.formatted(.number.precision(.fractionLength(0)).locale(WorkbenchFormat.locale))
      + L10n.text(" days")
  case .years:
    return value.formatted(.number.precision(.fractionLength(2)).locale(WorkbenchFormat.locale))
      + L10n.text(" years")
  case .count:
    return value.formatted(.number.precision(.fractionLength(0)).locale(WorkbenchFormat.locale))
  case .quote(let currency):
    return value.formatted(.number.precision(.fractionLength(2...8)).locale(WorkbenchFormat.locale))
      + " " + currency
  case .text(let label): return label
  }
}

@MainActor
private func dashboardRingLegend(
  _ slices: [AllocationRingChart.Slice], currency: String
) -> some View {
  VStack(alignment: .leading, spacing: 5) {
    ForEach(slices.prefix(10)) { slice in
      HStack(spacing: 6) {
        Circle().fill(slice.color).frame(width: 7, height: 7).accessibilityHidden(true)
        Text(slice.title).lineLimit(1).help(slice.title)
        Spacer(minLength: 5)
        Text(slice.money(currency)).monospacedDigit()
      }.font(.caption)
    }
    if slices.count > 10 {
      Text(L10n.text("%@ additional positions in the chart", String(slices.count - 10))).font(
        .caption2
      )
      .foregroundStyle(.secondary)
    }
  }
}

package struct DashboardAllocationChart: View {
  package let value: TaxonomyAllocation
  package let kind: DashboardWidgetKind
  @State private var selection = ChartSelection<String>()

  private var categories: [CategoryAllocation] { value.items.filter { $0.depth == 1 } }

  package var body: some View {
    let categories = categories
    if categories.isEmpty {
      Text(L10n.text("No categories at the first level.")).font(.caption).foregroundStyle(
        .secondary)
    } else if kind == .rebalancingChart {
      comparison(categories)
    } else {
      let slices = categories.enumerated().compactMap { index, row -> AllocationRingChart.Slice? in
        let source = kind == .targetChart ? row.targetValue : row.actualValue
        guard let amount = WorkbenchFormat.decimal(source), amount > 0 else { return nil }
        return AllocationRingChart.Slice(
          id: row.id, title: row.name, amount: amount,
          color: WorkbenchChartStyle.seriesColor(at: index))
      }
      if slices.isEmpty {
        Text(L10n.text("No positive values for the chart.")).font(.caption).foregroundStyle(
          .secondary)
      } else {
        AllocationRingChart(slices: slices, currency: value.currency, title: kind.label)
        dashboardRingLegend(slices, currency: value.currency)
      }
    }
  }

  private func comparison(_ categories: [CategoryAllocation]) -> some View {
    let rows = categories.filter {
      plotted($0.actualValue) != nil || plotted($0.targetValue) != nil
    }
    let selected = rows.first { $0.id == selection.value }
    let names = Dictionary(rows.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
    return VStack(alignment: .leading, spacing: 8) {
      if rows.isEmpty {
        Text(L10n.text("No valued categories for the chart."))
          .font(.caption).foregroundStyle(.secondary)
      } else {
        Chart(rows) { row in
          comparisonBar(row, amount: row.actualValue, title: L10n.text("Actual Value"))
          comparisonBar(row, amount: row.targetValue, title: L10n.text("Target Value"))
        }
        .chartForegroundStyleScale(
          [
            L10n.text("Actual Value"): WorkbenchChartStyle.primary,
            L10n.text("Target Value"): WorkbenchChartStyle.muted,
          ])
          .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { tick in
              AxisGridLine(stroke: StrokeStyle(lineWidth: 0.6, dash: [3, 3]))
              AxisValueLabel {
                if let amount = tick.as(Double.self) {
                  Text(
                    amount, format: .number.notation(.compactName).locale(WorkbenchFormat.locale))
                }
              }
            }
          }
          .chartYAxis {
            AxisMarks(position: .leading) { tick in
              AxisValueLabel {
                if let id = tick.as(String.self), let name = names[id] {
                  Text(name).lineLimit(1).frame(maxWidth: 110, alignment: .trailing)
                }
              }
            }
          }
          .chartPointerSelection($selection, axis: .vertical)
          .frame(height: min(340, max(120, CGFloat(rows.count) * 32)))
          .accessibilityLabel(L10n.text("Comparison of actual and target values"))
        ChartDetailStrip(
          title: selected?.name,
          values: selected.map {
            [
              ChartDetailValue(
                label: L10n.text("Actual Value"),
                value: WorkbenchFormat.money($0.actualValue, value.currency),
                color: WorkbenchChartStyle.primary),
              ChartDetailValue(
                label: L10n.text("Target Value"),
                value: WorkbenchFormat.money($0.targetValue, value.currency),
                color: WorkbenchChartStyle.muted),
            ]
          } ?? [])
      }
    }.onChange(of: rows.map(\.id)) { _, _ in selection.reset() }
  }

  @ChartContentBuilder private func comparisonBar(
    _ row: CategoryAllocation, amount: String?, title: String
  ) -> some ChartContent {
    if let number = plotted(amount) {
      BarMark(
        x: .value(L10n.text("Market Value"), number), y: .value(L10n.text("Category"), row.id)
      )
      .foregroundStyle(by: .value(L10n.text("Series"), title))
      .position(by: .value(L10n.text("Series"), title))
      .cornerRadius(3)
      .opacity(selection.value == nil || selection.value == row.id ? 1 : 0.35)
      .accessibilityLabel("\(row.name), \(title)")
      .accessibilityValue(WorkbenchFormat.money(amount, value.currency))
    }
  }

  private func plotted(_ amount: String?) -> Double? {
    guard let value = amount.flatMap(Double.init), value.isFinite else { return nil }
    return value
  }

  package init(value: TaxonomyAllocation, kind: DashboardWidgetKind) {
    self.value = value
    self.kind = kind
  }
}
