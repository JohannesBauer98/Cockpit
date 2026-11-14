import PaymentsState
import AppContracts
import DesktopComponents
import Foundation
import PortfolioCore
import SwiftUI

struct PaymentMatrixTable: View {
  static let pageSize = 6

  let matrix: PaymentMatrix
  let periods: [PaymentPeriod]
  let currency: String
  let securities: [Security]
  let onSecurity: (String) -> Void
  @Environment(\.hidesFinancialValues) private var hidesFinancialValues

  @State private var order: [TableColumnSort<Row>] = []
  @State private var privateOrder: [TableColumnSort<Row>] = []

  private struct Row: Identifiable {
    // The summary has a separate identity from every investment, including retired assets.
    let id: PaymentMatrix.Vehicle?
    let name: String
    let cells: [String: PaymentCell]
    let total: PaymentCell
    var isSummary: Bool { id == nil }
  }

  var body: some View {
    let sorting = hidesFinancialValues ? $privateOrder : $order
    let catalog = TableSortCatalog<Row>()
    let assetSort = catalog.text("asset", { $0.name })
    let totalSort = catalog.decimal(
      "total", { $0.total.decimal.map { NSDecimalNumber(decimal: $0).stringValue } })
    let periodSorts = periods.map { period in
      catalog.decimal(
        period.id,
        { ($0.cells[period.id] ?? .zero).decimal.map { NSDecimalNumber(decimal: $0).stringValue } })
    }
    let assets = matrix.rows.map {
      Row(id: $0.id, name: $0.displayName, cells: $0.cells, total: $0.total)
    }
    // Sort investments only, so the reporting-period summary always remains first.
    let rows =
      [Row(id: nil, name: L10n.text("Total"), cells: matrix.totals, total: matrix.total)]
      + sortedTableRows(
        assets, using: catalog.resolve(sorting.wrappedValue),
        hidingFinancialValues: hidesFinancialValues)
    nativeTable(
      rows, sorting: sorting, assetSort: assetSort, totalSort: totalSort, periodSorts: periodSorts
    )
    .tableStyle(.inset(alternatesRowBackgrounds: true))
    .frame(height: tableHeight(rows.count, rowHeight: 44))
  }

  // Conditional column builders and TableColumnForEach require macOS 14.4.
  // Build the six page shapes as views to retain the macOS 14.0 deployment target.
  @ViewBuilder private func nativeTable(
    _ rows: [Row], sorting: Binding<[TableColumnSort<Row>]>,
    assetSort: TableColumnSort<Row>, totalSort: TableColumnSort<Row>,
    periodSorts: [TableColumnSort<Row>]
  ) -> some View {
    switch periods.count {
    case 1:
      Table(rows, sortOrder: sorting) {
        assetColumn(sort: assetSort)
        periodColumn(at: 0, sorts: periodSorts)
        totalColumn(sort: totalSort)
      }
    case 2:
      Table(rows, sortOrder: sorting) {
        assetColumn(sort: assetSort)
        periodColumn(at: 0, sorts: periodSorts)
        periodColumn(at: 1, sorts: periodSorts)
        totalColumn(sort: totalSort)
      }
    case 3:
      Table(rows, sortOrder: sorting) {
        assetColumn(sort: assetSort)
        periodColumn(at: 0, sorts: periodSorts)
        periodColumn(at: 1, sorts: periodSorts)
        periodColumn(at: 2, sorts: periodSorts)
        totalColumn(sort: totalSort)
      }
    case 4:
      Table(rows, sortOrder: sorting) {
        assetColumn(sort: assetSort)
        periodColumn(at: 0, sorts: periodSorts)
        periodColumn(at: 1, sorts: periodSorts)
        periodColumn(at: 2, sorts: periodSorts)
        periodColumn(at: 3, sorts: periodSorts)
        totalColumn(sort: totalSort)
      }
    case 5:
      Table(rows, sortOrder: sorting) {
        assetColumn(sort: assetSort)
        periodColumn(at: 0, sorts: periodSorts)
        periodColumn(at: 1, sorts: periodSorts)
        periodColumn(at: 2, sorts: periodSorts)
        periodColumn(at: 3, sorts: periodSorts)
        periodColumn(at: 4, sorts: periodSorts)
        totalColumn(sort: totalSort)
      }
    case 6:
      Table(rows, sortOrder: sorting) {
        assetColumn(sort: assetSort)
        periodColumn(at: 0, sorts: periodSorts)
        periodColumn(at: 1, sorts: periodSorts)
        periodColumn(at: 2, sorts: periodSorts)
        periodColumn(at: 3, sorts: periodSorts)
        periodColumn(at: 4, sorts: periodSorts)
        periodColumn(at: 5, sorts: periodSorts)
        totalColumn(sort: totalSort)
      }
    default:
      Table(rows, sortOrder: sorting) {
        assetColumn(sort: assetSort)
        totalColumn(sort: totalSort)
      }
    }
  }

  private func assetColumn(sort: TableColumnSort<Row>)
    -> some TableColumnContent<Row, TableColumnSort<Row>>
  {
    TableColumn(L10n.text("Asset"), sortUsing: sort) { row in
      asset(row)
    }.width(min: 250, ideal: 300)
  }

  private func totalColumn(sort: TableColumnSort<Row>)
    -> some TableColumnContent<Row, TableColumnSort<Row>>
  {
    TableColumn(L10n.text("Total", key: "report.sum"), sortUsing: sort) { row in
      FinancialValue(row.total.formatted(currency))
        .monospacedDigit().fontWeight(.semibold)
        .frame(maxWidth: .infinity, alignment: .trailing)
        .accessibilityLabel(
          hidesFinancialValues
            ? L10n.text("Total hidden")
            : L10n.text("Total %@", row.total.formatted(currency)))
    }.width(min: 90, ideal: 100)
  }

  private func periodColumn(at index: Int, sorts: [TableColumnSort<Row>])
    -> some TableColumnContent<Row, TableColumnSort<Row>>
  {
    let period = periods[index]
    return TableColumn(period.label, sortUsing: sorts[index]) { row in
      let cell = row.cells[period.id] ?? .zero
      let formatted = cell.formatted(currency)
      let showsDash = !hidesFinancialValues && cell == .zero
      FinancialValue(showsDash ? "—" : formatted)
        .monospacedDigit()
        .fontWeight(row.isSummary ? .semibold : .regular)
        .foregroundStyle(showsDash ? .secondary : .primary)
        .frame(maxWidth: .infinity, alignment: .trailing)
        .accessibilityLabel(
          hidesFinancialValues
            ? L10n.text("%@, value hidden", period.label)
            : "\(period.label), \(formatted)")
    }.width(min: 75, ideal: 80)
  }

  private func security(for row: Row) -> Security? {
    guard case .asset(let id) = row.id else { return nil }
    return securities.first { $0.id == id }
  }

  @ViewBuilder private func asset(_ row: Row) -> some View {
    Group {
      if let security = security(for: row) {
        Button {
          onSecurity(security.id)
        } label: {
          HStack(spacing: 8) {
            SymbolTile(name: security.name, code: security.ticker)
            Text(row.name).fontWeight(.medium)
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
              .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
              .accessibilityHidden(true)
          }
          .contentShape(Rectangle())
        }.buttonStyle(.plain)
      } else {
        HStack(spacing: 8) {
          if !row.isSummary {
            Image(systemName: row.id == .retired ? "archivebox" : "building.columns")
              .foregroundStyle(WorkbenchStyle.teal)
              .frame(width: 34, height: 34).accessibilityHidden(true)
          }
          Text(row.name).fontWeight(row.isSummary ? .semibold : .medium)
        }
      }
    }
    .lineLimit(1).help(row.name)
    .frame(maxWidth: .infinity, minHeight: 34, alignment: .leading)
  }
}
