import AppContracts
import Foundation
import PortfolioCore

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

package struct DashboardReportRequest: Equatable, Sendable {
  package let dashboard: Dashboard
  private let scope: ReportScopeSelection
  private let date: Date
  private let costMethod: String
  private let visibility: AssetVisibility

  package init(dashboard: Dashboard, scope: ReportScopeSelection, date: Date, costMethod: String,
               visibility: AssetVisibility) {
    self.dashboard = dashboard
    self.scope = scope
    self.date = date
    self.costMethod = costMethod
    self.visibility = visibility
  }

  package func evaluate(_ document: PortfolioDocument) throws -> [DashboardPosition: DashboardReportResult] {
    let hiddenSecurities = visibility.hiddenSecurityIDs(in: document)
    let hiddenPortfolios = visibility.hiddenPortfolioIDs(in: document)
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
