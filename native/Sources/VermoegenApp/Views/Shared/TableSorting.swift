import Foundation
import SwiftUI

/// Compares presentation values without parsing localized, rounded display strings.
// Table comparisons run synchronously in the UI. Captured presentation snapshots never
// cross an actor boundary, although Foundation requires its comparator to be Sendable.
struct TableColumnSort<Row>: SortComparator, @unchecked Sendable {
  let id: String
  let financial: Bool
  var order: SortOrder = .forward
  private let comparison: (Row, Row) -> ComparisonResult

  static func text(_ id: String, financial: Bool = false, _ value: @escaping (Row) -> String?) -> Self {
    Self(id: id, financial: financial) { left, right in
      compareOptional(value(left), value(right)) { $0.localizedStandardCompare($1) }
    }
  }

  static func decimal(_ id: String, financial: Bool = true, _ value: @escaping (Row) -> String?) -> Self {
    Self(id: id, financial: financial) { left, right in
      compareOptional(WorkbenchFormat.decimal(value(left)), WorkbenchFormat.decimal(value(right))) {
        $0 < $1 ? .orderedAscending : $0 > $1 ? .orderedDescending : .orderedSame
      }
    }
  }

  static func number(_ id: String, financial: Bool = false, _ value: @escaping (Row) -> Double?) -> Self {
    Self(id: id, financial: financial) { left, right in
      compareOptional(value(left).flatMap { $0.isFinite ? $0 : nil },
        value(right).flatMap { $0.isFinite ? $0 : nil }) {
        $0 < $1 ? .orderedAscending : $0 > $1 ? .orderedDescending : .orderedSame
      }
    }
  }

  var reversedOrder: Self {
    var copy = self
    copy.order = order == .forward ? .reverse : .forward
    return copy
  }

  func compare(_ lhs: Row, _ rhs: Row) -> ComparisonResult {
    let result = comparison(lhs, rhs)
    guard order == .reverse else { return result }
    return result == .orderedAscending ? .orderedDescending
      : result == .orderedDescending ? .orderedAscending : .orderedSame
  }

  static func == (lhs: Self, rhs: Self) -> Bool {
    lhs.id == rhs.id && lhs.order == rhs.order && lhs.financial == rhs.financial
  }

  func hash(into hasher: inout Hasher) {
    hasher.combine(id)
    hasher.combine(order)
    hasher.combine(financial)
  }
}

private func compareOptional<Value>(_ lhs: Value?, _ rhs: Value?,
  using compare: (Value, Value) -> ComparisonResult) -> ComparisonResult {
  switch (lhs, rhs) {
  case let (left?, right?): compare(left, right)
  case (nil, nil): .orderedSame
  case (nil, _): .orderedAscending
  case (_, nil): .orderedDescending
  }
}

/// Stable ties preserve the incoming order; summary rows always stay at the bottom.
func sortedTableRows<Row>(_ rows: [Row], using order: [TableColumnSort<Row>],
  hidingFinancialValues: Bool = false, pinned: (Row) -> Bool = { _ in false }) -> [Row] {
  let visibleOrder = order.filter { !hidingFinancialValues || !$0.financial }
  return rows.enumerated().sorted { left, right in
    let leftPinned = pinned(left.element)
    let rightPinned = pinned(right.element)
    if leftPinned != rightPinned { return !leftPinned }
    for comparator in visibleOrder {
      let comparison = comparator.compare(left.element, right.element)
      if comparison != .orderedSame { return comparison == .orderedAscending }
    }
    return left.offset < right.offset
  }.map(\.element)
}

/// Resolves saved column IDs against this render's values, including report and label changes.
final class TableSortCatalog<Row> {
  private var comparators: [String: TableColumnSort<Row>] = [:]

  func text(_ id: String, financial: Bool = false, _ value: @escaping (Row) -> String?) -> TableColumnSort<Row> {
    register(.text(id, financial: financial, value))
  }

  func decimal(_ id: String, financial: Bool = true, _ value: @escaping (Row) -> String?) -> TableColumnSort<Row> {
    register(.decimal(id, financial: financial, value))
  }

  func number(_ id: String, financial: Bool = false, _ value: @escaping (Row) -> Double?) -> TableColumnSort<Row> {
    register(.number(id, financial: financial, value))
  }

  private func register(_ comparator: TableColumnSort<Row>) -> TableColumnSort<Row> {
    comparators[comparator.id] = comparator
    return comparator
  }

  func resolve(_ order: [TableColumnSort<Row>]) -> [TableColumnSort<Row>] {
    order.compactMap { old in
      comparators[old.id].map { current in
        var current = current
        current.order = old.order
        return current
      }
    }
  }
}

/// Uses native column headers and keeps selections attached to row IDs while sorting.
struct SortableTable<Row: Identifiable, Columns: TableColumnContent<Row, TableColumnSort<Row>>>: View {
  let rows: [Row]
  let selection: Binding<Set<Row.ID>>?
  let singleSelection: Binding<Row.ID?>?
  let pinned: (Row) -> Bool
  @TableColumnBuilder<Row, TableColumnSort<Row>> let columns: (TableSortCatalog<Row>) -> Columns
  @Environment(\.hidesFinancialValues) private var hidesFinancialValues
  @State private var order: [TableColumnSort<Row>] = []
  @State private var privateOrder: [TableColumnSort<Row>] = []

  init(_ rows: [Row], selection: Binding<Set<Row.ID>>? = nil,
    pinned: @escaping (Row) -> Bool = { _ in false },
    @TableColumnBuilder<Row, TableColumnSort<Row>> columns: @escaping (TableSortCatalog<Row>) -> Columns) {
    self.rows = rows
    self.selection = selection
    self.singleSelection = nil
    self.pinned = pinned
    self.columns = columns
  }

  init(_ rows: [Row], selection: Binding<Row.ID?>,
    @TableColumnBuilder<Row, TableColumnSort<Row>> columns: @escaping (TableSortCatalog<Row>) -> Columns) {
    self.rows = rows
    self.selection = nil
    self.singleSelection = selection
    self.pinned = { _ in false }
    self.columns = columns
  }

  var body: some View {
    let sorting = hidesFinancialValues ? $privateOrder : $order
    let catalog = TableSortCatalog<Row>()
    let currentColumns = columns(catalog)
    let sorted = sortedTableRows(rows, using: catalog.resolve(sorting.wrappedValue),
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

/// Matching header controls for tables whose layout uses a Grid or custom row views.
struct TableSortHeader<Row>: View {
  let title: String
  let comparator: TableColumnSort<Row>
  @Binding var order: [TableColumnSort<Row>]
  @Environment(\.hidesFinancialValues) private var hidesFinancialValues

  var body: some View {
    let active = order.first?.id == comparator.id
    Button {
      order = [active ? order[0].reversedOrder : comparator]
    } label: {
      HStack(spacing: 4) {
        Text(title)
        Image(systemName: active && order.first?.order == .reverse ? "chevron.down" : "chevron.up")
          .font(.caption2.weight(.semibold))
          .opacity(active ? 1 : 0.3)
          .accessibilityHidden(true)
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .disabled(hidesFinancialValues && comparator.financial)
    .accessibilityLabel(title)
    .accessibilityValue(active
      ? L10n.text(order.first?.order == .reverse ? "Descending" : "Ascending")
      : L10n.text("Unsorted"))
  }
}
