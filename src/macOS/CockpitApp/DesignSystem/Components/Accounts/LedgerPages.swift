import AppContracts
import AppInterface
import Foundation
import PortfolioCore
import PortfolioMarketData
import SwiftUI

package struct SearchField: View {
  package let placeholder: String
  @Binding package var value: String
  package var maxWidth: CGFloat = 290
  package var body: some View {
    HStack(spacing: 5) {
      Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
      TextField(placeholder, text: $value).textFieldStyle(.plain)
      if !value.isEmpty {
        Button {
          value = ""
        } label: {
          Image(systemName: "xmark.circle.fill")
        }
        .buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel(
          L10n.text("Clear search"))
      }
    }.padding(6).background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 6))
      .frame(minWidth: 135, idealWidth: 220, maxWidth: maxWidth)
  }

  package init(placeholder: String, value: Binding<String>, maxWidth: CGFloat = 290) {
    self.placeholder = placeholder
    self._value = value
    self.maxWidth = maxWidth
  }
}

package struct EditButton: View {
  package let label: String
  package let action: () -> Void
  package var body: some View {
    Button(action: action) { Image(systemName: "pencil") }.buttonStyle(.borderless).help(label)
      .accessibilityLabel(label)
  }

  package init(label: String, action: @escaping () -> Void) {
    self.label = label
    self.action = action
  }
}

package func tableHeight(_ count: Int, rowHeight: CGFloat = 30, maxHeight: CGFloat = 490) -> CGFloat
{
  min(maxHeight, max(68, CGFloat(count) * rowHeight + 35))
}

package struct BookingTable: View {
  package static var loadingColumns: [String] {
    [L10n.text("Date"), L10n.text("Transaction type"), L10n.text("Account / Portfolio"),
      L10n.text("Security"), L10n.text("Shares"), L10n.text("Amount")]
  }

  @Environment(\.hidesFinancialValues) private var hidesFinancialValues
  package let rows: [PortfolioCore.Transaction]
  package let document: PortfolioDocument
  package var compact = false
  private let showsActionColumnTitle: Bool
  private let minimumHeight: CGFloat
  package var selection: Binding<Set<String>>? = nil
  package var order: Binding<[TableColumnSort<PortfolioCore.Transaction>]>? = nil
  package var counterpartNames: [String: String] = [:]
  package var duplicate: ((String) -> Void)? = nil
  package let edit: (PortfolioCore.Transaction) -> Void
  @State private var localSelection: Set<String> = []
  @State private var localSortOrder = [
    TableColumnSort<PortfolioCore.Transaction>.text("date", { $0.date }).reversedOrder
  ]

  package var body: some View {
    let owners = LedgerOwnerNames(document)
    let securities = Dictionary(
      document.securities.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
    let sort = order ?? $localSortOrder
    Table(
      sortedTableRows(
        rows, using: currentBookingSortOrder(sort.wrappedValue, document: document),
        hidingFinancialValues: hidesFinancialValues), selection: selection ?? $localSelection,
      sortOrder: sort
    ) {
      TableColumn(L10n.text("Date"), sortUsing: .text("date", { $0.date })) { row in
        let time = WorkbenchFormat.transactionTime(row.date)
        VStack(alignment: .leading, spacing: 2) {
          Text(WorkbenchFormat.dayLabel(row.date))
          if !time.isEmpty {
            Text(time).font(.caption2).foregroundStyle(.secondary).lineLimit(1).help(time)
          }
        }.monospacedDigit()
      }.width(min: 73, ideal: compact ? 78 : 90)
      TableColumn(
        L10n.text("Transaction type"), sortUsing: .text("type", { bookingLabel($0.type) })
      ) { row in Text(bookingLabel(row.type)) }.width(
        min: 80, ideal: compact ? 90 : 125)
      TableColumn(L10n.text("Account / Portfolio"), sortUsing: .text("owner", { owners[$0] })) {
        row in
        VStack(alignment: .leading, spacing: 2) {
          Text(owners[row] ?? "—").lineLimit(1)
          if let counterpart = counterpartNames[row.id] {
            Text(counterpart).font(.caption2).foregroundStyle(.secondary)
              .lineLimit(1).help(L10n.text("Counterpart account or portfolio: %@", counterpart))
              .accessibilityLabel(L10n.text("Counterpart account or portfolio %@", counterpart))
          }
        }
      }.width(min: 90, ideal: compact ? 105 : 135)
      TableColumn(
        L10n.text("Security"),
        sortUsing: .text("security", { $0.securityId.flatMap { securities[$0] } })
      ) { row in
        VStack(alignment: .leading, spacing: 2) {
          Text(row.securityId.flatMap { securities[$0] } ?? "—").lineLimit(1)
          if !hidesFinancialValues, let note = row.note, !note.isEmpty {
            Text(note).font(.caption2).foregroundStyle(.secondary).lineLimit(1).help(note)
          }
        }
      }.width(min: 112, ideal: compact ? 125 : 210)
      TableColumn(
        L10n.text("Shares"), sortUsing: .decimal("shares", financial: false, { $0.shares })
      ) { row in
        Text(WorkbenchFormat.decimal(row.shares) == 0 ? "—" : WorkbenchFormat.number(row.shares))
          .monospacedDigit()
      }.width(min: 55, ideal: compact ? 55 : 72)
      TableColumn(L10n.text("Amount"), sortUsing: .decimal("amount", { $0.amount })) { row in
        FinancialValue(WorkbenchFormat.money(row.amount, row.currency))
          .monospacedDigit().fontWeight(.medium)
      }.width(min: 83, ideal: compact ? 95 : 110)
      TableColumn(showsActionColumnTitle ? L10n.text("Actions") : " ") { row in
        MoreActionsMenu(
          L10n.text("More actions for %@", L10n.text("Transaction")), filled: true, usesGlass: false
        ) {
          Button(L10n.text("Edit transaction")) { edit(row) }
          if let duplicate, BookingCopyDraft.supports(row, in: document) {
            Button(L10n.text("Duplicate transaction …")) { duplicate(row.id) }
          }
        }
        .frame(maxWidth: .infinity, alignment: .center)
      }.width(showsActionColumnTitle ? 60 : 34)
    }
    .contextMenu(forSelectionType: String.self) { ids in
      if ids.count == 1, let row = rows.first(where: { ids.contains($0.id) }) {
        Button(L10n.text("Edit transaction")) { edit(row) }
        if let duplicate, BookingCopyDraft.supports(row, in: document) {
          Button(L10n.text("Duplicate transaction …")) { duplicate(row.id) }
        }
      }
    } primaryAction: { ids in
      if ids.count == 1, let row = rows.first(where: { ids.contains($0.id) }) { edit(row) }
    }
    .tableStyle(.inset(alternatesRowBackgrounds: true))
    .frame(height: max(minimumHeight, tableHeight(rows.count, rowHeight: 36)))
  }

  package init(
    rows: [PortfolioCore.Transaction], document: PortfolioDocument,
    selection: Binding<Set<String>>? = nil,
    order: Binding<[TableColumnSort<PortfolioCore.Transaction>]>? = nil,
    counterpartNames: [String: String] = [:], duplicate: ((String) -> Void)? = nil,
    edit: @escaping (PortfolioCore.Transaction) -> Void, compact: Bool = false,
    showsActionColumnTitle: Bool = false, minimumHeight: CGFloat = 0
  ) {
    self.rows = rows
    self.document = document
    self.selection = selection
    self.order = order
    self.counterpartNames = counterpartNames
    self.duplicate = duplicate
    self.edit = edit
    self.compact = compact
    self.showsActionColumnTitle = showsActionColumnTitle
    self.minimumHeight = minimumHeight
  }
}
