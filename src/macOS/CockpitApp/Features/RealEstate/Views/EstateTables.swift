import AppCharts
import AppContracts
import AppPresentation
import DesignSystem
import Foundation
import PortfolioCore
import SwiftUI

struct EstateCell {
  let text: String
  var rawAmount: String?
  var sensitive = false
  var pill: Bool?
  var label: String?
  var sortKey: String?
  var loading = false
  var labelTint: Color? = nil
  var pillTint: Color? = nil
  var valueTint: Color? = nil
  var progress: Double? = nil
  var progressLabel: String? = nil

  static func money(_ amount: Decimal?, currency: String, label: String? = nil, loading: Bool = false) -> Self {
    .init(text: estateMoney(amount, currency), rawAmount: amount.map { NSDecimalNumber(decimal: $0).stringValue },
      sensitive: true, label: label, loading: loading)
  }

  static let blank = Self(text: "—")
}

struct EstateTableRow: Identifiable {
  let id: UUID
  let cells: [EstateCell]
  var icon: String?
  subscript(index: Int) -> EstateCell { cells.indices.contains(index) ? cells[index] : .blank }
}

struct EstateTable: View {
  let title: String
  var subtitle: String?
  let headers: [String]
  let rows: [EstateTableRow]
  var financialColumns: Set<Int> = []
  var selection: Binding<UUID?>?
  var open: ((UUID) -> Void)?
  var actions: ((UUID) -> AnyView)?
  var compact = false
  var loading = false
  var emptyMessage: String? = nil
  var openOnSelection = false
  var actionWidth: CGFloat = 52
  var trailingText: String? = nil
  var trailingAction: (() -> AnyView)? = nil
  var actionTitle = L10n.text("Actions")
  var columnWidths: [Int: CGFloat] = [:]
  var search: Binding<String>? = nil
  var clearPropertyScope: (() -> Void)? = nil
  var embedded = false

  private var tableSelection: Binding<UUID?> {
    if openOnSelection, let open {
      return Binding(get: { nil }, set: { if let id = $0 { open(id) } })
    }
    return selection ?? .constant(nil)
  }

  private var rowHeight: CGFloat {
    if rows.contains(where: { $0.cells.contains(where: { $0.progress != nil }) }) { return 58 }
    return rows.contains { row in row.cells.contains { $0.label != nil } } ? 44 : 26
  }

  var body: some View {
    if embedded { content }
    else { Panel { content } }
  }

  private var content: some View {
    VStack(alignment: .leading, spacing: 0) {
      if !embedded {
        PanelTitle(title: title, subtitle: subtitle) {
          if let trailingText { Text(trailingText).foregroundStyle(.secondary).font(.subheadline) }
          if let trailingAction { trailingAction() }
          if let clearPropertyScope {
            Button(L10n.text("Clear property filter"), action: clearPropertyScope).estateActionStyle()
          }
          if let search { SearchField(placeholder: L10n.text("Search loans…"), value: search, maxWidth: 220) }
        }.padding(WorkbenchStyle.panelInset)
      }
      if loading {
        ReportTableLoading(titles: actions != nil && headers.count != 7 ? headers + [actionTitle] : headers,
          rowCount: 4, rowHeight: rowHeight)
      } else if rows.isEmpty {
        Text(emptyMessage ?? L10n.text("No matching records")).foregroundStyle(.secondary)
          .padding([.horizontal, .bottom], WorkbenchStyle.panelInset)
      } else {
        table
          .frame(height: tableHeight(rows.count, rowHeight: rowHeight))
          .accessibilityLabel(title)
      }
    }
  }

  private var table: some View {
    Group {
      if headers.count == 7 {
        SortableTable(rows, selection: tableSelection) { catalog in
          dataColumns(catalog)
          TableColumn(headers[6], sortUsing: sort(catalog, 6)) { row in
            EstateTableCell(cell: row[6])
          }.width(min: 86, ideal: 132)
        }
      } else if headers.count == 4 {
        if let actions {
          SortableTable(rows, selection: tableSelection) { catalog in
            narrowColumns(catalog)
            TableColumn(actionTitle) { row in actions(row.id) }.width(actionWidth)
          }
        } else {
          SortableTable(rows, selection: tableSelection) { narrowColumns($0) }
        }
      } else if headers.count == 5 {
        if let actions {
          SortableTable(rows, selection: tableSelection) { catalog in
            fiveColumns(catalog)
            TableColumn(actionTitle) { row in actions(row.id) }.width(actionWidth)
          }
        } else {
          SortableTable(rows, selection: tableSelection) { fiveColumns($0) }
        }
      } else {
        SortableTable(rows, selection: tableSelection) { catalog in
          dataColumns(catalog)
          TableColumn(actionTitle) { row in
            if let actions { actions(row.id) }
          }.width(actionWidth)
        }
      }
    }
    .tableStyle(.inset(alternatesRowBackgrounds: true))
  }

  @TableColumnBuilder<EstateTableRow, TableColumnSort<EstateTableRow>>
  private func narrowColumns(_ catalog: TableSortCatalog<EstateTableRow>) ->
    some TableColumnContent<EstateTableRow, TableColumnSort<EstateTableRow>>
  {
    selectionColumn(catalog)
    TableColumn(headers[1], sortUsing: sort(catalog, 1)) { EstateTableCell(cell: $0[1]) }
      .width(min: columnWidths[1] ?? 70, ideal: columnWidths[1].map { $0 + 45 } ?? 100)
    TableColumn(headers[2], sortUsing: sort(catalog, 2)) { EstateTableCell(cell: $0[2]) }
      .width(min: columnWidths[2] ?? 70, ideal: columnWidths[2].map { $0 + 35 } ?? 110)
    TableColumn(headers[3], sortUsing: sort(catalog, 3)) { EstateTableCell(cell: $0[3]) }
      .width(min: search == nil ? 90 : 175, ideal: search == nil ? 125 : 225)
  }

  @TableColumnBuilder<EstateTableRow, TableColumnSort<EstateTableRow>>
  private func fiveColumns(_ catalog: TableSortCatalog<EstateTableRow>) ->
    some TableColumnContent<EstateTableRow, TableColumnSort<EstateTableRow>>
  {
    narrowColumns(catalog)
    TableColumn(headers[4], sortUsing: sort(catalog, 4)) { EstateTableCell(cell: $0[4]) }.width(min: 80, ideal: 118)
  }

  @TableColumnBuilder<EstateTableRow, TableColumnSort<EstateTableRow>>
  private func dataColumns(_ catalog: TableSortCatalog<EstateTableRow>) ->
    some TableColumnContent<EstateTableRow, TableColumnSort<EstateTableRow>>
  {
    selectionColumn(catalog)
    TableColumn(headers[1], sortUsing: sort(catalog, 1)) { row in
      EstateTableCell(cell: row[1])
    }.width(min: 64, ideal: 112)
    TableColumn(headers[2], sortUsing: sort(catalog, 2)) { row in
      EstateTableCell(cell: row[2])
    }.width(min: 60, ideal: 108)
    TableColumn(headers[3], sortUsing: sort(catalog, 3)) { row in
      EstateTableCell(cell: row[3])
    }.width(min: 63, ideal: 110)
    TableColumn(headers[4], sortUsing: sort(catalog, 4)) { row in
      EstateTableCell(cell: row[4])
    }.width(min: 74, ideal: 116)
    TableColumn(headers[5], sortUsing: sort(catalog, 5)) { row in
      EstateTableCell(cell: row[5])
    }.width(min: 70, ideal: 105)
  }

  private func selectionColumn(_ catalog: TableSortCatalog<EstateTableRow>) ->
    some TableColumnContent<EstateTableRow, TableColumnSort<EstateTableRow>>
  {
    TableColumn(headers[0], sortUsing: sort(catalog, 0)) { row in
      if let open {
        Button { open(row.id) } label: { firstCell(row) }.buttonStyle(.plain)
      } else { firstCell(row) }
    }.width(min: columnWidths[0] ?? (compact ? 110 : 130), ideal: columnWidths[0].map { $0 + 15 } ?? 178)
  }

  private func sort(_ catalog: TableSortCatalog<EstateTableRow>, _ index: Int) -> TableColumnSort<EstateTableRow> {
    if financialColumns.contains(index) {
      return catalog.decimal(String(index)) { $0[index].rawAmount }
    }
    return catalog.text(String(index)) { $0[index].sortKey ?? $0[index].text }
  }

  private func firstCell(_ row: EstateTableRow) -> some View {
    HStack(spacing: 8) {
      if let icon = row.icon {
        Image(systemName: icon).foregroundStyle(WorkbenchStyle.teal).accessibilityHidden(true)
      }
      EstateTableCell(cell: row[0]).fontWeight(.medium)
    }.frame(maxWidth: .infinity, alignment: .leading)
  }
}

private struct EstateTableCell: View {
  let cell: EstateCell
  @Environment(\.hidesFinancialValues) private var hidden

  var body: some View {
    VStack(alignment: cell.sensitive ? .trailing : .leading, spacing: 2) {
      if let active = cell.pill, !cell.sensitive || !hidden {
        StatusPill(active: active, title: cell.text, tint: cell.pillTint).help(cell.text)
      } else if cell.sensitive {
        HStack(spacing: 8) {
          if let progressLabel = cell.progressLabel, !hidden {
            Text(progressLabel).font(.caption.weight(.semibold))
          }
          LoadingValueLabel(isLoading: cell.loading && !hidden, width: 68, height: 8,
            loadingLabel: L10n.text("Calculating…")) {
            FinancialValue(cell.text).monospacedDigit().foregroundStyle(cell.valueTint ?? .primary)
          }
        }
      } else {
        Text(cell.text).help(cell.text)
      }
      if let progress = cell.progress, !hidden {
        GeometryReader { proxy in
          Capsule().fill(WorkbenchStyle.teal.opacity(0.14))
            .overlay(alignment: .leading) {
              Capsule().fill(WorkbenchStyle.teal).frame(width: proxy.size.width * min(1, max(0, progress)))
            }
        }.frame(height: 5).accessibilityHidden(true)
      }
      if let label = cell.label, !hidden || !cell.sensitive {
        if let tint = cell.labelTint {
          Text(label).font(.caption2.weight(.medium)).foregroundStyle(tint)
            .padding(.horizontal, 5).padding(.vertical, 2)
            .background(tint.opacity(0.11), in: RoundedRectangle(cornerRadius: 4))
            .help(label)
        } else {
          Text(label).font(.caption2).foregroundStyle(.secondary).help(label)
        }
      }
    }
    .lineLimit(1)
    .frame(maxWidth: .infinity, alignment: cell.sensitive ? .trailing : .leading)
  }
}

struct EstateFilterPanel<Filters: View>: View {
  let searchLabel: String
  @Binding var search: String
  var reset: (() -> Void)?
  @ViewBuilder var filters: () -> Filters

  var body: some View {
    Panel {
      ViewThatFits(in: .horizontal) {
        HStack(spacing: 8) { filters(); searchField; resetButton }
        VStack(alignment: .leading, spacing: 8) {
          ScrollView(.horizontal) { HStack(spacing: 8, content: filters) }
          HStack(spacing: 8) { searchField; resetButton }
        }
      }.padding(.horizontal, 14).padding(.vertical, 10)
    }
  }

  private var searchField: some View {
    SearchField(placeholder: searchLabel, value: $search, maxWidth: .infinity)
      .frame(minWidth: 170, minHeight: 28)
  }

  @ViewBuilder private var resetButton: some View {
    if let reset {
      Button(L10n.text("Reset filters"), action: reset)
        .buttonStyle(.plain).foregroundStyle(WorkbenchStyle.teal).fixedSize()
    }
  }
}

struct EstatePropertyScope: View {
  let properties: [RealEstateProperty]
  @Binding var selection: UUID?

  var body: some View {
    let ordered = properties.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    EstateChoice<UUID?>(title: L10n.text("Property"), symbol: "house",
      selection: $selection, values: [nil] + ordered.map { Optional($0.id) }) { id in
        ordered.first { $0.id == id }?.name ?? L10n.text("All properties")
      }
      .accessibilityIdentifier("estate.propertyScope")
  }
}

struct EstateChoice<Value: Hashable>: View {
  let title: String
  let symbol: String
  @Binding var selection: Value
  let values: [Value]
  let label: (Value) -> String

  var body: some View {
    Menu {
      ForEach(values, id: \.self) { value in
        Button { selection = value } label: {
          if value == selection { Label(label(value), systemImage: "checkmark") }
          else { Text(label(value)) }
        }
      }
    } label: {
      SelectionFieldLabel(title: label(selection), symbol: symbol)
    }
    .menuStyle(.borderlessButton).menuIndicator(.hidden)
    .fixedSize()
    .accessibilityLabel(title)
    .accessibilityValue(label(selection))
  }
}



extension View {
  func estateActionStyle() -> some View {
    buttonStyle(.plain).foregroundStyle(WorkbenchStyle.teal).fontWeight(.medium)
  }

  func estatePrimaryActionStyle() -> some View {
    buttonStyle(WorkbenchSolidActionStyle())
  }
}


struct EstateReportValueStyle: LabeledContentStyle {
  func makeBody(configuration: Configuration) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: 8) {
      configuration.label.fixedSize(horizontal: false, vertical: true)
      Spacer(minLength: 2)
      configuration.content.multilineTextAlignment(.trailing)
    }.accessibilityElement(children: .combine)
  }
}
