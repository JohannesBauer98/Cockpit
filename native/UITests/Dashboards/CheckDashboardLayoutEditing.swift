import ReferenceCases
@testable import VermoegenApp
import CoreGraphics
import CoreText
import Foundation
import PortfolioCore
import PortfolioIO
import PortfolioMarketData
import PortfolioPersistence

@MainActor func checkDashboardLayoutEditing() throws {
  let originalDocument = try parsePortfolioXML(
    String(
      contentsOf: ReferenceCase(id: "dashboards/dashboard-reorder").file("input/dashboard-reorder"), encoding: .utf8))
  guard let original = originalDocument.dashboards.first else {
    throw CheckFailure(description: "Dashboard for layout verification is missing")
  }
  let a = original.columns[0].widgets[0]
  let b = original.columns[0].widgets[1]
  let c = original.columns[1].widgets[0]
  let fresh = DashboardWidget(type: "HEADING", label: "Neu")
  var draft = original
  draft.columns.append(DashboardColumn(weight: 20, widgets: [fresh]))
  let movedColumn = moveDashboardColumn(from: 2, to: 0, in: &draft.columns)
  try require(
    movedColumn
      && draft.columns.map(\.sourcePath) == [
        nil, original.columns[0].sourcePath, original.columns[1].sourcePath,
      ],
    "Reordering columns preserves their original paths alongside newly created columns")
  let first = DashboardPosition(column: 1, widget: 0)
  let middle = DashboardPosition(column: 1, widget: 1)
  let end = DashboardPosition(column: 1, widget: 2)
  let nextColumn = DashboardPosition(column: 0, widget: 0)
  try require(
    dashboardWidgetDestination(from: first, at: first, in: draft.columns) == first
      && dashboardWidgetDestination(from: first, at: middle, in: draft.columns) == first
      && dashboardWidgetDestination(from: middle, at: first, in: draft.columns) == first
      && dashboardWidgetDestination(
        from: first, at: DashboardPosition(column: 1, widget: 3), in: draft.columns) == nil,
    "Drop slots beside the source do not shift it and out-of-range slots are rejected")
  guard let below = dashboardWidgetDestination(from: first, at: end, in: draft.columns),
    let acrossColumn = dashboardWidgetDestination(from: middle, at: nextColumn, in: draft.columns)
  else { throw CheckFailure(description: "A valid dashboard drop was rejected") }
  let down = moveDashboardWidget(from: first, to: below, in: &draft.columns)
  let across = moveDashboardWidget(from: middle, to: acrossColumn, in: &draft.columns)
  let inserted = moveDashboardWidget(
    from: DashboardPosition(column: 0, widget: 1), to: DashboardPosition(column: 1, widget: 0),
    in: &draft.columns)
  try require(
    down && across && inserted && draft.columns.map(\.widgets) == [[a], [fresh, b], [c]],
    "Widgets move within and between columns while retaining their configuration and paths"
  )
  let beforeInvalid = draft.columns
  let invalid = moveDashboardWidget(
    from: DashboardPosition(column: 1, widget: 0), to: DashboardPosition(column: 0, widget: 2),
    in: &draft.columns)
  try require(
    !invalid && draft.columns == beforeInvalid,
    "An invalid move destination preserves the existing layout")
  var changedElsewhere = originalDocument
  changedElsewhere.dashboards[0].name = "Zwischenzeitlich geändert"
  let staleEdit = Result {
    try updateDashboardDraft(draft, original: original, in: &changedElsewhere)
  }
  if case .failure = staleEdit {
    try require(
      changedElsewhere.dashboards[0].columns == original.columns,
      "A stale editor cannot overwrite a newer dashboard revision")
  } else {
    throw CheckFailure(description: "A stale dashboard change was saved")
  }
  var candidate = originalDocument
  try updateDashboardDraft(draft, original: original, in: &candidate)
  let xml = try exportPortfolioXML(candidate)
  let reopened = try parsePortfolioXML(xml)
  try require(
    reopened.dashboards[0].columns.map(\.weight) == [20, 40, 60]
      && reopened.dashboards[0].columns.map { $0.widgets.map(\.label) } == [
        ["A"], ["Neu", "B"], ["C"],
      ]
      && xml.contains("extension=\"keep-config\"")
      && xml.contains("<unknownData marker=\"A\">alpha</unknownData>")
      && xml.contains("<unknownLink reference=") && xml.contains("<securityLink reference="),
    "PP XML round trip saves moved widgets and columns with unknown metadata and links")
}

struct CheckDashboardLayoutEditingScenario: ViewCheckSuite {
  static let name = "dashboards.dashboardlayoutediting"
  static func run() throws { try checkDashboardLayoutEditing() }
}
