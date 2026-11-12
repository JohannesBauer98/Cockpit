import AppContracts
import AppInterface
import Foundation
import SwiftUI

/// Uses native column headers and keeps selections attached to row IDs while sorting.
package struct SortableTable<
  Row: Identifiable, Columns: TableColumnContent<Row, TableColumnSort<Row>>
>: View {
  package let rows: [Row]
  package let selection: Binding<Set<Row.ID>>?
  package let singleSelection: Binding<Row.ID?>?
  package let pinned: (Row) -> Bool
  @TableColumnBuilder<Row, TableColumnSort<Row>> package let columns:
    (TableSortCatalog<Row>) -> Columns
  @Environment(\.hidesFinancialValues) private var hidesFinancialValues
  @State private var order: [TableColumnSort<Row>] = []
  @State private var privateOrder: [TableColumnSort<Row>] = []

  package init(
    _ rows: [Row], selection: Binding<Set<Row.ID>>? = nil,
    pinned: @escaping (Row) -> Bool = { _ in false },
    @TableColumnBuilder<Row, TableColumnSort<Row>> columns:
      @escaping (TableSortCatalog<Row>) -> Columns
  ) {
    self.rows = rows
    self.selection = selection
    self.singleSelection = nil
    self.pinned = pinned
    self.columns = columns
  }

  package init(
    _ rows: [Row], selection: Binding<Row.ID?>,
    @TableColumnBuilder<Row, TableColumnSort<Row>> columns:
      @escaping (TableSortCatalog<Row>) -> Columns
  ) {
    self.rows = rows
    self.selection = nil
    self.singleSelection = selection
    self.pinned = { _ in false }
    self.columns = columns
  }

  package var body: some View {
    let sorting = hidesFinancialValues ? $privateOrder : $order
    let catalog = TableSortCatalog<Row>()
    let currentColumns = columns(catalog)
    let sorted = sortedTableRows(
      rows, using: catalog.resolve(sorting.wrappedValue),
      hidingFinancialValues: hidesFinancialValues, pinned: pinned)
    if let selection {
      Table(sorted, selection: selection, sortOrder: sorting) { currentColumns }
    } else if let singleSelection {
      Table(sorted, selection: singleSelection, sortOrder: sorting) { currentColumns }
    } else {
      Table(sorted, sortOrder: sorting) { currentColumns }
    }
  }
}
