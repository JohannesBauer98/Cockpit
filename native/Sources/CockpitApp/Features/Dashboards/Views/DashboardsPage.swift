import AppContracts
import AppInterface
import Charts
import DesignSystem
import Foundation
import PortfolioCore
import SwiftUI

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
