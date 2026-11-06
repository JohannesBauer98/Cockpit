import Charts
import Foundation
import PortfolioCore
import PortfolioIO
import SwiftUI

private let supportedWidgets = DashboardWidgetKind.allCases
private let reportingPeriods: [(String, String)] = [
  ("E", L10n.text("Letzter Handelstag")), ("A", L10n.text("Vorige Woche")),
  ("B", L10n.text("Voriger Monat")),
  ("C", L10n.text("Voriges Quartal")),
  ("Z", L10n.text("Voriges Jahr")), ("X", L10n.text("Laufendes Jahr")),
  ("L0Y1", L10n.text("1 Monat")), ("L0Y3", L10n.text("3 Monate")),
  ("L1Y0", L10n.text("1 Jahr")), ("L3Y0", L10n.text("3 Jahre")), ("G", L10n.text("Vergangenheit")),
  ("H", L10n.text("Zukunft")),
]

private func widgetTitle(_ widget: DashboardWidget) -> String {
  widget.label ?? DashboardWidgetKind(rawValue: widget.type)?.label
    ?? L10n.text("Importiertes Element")
}

private struct DashboardGroup: Identifiable {
  var id: Int { first }
  let first: Int
  let heading: DashboardWidget?
  let widgets: [(offset: Int, element: DashboardWidget)]
}

private func dashboardGroups(_ column: DashboardColumn) -> [DashboardGroup] {
  var result: [DashboardGroup] = []
  var heading: DashboardWidget?
  var offset = 0
  var content: [(offset: Int, element: DashboardWidget)] = []
  for (index, widget) in column.widgets.enumerated() {
    if DashboardWidgetKind(rawValue: widget.type) == .collapsibleSection {
      if heading != nil || !content.isEmpty {
        result.append(DashboardGroup(first: offset, heading: heading, widgets: content))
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

struct DashboardsPage: View {
  @ObservedObject var model: AppModel
  @Environment(\.assetVisibility) private var visibility
  let onSecurity: (String) -> Void
  @State private var selection = ""
  @State private var editor: EditableItem<Dashboard>?
  @State private var results: [DashboardPosition: DashboardReportResult] = [:]
  @State private var expanded: [String: Bool] = [:]
  @State private var completed: AnalysisKey?
  @State private var failure: String?

  private var dashboard: Dashboard? {
    model.document.dashboards.first { $0.id == selection } ?? model.document.dashboards.first
  }

  private var key: AnalysisKey {
    AnalysisKey(model, selection: "\(dashboard?.id ?? "")/\(visibility.includes(retired: true))")
  }
  private var pending: Bool { completed != key }

  var body: some View {
    PageTitle(
      title: "Dashboards",
      subtitle: L10n.text("Individuelle Ansichten für Kennzahlen und Diagramme.")
    ) {
      ChartProfileManagerButton(model: model, initialSet: .assets)
      Button {
        editor = EditableItem(row: nil)
      } label: {
        Label(L10n.text("Dashboard hinzufügen"), systemImage: "plus")
      }.buttonStyle(.borderedProminent)
    }
    if let dashboard {
      HStack {
        Picker(
          "Dashboard",
          selection: Binding(
            get: { dashboard.id },
            set: {
              selection = $0
              expanded = [:]
            })
        ) {
          ForEach(model.document.dashboards) { Text($0.name).tag($0.id) }
        }.frame(maxWidth: 330)
        Button {
          editor = EditableItem(row: dashboard)
        } label: {
          Label(L10n.text("Bearbeiten"), systemImage: "pencil")
        }
        Spacer()
        ReportScopePicker(model: model)
      }
      if !pending, let failure {
        DataWarnings(
          title: L10n.text("Dashboard konnte nicht berechnet werden"), messages: [failure])
      }
      if dashboard.columns.allSatisfy({ $0.widgets.isEmpty }) {
        Panel {
          EmptyPanel(
            L10n.text("Dieses Dashboard ist leer"),
            L10n.text("Füge Elemente hinzu, um Kennzahlen und Diagramme zu sehen."),
            symbol: "rectangle.3.group")
        }
      } else {
        dashboardLayout(dashboard)
      }
    } else {
      Panel {
        EmptyPanel(
          L10n.text("Keine Dashboards"),
          L10n.text(
            "Erstelle ein Dashboard oder importiere eine Ansicht aus Portfolio Performance."),
          symbol: "rectangle.3.group")
      }
    }
    Color.clear.frame(height: 0)
      .sheet(item: $editor) { item in
        DashboardSheet(
          row: item.row, model: model,
          onSave: {
            selection = $0
            expanded = [:]
          })
      }
      .task(id: key) { await load() }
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
            let interval = interval(for: widget, dashboard: dashboard, date: model.valuationDate)
          {
            Text(
              "\(WorkbenchFormat.dayLabel(interval.start)) – \(WorkbenchFormat.dayLabel(interval.end))"
            )
            .font(.caption2).foregroundStyle(.secondary)
          }
          if pending {
            ProgressView().controlSize(.small).accessibilityLabel(L10n.text("Wird berechnet"))
          } else if let result = results[position] {
            DashboardReportView(
              report: result.report, kind: kind, configuration: widget.configuration,
              currency: model.document.baseCurrency, onSecurity: onSecurity)
            DataWarnings(title: L10n.text("Bewertungshinweise"), messages: result.warnings)
          }
        }.padding(13)
      }
    case nil:
      Panel {
        VStack(alignment: .leading, spacing: 8) {
          PanelTitle(widgetTitle(widget))
          unsupported(widget)
        }.padding(13)
      }
    }
  }

  private func unsupported(_ widget: DashboardWidget) -> some View {
    Text(
      L10n.text(
        "Dieses Element aus Portfolio Performance ist hier noch nicht verfügbar. Seine XML-Konfiguration bleibt erhalten."
      )
    )
    .font(.caption).foregroundStyle(.secondary).help(widget.type)
  }

  @MainActor private func load() async {
    guard let dashboard else {
      results = [:]
      return
    }
    let key = key
    let date = model.valuationDate
    let document = model.document
    let hiddenSecurities = visibility.hiddenSecurityIDs(in: document)
    let hiddenPortfolios = visibility.hiddenPortfolioIDs(in: document)
    let scope = model.reportScopeSelection
    let costMethod = model.costMethod
    failure = nil
    do {
      results = try await calculateReport {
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
            guard let selected = interval(for: widget, dashboard: dashboard, date: date) else {
              values[position] = DashboardReportResult(
                report: .unavailable(
                  L10n.text("Der importierte Zeitraum kann nicht ausgewertet werden.")))
              continue
            }
            values[position] = cache.evaluate(widget, kind: kind, interval: selected)
          }
        }
        return values
      }
    } catch {
      guard !Task.isCancelled else { return }
      results = [:]
      failure = error.localizedDescription
    }
    if !Task.isCancelled { completed = key }
  }
}

private func interval(for widget: DashboardWidget, dashboard: Dashboard?, date: Date)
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
  guard let interval = DashboardInterval.parse(code, relativeTo: date) else { return nil }
  return kind.needsCompleteMonths ? interval.completeMonths() : interval
}

private struct DashboardReportView: View {
  let report: DashboardReport
  let kind: DashboardWidgetKind
  let configuration: [String: String]
  let currency: String
  let onSecurity: (String) -> Void

  var body: some View {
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
      FinancialValue(formatDashboardNumber(value)).font(.title2.weight(.semibold)).monospacedDigit()
      if let detail = value.detail {
        FinancialValue(detail).font(.caption).foregroundStyle(.secondary)
      }
    case .rows(let rows):
      if rows.isEmpty {
        Text(L10n.text("Keine Einträge im Zeitraum.")).font(.caption).foregroundStyle(.secondary)
      }
      ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
        HStack(alignment: .firstTextBaseline, spacing: 7) {
          if let id = row.securityId {
            Button(row.title) { onSecurity(id) }.buttonStyle(.link).lineLimit(2)
              .accessibilityHint(L10n.text("Öffnet die Wertpapierdetails"))
          } else {
            Text(row.title).lineLimit(2).help(row.title)
          }
          Spacer()
          FinancialValue(formatDashboardNumber(row.value)).monospacedDigit().lineLimit(1)
        }.font(.subheadline).accessibilityElement(children: .combine)
        if let detail = row.value.detail {
          FinancialValue(detail).font(.caption2).foregroundStyle(.secondary)
        }
      }
    case .chart(let value, let isReturn):
      DashboardSeriesChart(
        output: value, isReturn: isReturn, currency: currency,
        showYAxis: configuration["SHOW_Y_AXIS"]?.lowercased() != "false",
        height: dashboardChartHeight(configuration["HEIGHT"]),
        showsMonetaryTrend: kind == .assetChart)
    case .heatmap(let points, let style):
      if points.isEmpty {
        Text(L10n.text("Keine bewertbaren Daten im Zeitraum.")).font(.caption).foregroundStyle(
          .secondary)
      } else {
        let peak = points.map { abs($0.value) }.filter(\.isFinite).max() ?? 0
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 83), spacing: 5)], spacing: 5) {
          ForEach(points) { point in
            ChartHeatmapCell(
              title: point.label,
              value: formatDashboardNumber(DashboardNumber(value: point.value, style: style)),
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
        Text(L10n.text("Keine positiven Positionen am Stichtag.")).font(.caption).foregroundStyle(
          .secondary)
      } else {
        AllocationRingChart(slices: chart, currency: currency, title: L10n.text("Verteilung"))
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
        Label(L10n.text("Webseite im Browser öffnen"), systemImage: "arrow.up.right.square")
      }
    case .unavailable(let reason):
      Text(reason).font(.caption).foregroundStyle(.secondary)
    }
  }
}

private struct DashboardEarningsMonthView: View {
  let month: DashboardEarningsMonth
  let currency: String
  @State private var expanded: Bool

  init(month: DashboardEarningsMonth, currency: String, expanded: Bool) {
    self.month = month
    self.currency = currency
    _expanded = State(initialValue: expanded)
  }

  var body: some View {
    DisclosureGroup(isExpanded: $expanded) {
      if month.hasHiddenRows {
        Text(L10n.text("Die Monatssumme enthält ausgeblendete Anlagen."))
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

private func formatDashboardNumber(_ number: DashboardNumber) -> String {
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
      + L10n.text(" Tage")
  case .years:
    return value.formatted(.number.precision(.fractionLength(2)).locale(WorkbenchFormat.locale))
      + L10n.text(" Jahre")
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
      Text(L10n.text("%@ weitere Positionen im Diagramm", String(slices.count - 10))).font(
        .caption2
      )
      .foregroundStyle(.secondary)
    }
  }
}

private struct DashboardAllocationChart: View {
  let value: TaxonomyAllocation
  let kind: DashboardWidgetKind
  @State private var selection = ChartSelection<String>()

  private var categories: [CategoryAllocation] { value.items.filter { $0.depth == 1 } }

  var body: some View {
    let categories = categories
    if categories.isEmpty {
      Text(L10n.text("Keine Kategorien auf der ersten Ebene.")).font(.caption).foregroundStyle(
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
        Text(L10n.text("Keine positiven Werte für das Diagramm.")).font(.caption).foregroundStyle(
          .secondary)
      } else {
        AllocationRingChart(slices: slices, currency: value.currency, title: kind.label)
        dashboardRingLegend(slices, currency: value.currency)
      }
    }
  }

  private func comparison(_ categories: [CategoryAllocation]) -> some View {
    let rows = categories.filter { plotted($0.actualValue) != nil || plotted($0.targetValue) != nil }
    let selected = rows.first { $0.id == selection.value }
    let names = Dictionary(rows.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
    return VStack(alignment: .leading, spacing: 8) {
      if rows.isEmpty {
        Text(L10n.text("Keine bewerteten Kategorien für das Diagramm."))
          .font(.caption).foregroundStyle(.secondary)
      } else {
        Chart(rows) { row in
          comparisonBar(row, amount: row.actualValue, title: L10n.text("Istwert"))
          comparisonBar(row, amount: row.targetValue, title: L10n.text("Zielwert"))
        }
        .chartForegroundStyleScale(
          [
            L10n.text("Istwert"): WorkbenchChartStyle.primary,
            L10n.text("Zielwert"): WorkbenchChartStyle.muted,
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
        .accessibilityLabel(L10n.text("Vergleich von Ist- und Zielwert"))
        ChartDetailStrip(
          title: selected?.name,
          values: selected.map {
            [
              ChartDetailValue(
                label: L10n.text("Istwert"),
                value: WorkbenchFormat.money($0.actualValue, value.currency),
                color: WorkbenchChartStyle.primary),
              ChartDetailValue(
                label: L10n.text("Zielwert"),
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
      BarMark(x: .value(L10n.text("Marktwert"), number), y: .value(L10n.text("Kategorie"), row.id))
        .foregroundStyle(by: .value(L10n.text("Reihe"), title))
        .position(by: .value(L10n.text("Reihe"), title))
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
}

private struct DashboardSheet: View {
  let row: Dashboard?
  @ObservedObject var model: AppModel
  let onSave: (String) -> Void
  @Environment(\.dismiss) private var dismiss
  @Environment(\.assetVisibility) private var visibility
  @State private var identity: UUID
  @State private var name: String
  @State private var columns: [DashboardColumn]
  @State private var selected = 0
  @State private var add = ""
  @State private var error: String?
  @State private var deleting = false
  @State private var movedLayout = false
  @State private var validation: LayoutValidation?

  private struct LayoutValidation: Identifiable {
    let id = UUID()
    let dashboardId: String
    let document: PortfolioDocument
    let stamp: DocumentStamp
  }

  init(row: Dashboard?, model: AppModel, onSave: @escaping (String) -> Void) {
    self.row = row
    self.model = model
    self.onSave = onSave
    _identity = State(initialValue: model.documentIdentity)
    _name = State(initialValue: row?.name ?? "")
    _columns = State(
      initialValue: row?.columns ?? [
        DashboardColumn(widgets: [
          DashboardWidget(type: "ASSET_CHART", configuration: ["REPORTING_PERIOD": "L1Y0"])
        ])
      ])
  }

  var body: some View {
    let request = validation
    SheetLayout(
      title: row == nil ? L10n.text("Dashboard hinzufügen") : L10n.text("Dashboard bearbeiten"),
      subtitle: nil,
      error: error, actionTitle: L10n.text("Speichern"), cancel: { dismiss() }, submit: save,
      submitting: request != nil
    ) {
      TextField("Name", text: $name)
      HStack {
        if !columns.isEmpty {
          Picker(L10n.text("Spalte"), selection: $selected) {
            ForEach(columns.indices, id: \.self) {
              Text(L10n.text("Spalte %@", String($0 + 1))).tag($0)
            }
          }
        }
        columnMoveButton(offset: -1)
        columnMoveButton(offset: 1)
        Button {
          columns.append(DashboardColumn())
          selected = columns.count - 1
        } label: {
          Image(systemName: "plus")
        }
        .accessibilityLabel(L10n.text("Spalte hinzufügen")).disabled(columns.count >= 8)
        Button(role: .destructive) {
          columns.remove(at: selected)
          selected = min(selected, max(0, columns.count - 1))
        } label: {
          Image(systemName: "trash")
        }
        .accessibilityLabel(L10n.text("Spalte entfernen")).disabled(
          !columns.indices.contains(selected))
      }
      if columns.indices.contains(selected) {
        columnEditor(selected)
      }
      if row != nil {
        Button(L10n.text("Dashboard löschen …"), role: .destructive) { deleting = true }
      }
    }
    .confirmationDialog(L10n.text("Dashboard löschen?"), isPresented: $deleting) {
      Button(L10n.text("Löschen"), role: .destructive, action: remove)
    }
    .task(id: request?.id) { if let request { await validateLayout(request) } }
    .onChange(of: model.documentIdentity) { _, _ in if !sameProject { dismiss() } }
    .onChange(of: model.databaseReady) { _, _ in if !sameProject { dismiss() } }
  }

  private var sameProject: Bool { model.databaseReady && identity == model.documentIdentity }

  private func columnMoveButton(offset: Int) -> some View {
    let destination = selected + offset
    let label =
      offset < 0
      ? L10n.text("Spalte nach links verschieben") : L10n.text("Spalte nach rechts verschieben")
    return Button {
      if moveDashboardColumn(from: selected, to: destination, in: &columns) {
        selected = destination
        movedLayout = true
      }
    } label: {
      Image(systemName: offset < 0 ? "arrow.left" : "arrow.right")
    }.disabled(!columns.indices.contains(destination)).help(label).accessibilityLabel(label)
  }

  @ViewBuilder private func columnEditor(_ index: Int) -> some View {
    Stepper(
      L10n.text("Spaltengewicht: %@", String(columns[index].weight)), value: $columns[index].weight,
      in: 1...1000)
    ForEach(columns[index].widgets.indices, id: \.self) { position in
      let widget = columns[index].widgets[position]
      Section(widgetTitle(widget)) {
        TextField(
          L10n.text("Beschriftung"),
          text: Binding(
            get: { columns[index].widgets[position].label ?? "" },
            set: { columns[index].widgets[position].label = optional($0) }))
        if DashboardWidgetKind(rawValue: widget.type)?.needsPeriod == true {
          let period = widget.configuration["REPORTING_PERIOD"] ?? "L1Y0"
          Picker(
            L10n.text("Zeitraum"),
            selection: Binding(
              get: { period },
              set: { columns[index].widgets[position].configuration["REPORTING_PERIOD"] = $0 })
          ) {
            if !reportingPeriods.contains(where: { $0.0 == period }) {
              Text(L10n.text("Importierter Zeitraum")).tag(period)
            }
            ForEach(reportingPeriods, id: \.0) { Text($0.1).tag($0.0) }
          }
        }
        if DashboardWidgetKind(rawValue: widget.type)?.requiresSecurity == true {
          let securities = visibility.securities(in: model.document)
          let current = widget.configuration["DATA_SERIES"] ?? ""
          Picker(L10n.text("Wertpapier"), selection: widgetSetting(index, position, "DATA_SERIES"))
          {
            Text(L10n.text("Bitte wählen")).tag("")
            if !current.isEmpty && !securities.contains(where: { "Security" + $0.id == current }) {
              Text(L10n.text("Gespeicherte Auswahl")).tag(current)
            }
            ForEach(securities) {
              Text(assetStatusLabel($0.name, retired: $0.retired)).tag("Security" + $0.id)
            }
          }
        }
        if DashboardWidgetKind(rawValue: widget.type)?.acceptsTaxonomy == true {
          Picker(
            L10n.text("Klassifizierung"), selection: widgetSetting(index, position, "TAXONOMY")
          ) {
            Text(L10n.text("Erste Klassifizierung")).tag("")
            ForEach(model.document.taxonomies) { Text($0.name).tag($0.id) }
          }
        }
        if DashboardWidgetKind(rawValue: widget.type) == .exchangeRate {
          TextField(
            L10n.text("Währungspaar (EUR/USD)"),
            text: widgetSetting(index, position, "EXCHANGE_RATE_SERIES"))
        }
        if DashboardWidgetKind(rawValue: widget.type) == .website {
          TextField(L10n.text("Webadresse"), text: widgetSetting(index, position, "URL"))
        }
        if DashboardWidgetKind(rawValue: widget.type) == .fire {
          TextField(
            L10n.text("Zielvermögen"),
            value: scaledSetting(index, position, "FIRE_NUMBER", multiplier: 100),
            format: .number.locale(WorkbenchFormat.locale))
          TextField(
            L10n.text("Monatliche Sparrate"),
            value: scaledSetting(index, position, "FIRE_MONTHLY_SAVINGS", multiplier: 100),
            format: .number.locale(WorkbenchFormat.locale))
          TextField(
            L10n.text("Angenommene Rendite in %"),
            value: scaledSetting(index, position, "FIRE_RETURNS", multiplier: 0.01),
            format: .number.locale(WorkbenchFormat.locale))
        }
        if let kind = DashboardWidgetKind(rawValue: widget.type),
          kind == .limitExceeded || kind == .followUp
        {
          let type = kind == .limitExceeded ? "limit" : "date"
          let options = (model.document.securityAttributeDefinitions ?? []).filter {
            $0.kind == type
          }
          Picker(L10n.text("Attribut"), selection: widgetSetting(index, position, "ATTRIBUTE_UUID"))
          {
            Text(L10n.text("Alle passenden Attribute")).tag("")
            ForEach(options) { Text($0.name).tag($0.id) }
          }
          if kind == .followUp {
            Picker(
              L10n.text("Fälligkeit"), selection: widgetSetting(index, position, "REPORTING_PERIOD")
            ) {
              Text(L10n.text("Heute und früher")).tag("")
              Text(L10n.text("Heute und früher")).tag("PAST")
              Text(L10n.text("Heute und später")).tag("FUTURE")
            }
            Picker(
              L10n.text("Reihenfolge"), selection: widgetSetting(index, position, "SORT_DIRECTION")
            ) {
              Text(L10n.text("Früheste zuerst")).tag("")
              Text(L10n.text("Früheste zuerst")).tag("ASCENDING")
              Text(L10n.text("Späteste zuerst")).tag("DESCENDING")
            }
          }
        }
        if let kind = DashboardWidgetKind(rawValue: widget.type) {
          if kind == .returnChart || kind == .assetChart {
            ChartProfilePicker(
              profiles: DashboardChartCatalog(model.document.chartProfiles)
                .profiles(isReturn: kind == .returnChart),
              selection: widgetSetting(index, position, "CONFIG_UUID"))
          }
          DashboardWidgetOptions(
            kind: kind, widget: $columns[index].widgets[position], document: model.document)
        }
        HStack {
          if columns.count > 1 || columns[index].widgets.count > 1 {
            widgetMoveMenu(column: index, widget: position)
          }
          Spacer(minLength: 0)
          Button(L10n.text("Element entfernen"), role: .destructive) {
            guard columns.indices.contains(index), columns[index].widgets.indices.contains(position)
            else { return }
            columns[index].widgets.remove(at: position)
          }
        }
      }
    }
    Picker(L10n.text("Element hinzufügen"), selection: $add) {
      Text(L10n.text("Bitte wählen")).tag("")
      ForEach(supportedWidgets) { Text($0.label).tag($0.rawValue) }
    }
    .onChange(of: add) { _, value in
      guard !value.isEmpty else { return }
      add = ""
      guard selected == index, columns.indices.contains(index) else { return }
      var widget = DashboardWidget(
        type: value,
        configuration: DashboardWidgetKind(rawValue: value)?.needsPeriod == true
          ? ["REPORTING_PERIOD": "L1Y0"] : [:])
      if value == DashboardWidgetKind.topContributors.rawValue {
        widget.configuration["LAYOUT"] = "ONLY_SECURITIES"
      }
      columns[index].widgets.append(widget)
    }
  }

  private func widgetMoveMenu(column: Int, widget: Int) -> some View {
    let source = DashboardPosition(column: column, widget: widget)
    return Menu {
      Button(L10n.text("Nach oben")) {
        moveWidget(source, to: DashboardPosition(column: column, widget: widget - 1))
      }
      .disabled(widget == 0)
      Button(L10n.text("Nach unten")) {
        moveWidget(source, to: DashboardPosition(column: column, widget: widget + 1))
      }
      .disabled(widget == columns[column].widgets.count - 1)
      if columns.count > 1 {
        Divider()
        ForEach(columns.indices.filter { $0 != column }, id: \.self) { destination in
          Button(L10n.text("Ans Ende von Spalte %@", String(destination + 1))) {
            guard columns.indices.contains(destination) else { return }
            moveWidget(
              source,
              to: DashboardPosition(column: destination, widget: columns[destination].widgets.count)
            )
          }
        }
      }
    } label: {
      Label(L10n.text("Element verschieben"), systemImage: "arrow.up.arrow.down")
    }
  }

  private func moveWidget(_ source: DashboardPosition, to destination: DashboardPosition) {
    if moveDashboardWidget(from: source, to: destination, in: &columns) {
      selected = destination.column
      movedLayout = true
    }
  }

  private func scaledSetting(_ index: Int, _ position: Int, _ key: String, multiplier: Decimal)
    -> Binding<Decimal?>
  {
    Binding(
      get: {
        WorkbenchFormat.decimal(columns[index].widgets[position].configuration[key]).map {
          $0 / multiplier
        }
      },
      set: { value in
        columns[index].widgets[position].configuration[key] = value.map {
          var result = $0 * multiplier
          if multiplier == 100 {
            var rounded = Decimal()
            NSDecimalRound(&rounded, &result, 0, .plain)
            result = rounded
          }
          return NSDecimalNumber(decimal: result).stringValue
        }
      })
  }

  private func widgetSetting(_ index: Int, _ position: Int, _ key: String) -> Binding<String> {
    Binding(
      get: { columns[index].widgets[position].configuration[key] ?? "" },
      set: {
        columns[index].widgets[position].configuration[key] = optional($0)
      })
  }

  private func save() {
    guard sameProject, validation == nil else { return }
    do {
      let draft = Dashboard(
        id: row?.id ?? UUID().uuidString, name: try WorkbenchFormat.validatedName(name),
        configuration: row?.configuration ?? [:], columns: columns, sourcePath: row?.sourcePath)
      var candidate = model.document
      try updateDashboardDraft(draft, original: row, in: &candidate)
      error = nil
      if movedLayout {
        validation = LayoutValidation(
          dashboardId: draft.id, document: candidate, stamp: DocumentStamp(model))
      } else {
        finishSave(candidate, id: draft.id)
      }
    } catch { self.error = error.localizedDescription }
  }

  private func validateLayout(_ request: LayoutValidation) async {
    let candidate = request.document
    do {
      try await calculateReport { try validatePortfolioXMLMutation(candidate) }
      guard sameProject, request.stamp == DocumentStamp(model) else {
        throw ViewInputError(
          L10n.text("Das Portfolio wurde während der Layoutprüfung geändert. Speichere erneut."))
      }
      finishSave(candidate, id: request.dashboardId)
    } catch {
      guard !Task.isCancelled else { return }
      self.error = error.localizedDescription
    }
    if validation?.id == request.id { validation = nil }
  }

  private func finishSave(_ document: PortfolioDocument, id: String) {
    if model.saveDocument(
      document, description: movedLayout ? "Dashboard-Layout gespeichert" : "Dashboard gespeichert")
    {
      onSave(id)
      dismiss()
    } else {
      error = model.error
      model.error = nil
    }
  }

  private func remove() {
    guard sameProject, let row else { return }
    guard model.document.dashboards.first(where: { $0.id == row.id }) == row else {
      error = L10n.text("Das Dashboard wurde inzwischen geändert. Öffne es erneut.")
      return
    }
    if model.updateDocument("Dashboard gelöscht", { $0.dashboards.removeAll { $0.id == row.id } }) {
      dismiss()
    } else {
      error = model.error
      model.error = nil
    }
  }
}
