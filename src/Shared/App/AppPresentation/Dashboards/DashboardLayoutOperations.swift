import AppContracts
import PortfolioCore

package struct DashboardPosition: Hashable, Sendable {
  package let column: Int
  package let widget: Int

  package init(column: Int, widget: Int) {
    self.column = column
    self.widget = widget
  }
}

@discardableResult
package func moveDashboardColumn(
  from source: Int, to destination: Int, in columns: inout [DashboardColumn]
)
  -> Bool
{
  guard source != destination, columns.indices.contains(source),
    columns.indices.contains(destination)
  else { return false }
  let column = columns.remove(at: source)
  columns.insert(column, at: destination)
  return true
}

@discardableResult
package func moveDashboardWidget(
  from source: DashboardPosition, to destination: DashboardPosition,
  in columns: inout [DashboardColumn]
) -> Bool {
  guard source != destination, columns.indices.contains(source.column),
    columns.indices.contains(destination.column),
    columns[source.column].widgets.indices.contains(source.widget)
  else { return false }
  let sameColumn = source.column == destination.column
  let destinationCount = columns[destination.column].widgets.count - (sameColumn ? 1 : 0)
  guard (0...destinationCount).contains(destination.widget) else { return false }
  let widget = columns[source.column].widgets.remove(at: source.widget)
  columns[destination.column].widgets.insert(widget, at: destination.widget)
  return true
}

/// Drop slots are measured before the source widget is removed.
package func dashboardWidgetDestination(
  from source: DashboardPosition, at slot: DashboardPosition, in columns: [DashboardColumn]
) -> DashboardPosition? {
  guard columns.indices.contains(slot.column),
    (0...columns[slot.column].widgets.count).contains(slot.widget)
  else { return nil }
  let movesPastSource = source.column == slot.column && source.widget < slot.widget
  return DashboardPosition(column: slot.column, widget: slot.widget - (movesPastSource ? 1 : 0))
}

package func updateDashboardDraft(
  _ draft: Dashboard, original: Dashboard?, in document: inout PortfolioDocument
) throws {
  let existing = document.dashboards.firstIndex { $0.id == draft.id }
  if let original {
    guard let existing, document.dashboards[existing] == original else {
      throw ViewInputError(L10n.text("The dashboard has changed. Open it again."))
    }
    document.dashboards[existing] = draft
  } else {
    guard existing == nil else {
      throw ViewInputError(L10n.text("This dashboard already exists."))
    }
    document.dashboards.append(draft)
  }
}

package func dashboardProfileIDs(in columns: [DashboardColumn]) -> Set<String> {
  Set(columns.flatMap(\.widgets).compactMap { widget in
    let kind = DashboardWidgetKind(rawValue: widget.type)
    guard kind == .assetChart || kind == .returnChart,
      let id = widget.configuration["CONFIG_UUID"], !id.isEmpty else { return nil }
    return id
  })
}

package func newDashboardWidget(_ kind: DashboardWidgetKind) -> DashboardWidget {
  var configuration: [String: String] = kind.needsPeriod ? ["REPORTING_PERIOD": "L1Y0"] : [:]
  if kind == .topContributors { configuration["LAYOUT"] = "ONLY_SECURITIES" }
  return DashboardWidget(type: kind.rawValue, configuration: configuration)
}
