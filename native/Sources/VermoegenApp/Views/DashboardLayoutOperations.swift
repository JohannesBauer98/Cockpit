import PortfolioCore

struct DashboardPosition: Hashable, Sendable {
  let column: Int
  let widget: Int
}

@discardableResult
func moveDashboardColumn(from source: Int, to destination: Int, in columns: inout [DashboardColumn])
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
func moveDashboardWidget(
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

func updateDashboardDraft(
  _ draft: Dashboard, original: Dashboard?, in document: inout PortfolioDocument
) throws {
  let existing = document.dashboards.firstIndex { $0.id == draft.id }
  if let original {
    guard let existing, document.dashboards[existing] == original else {
      throw ViewInputError(L10n.text("Das Dashboard wurde inzwischen geändert. Öffne es erneut."))
    }
    document.dashboards[existing] = draft
  } else {
    guard existing == nil else {
      throw ViewInputError(L10n.text("Dieses Dashboard ist bereits vorhanden."))
    }
    document.dashboards.append(draft)
  }
}
