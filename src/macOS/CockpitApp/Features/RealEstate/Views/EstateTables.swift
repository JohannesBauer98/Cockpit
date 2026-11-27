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

  var body: some View {
    Panel {
      VStack(alignment: .leading, spacing: 0) {
        PanelTitle(title, subtitle).padding(WorkbenchStyle.panelInset)
        if loading {
          ReportTableLoading(titles: headers.count == 6 ? headers + [L10n.text("Actions")] : headers,
            rowCount: 4, rowHeight: 36)
        } else if rows.isEmpty {
          Text(L10n.text("No matching records")).foregroundStyle(.secondary)
            .padding([.horizontal, .bottom], WorkbenchStyle.panelInset)
        } else {
          table
            .frame(height: tableHeight(rows.count, rowHeight: 36))
            .accessibilityLabel(title)
        }
      }
    }
  }

  private var table: some View {
    Group {
      if headers.count == 7 {
        SortableTable(rows, selection: selection ?? .constant(nil)) { catalog in
          dataColumns(catalog)
          TableColumn(headers[6], sortUsing: sort(catalog, 6)) { row in
            EstateTableCell(cell: row[6])
          }.width(min: 86, ideal: 132)
        }
      } else if headers.count == 4 && actions == nil {
        SortableTable(rows, selection: selection ?? .constant(nil)) { catalog in
          selectionColumn(catalog)
          TableColumn(headers[1], sortUsing: sort(catalog, 1)) { EstateTableCell(cell: $0[1]) }.width(min: 70, ideal: 100)
          TableColumn(headers[2], sortUsing: sort(catalog, 2)) { EstateTableCell(cell: $0[2]) }.width(min: 70, ideal: 100)
          TableColumn(headers[3], sortUsing: sort(catalog, 3)) { EstateTableCell(cell: $0[3]) }.width(min: 90, ideal: 125)
        }
      } else {
        SortableTable(rows, selection: selection ?? .constant(nil)) { catalog in
          dataColumns(catalog)
          TableColumn(L10n.text("Actions")) { row in
            if let actions { actions(row.id) }
          }.width(52)
        }
      }
    }
    .tableStyle(.inset(alternatesRowBackgrounds: true))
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
    }.width(min: compact ? 110 : 130, ideal: 178)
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
      if cell.sensitive {
        LoadingValueLabel(isLoading: cell.loading && !hidden, width: 68, height: 8,
          loadingLabel: L10n.text("Calculating…")) {
          FinancialValue(cell.text).monospacedDigit()
        }
      } else if let active = cell.pill {
        StatusPill(active: active, title: cell.text).help(cell.text)
      } else {
        Text(cell.text).help(cell.text)
      }
      if let label = cell.label, !hidden || !cell.sensitive {
        Text(label).font(.caption2).foregroundStyle(.secondary).help(label)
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



struct EstateForecastYears: View {
  let years: [RealEstatePlanYear]
  let selectedYear: String
  let currency: String
  var basis: EstateCashBasis = .before
  var loading = false
  let select: (String) -> Void

  var body: some View {
    let selection = Binding<String?>(
      get: { selectedYear },
      set: { if let year = $0 { select(year) } })
    Panel {
      VStack(alignment: .leading, spacing: 0) {
        PanelTitle(L10n.text("Annual values"), L10n.text("Choose a year to inspect its calculation."))
          .padding(WorkbenchStyle.panelInset)
        if loading {
          ReportTableLoading(titles: ["Year", "Effective rent", "Outstanding debt",
            basis == .after ? "After estimated taxes" : "Cash flow before tax"].map { L10n.text($0) },
            rowCount: 4, rowHeight: basis == .compare ? 40 : 29, maxHeight: 185)
        } else {
          annualTable(selection)
        }
      }
    }
  }

  private func annualTable(_ selection: Binding<String?>) -> some View {
    SortableTable(years, selection: selection) { catalog in
      TableColumn(L10n.text("Year"), sortUsing: catalog.text("year") { $0.id }) { year in
        Button(year.id) { select(year.id) }
          .buttonStyle(.plain)
          .fontWeight(year.id == selectedYear ? .semibold : .regular)
      }.width(min: 60, ideal: 105)
      TableColumn(L10n.text("Effective rent"), sortUsing: catalog.decimal("rent") { decimal($0.rent) }) { year in
        amount(year.rent)
      }.width(min: 82, ideal: 140)
      TableColumn(L10n.text("Outstanding debt"), sortUsing: catalog.decimal("debt") { decimal($0.debt) }) { year in
        amount(year.debt)
      }.width(min: 82, ideal: 140)
      TableColumn(L10n.text(basis == .after ? "After estimated taxes" : "Cash flow before tax"),
        sortUsing: catalog.decimal("cashFlow") { decimal(basis == .after ? $0.cashAfterTax : $0.cashFlow) }) { year in
        VStack(alignment: .trailing, spacing: 2) {
          amount(basis == .after ? year.cashAfterTax : year.cashFlow, showsLoss: true)
          if basis == .compare {
            amount(year.cashAfterTax, showsLoss: true)
              .font(.caption).accessibilityLabel(L10n.text("After estimated taxes"))
          }
        }
      }.width(min: 122, ideal: 170)
    }
    .tableStyle(.inset(alternatesRowBackgrounds: true))
    .frame(height: tableHeight(years.count, rowHeight: basis == .compare ? 40 : 29, maxHeight: 185))
    .accessibilityLabel(L10n.text("Annual values"))
  }

  private func amount(_ value: Decimal?, showsLoss: Bool = false) -> some View {
    FinancialValue(estateForecastMoney(value, currency))
      .monospacedDigit()
      .foregroundStyle(showsLoss && (value ?? 0) < 0 ? WorkbenchStyle.negative : Color.primary)
      .frame(maxWidth: .infinity, alignment: .trailing)
  }

  private func decimal(_ value: Decimal?) -> String? {
    value.map { NSDecimalNumber(decimal: $0).stringValue }
  }
}

func estateForecastMoney(_ value: Decimal?, _ currency: String) -> String {
  guard let value else { return "—" }
  return value.formatted(.currency(code: currency).precision(.fractionLength(0)).locale(WorkbenchFormat.locale))
}


extension View {
  func estateActionStyle() -> some View {
    buttonStyle(.plain).foregroundStyle(WorkbenchStyle.teal).fontWeight(.medium)
  }

  func estatePrimaryActionStyle() -> some View {
    buttonStyle(WorkbenchSolidActionStyle())
  }
}


struct EstatePlanningSegments<Value: Hashable>: View {
  let title: String
  @Binding var selection: Value
  let values: [Value]
  let label: (Value) -> String

  var body: some View {
    HStack(spacing: 2) {
      ForEach(values, id: \.self) { value in
        let active = selection == value
        Button { selection = value } label: {
          Text(label(value))
            .font(.subheadline.weight(active ? .semibold : .regular))
            .foregroundStyle(active ? WorkbenchStyle.teal : Color.secondary)
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(active ? WorkbenchStyle.panel : Color.clear, in: RoundedRectangle(cornerRadius: 5))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(active ? .isSelected : [])
      }
    }
    .padding(3)
    .background(WorkbenchStyle.teal.opacity(0.07), in: RoundedRectangle(cornerRadius: 7))
    .overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(WorkbenchStyle.panelBorder) }
    .accessibilityElement(children: .contain)
    .accessibilityLabel(title)
    .fixedSize()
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
