import AppContracts
import AppInterface
import AppKit
import DesignSystem
import Foundation
import PortfolioCore
import SwiftUI
import UniformTypeIdentifiers

package struct BookingPage: View {
  @ObservedObject package var model: FeatureModel
  @Binding package var scope: BookingJournalScope
  @Binding package var type: String
  package let create: (BookingContext) -> Void
  package let edit: (PortfolioCore.Transaction) -> Void
  package let openDetail: (LedgerDetailTarget) -> Void
  package let duplicate: (String, DocumentStamp) -> Void
  package let onFirstBooking: () -> Void
  package let onImport: () -> Void
  @Environment(\.assetVisibility) private var visibility
  @Environment(\.hidesFinancialValues) private var hidesFinancialValues
  @State private var search = ""
  @State private var filterDates = false
  @State private var from = Date.now.addingTimeInterval(-31_536_000)
  @State private var until = Date.now
  @State private var selection: Set<String> = []
  @State private var order = [
    TableColumnSort<PortfolioCore.Transaction>.text("date", { $0.date }).reversedOrder
  ]
  @State private var deletion: PendingDeletion?

  private struct PendingDeletion {
    let ids: Set<String>
    let affectedCount: Int
    let stamp: DocumentStamp

    var counterpartCount: Int { affectedCount - ids.count }
  }

  package var body: some View {
    let document = model.document
    let stamp = DocumentStamp(model)
    let journal = BookingJournal(document)
    let dates = filterDates ? WorkbenchFormat.iso(from)...WorkbenchFormat.iso(until) : nil
    let rows = journal.rows(
      scope: scope, kind: type, dates: dates, search: search,
      includeFinancialDetails: !hidesFinancialValues)
    let ordered = sortedTableRows(
      rows, using: currentBookingSortOrder(order, document: document),
      hidingFinancialValues: hidesFinancialValues)
    let selected = visibleBookingSelection(selection, rows: ordered)
    PageTitle(
      title: L10n.text("Transactions"),
      subtitle: L10n.text("Deposits, purchases, sales and other transactions.")
    ) {
      if let target = scope.target, let owner = target.resolve(in: document) {
        Button(owner.detailLabel) { openDetail(target) }
      }
      if document.accounts.isEmpty && document.portfolios.isEmpty {
        Button(action: onFirstBooking) {
          Label(L10n.text("Create account"), systemImage: "building.columns")
        }.buttonStyle(.borderedProminent)
      } else {
        Button {
          create(BookingContext(owner: scope.target, type: bookingCreationType(type)))
        } label: {
          Label(L10n.text("Record Transaction"), systemImage: "plus")
        }.buttonStyle(.borderedProminent)
      }
    }
    Panel {
      VStack(alignment: .leading, spacing: 9) {
        PanelTitle(
          title: L10n.text("Transaction Journal"),
          subtitle: L10n.text("%@ visible transactions", String(rows.count))
        ) {
          MoreActionsMenu(L10n.text("More actions for %@", L10n.text("Transaction Journal"))) {
            Menu(L10n.text("Export")) {
              Button(L10n.text("Current view as CSV …")) {
                export(ordered, document: document, filename: "Buchungsansicht.csv")
              }.disabled(ordered.isEmpty)
              Button(L10n.text("Selection as CSV …")) {
                export(selected, document: document, filename: "Buchungsauswahl.csv")
              }.disabled(selected.isEmpty)
            }
          }.disabled(rows.isEmpty)
        }.padding([.top, .horizontal], 14)
        filters(document).padding(.horizontal, 14)
        if filterDates {
          HStack {
            DatePicker(
              L10n.text("From"), selection: $from, in: ...until, displayedComponents: .date)
            DatePicker(L10n.text("To"), selection: $until, in: from..., displayedComponents: .date)
          }.padding(.horizontal, 14)
        }
        if !selected.isEmpty {
          selectionBar(selected, journal: journal, stamp: stamp).padding(.horizontal, 14)
        }
        if rows.isEmpty {
          if document.transactions.isEmpty {
            EmptyPanel(
              title: L10n.text("No transactions yet"),
              message: L10n.text("Add a transaction or review your statements in Import."),
              symbol: "list.bullet.rectangle"
            ) {
              Button(L10n.text("Import data"), action: onImport)
            }
          } else {
            EmptyPanel(
              title: L10n.text("No matching transactions"),
              message: L10n.text("Change your search or reset the filters."),
              symbol: "list.bullet.rectangle"
            ) {
              Button(L10n.text("Reset filters"), action: resetFilters)
            }
          }
        } else {
          WorkbenchColumns(
            minimumPrimaryWidth: 650, secondaryWidth: selected.count == 1 ? 290 : 0,
            spacing: selected.count == 1 ? 14 : 0
          ) {
            BookingTable(
              rows: rows, document: document, selection: $selection, order: $order,
              counterpartNames: journal.counterpartNames(for: rows),
              duplicate: { duplicate($0, stamp) }, edit: edit, compact: selected.count == 1
            )
            .accessibilityHint(L10n.text("Use Shift or Command to select multiple transactions."))
            if selected.count == 1, let row = selected.first {
              TransactionInspector(transaction: row, document: document, edit: edit)
            } else {
              Color.clear.frame(width: 0, height: 0)
            }
          }

        }
      }
    }
    .onChange(of: hidesFinancialValues) { _, hidden in
      if hidden { search = "" }
    }
    .onChange(of: rows.map(\.id)) { _, visible in selection.formIntersection(visible) }
    .onChange(of: scope.exists(in: document), initial: true) { _, exists in
      if !exists { scope = .all }
    }
    .confirmationDialog(
      L10n.text("Delete selected transactions?"),
      isPresented: Binding(get: { deletion != nil }, set: { if !$0 { deletion = nil } }),
      titleVisibility: .visible, presenting: deletion
    ) { pending in
      Button(L10n.text("Delete"), role: .destructive) {
        if model.deleteTransactions(
          pending.ids, expectedIdentity: pending.stamp.identity,
          expectedRevision: pending.stamp.revision)
        {
          selection = []
        }
      }
      Button(L10n.text("Cancel"), role: .cancel) {}
    } message: { pending in
      Text(deletionMessage(pending))
    }
  }

  private func resetFilters() {
    search = ""
    scope = .all
    type = ""
    filterDates = false
  }

  @ViewBuilder private func filters(_ document: PortfolioDocument) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      SearchField(
        placeholder: hidesFinancialValues
          ? L10n.text("Name or ISIN") : L10n.text("Search transactions …"),
        value: $search, maxWidth: .infinity)
      ViewThatFits(in: .horizontal) {
        HStack(alignment: .top, spacing: 16) {
          scopeFilter(document).frame(minWidth: 280, idealWidth: 420, maxWidth: .infinity)
          kindFilter(document).frame(width: 220)
          periodFilter.frame(width: 190)
        }
        VStack(alignment: .leading, spacing: 12) {
          scopeFilter(document)
          HStack(alignment: .top, spacing: 16) {
            kindFilter(document)
            periodFilter
          }
        }
      }
    }
  }

  private func scopeFilter(_ document: PortfolioDocument) -> some View {
    VStack(alignment: .leading, spacing: 5) {
      Text(L10n.text("Accounts & Portfolios")).font(.caption).foregroundStyle(.secondary)
      BookingScopePicker(document: document, scope: $scope)
    }
  }

  private var periodFilter: some View {
    VStack(alignment: .leading, spacing: 5) {
      Text(L10n.text("Period")).font(.caption).foregroundStyle(.secondary)
      Picker(L10n.text("Period"), selection: $filterDates) {
        Text(L10n.text("Entire period")).tag(false)
        Text(L10n.text("Custom period")).tag(true)
      }.labelsHidden().controlSize(.regular).frame(height: 32)
    }
  }

  private func kindFilter(_ document: PortfolioDocument) -> some View {
    VStack(alignment: .leading, spacing: 5) {
      Text(L10n.text("Transaction type")).font(.caption).foregroundStyle(.secondary)
      Picker(L10n.text("Type"), selection: $type) {
        Text(L10n.text("All")).tag("")
        Section(L10n.text("Transaction groups")) {
          ForEach(BookingKindGroup.allCases) { group in Text(group.title).tag(group.rawValue) }
        }
        Section(L10n.text("Individual transaction types")) {
          let kinds = Set(document.transactions.map(\.type)).sorted {
            bookingLabel($0) < bookingLabel($1)
          }
          if bookingCreationType(type) != nil && !kinds.contains(type) {
            Text(bookingLabel(type)).tag(type)
          }
          ForEach(kinds, id: \.self) { Text(bookingLabel($0)).tag($0) }
        }
      }.labelsHidden().controlSize(.regular).frame(height: 32)
    }
  }

  private func selectionBar(
    _ rows: [PortfolioCore.Transaction], journal: BookingJournal, stamp: DocumentStamp
  ) -> some View {
    HStack {
      Label(L10n.text("%@ selected", String(rows.count)), systemImage: "checkmark.circle")
        .font(.caption).foregroundStyle(.secondary)
      Spacer()
      Button(L10n.text("Clear selection")) { selection = [] }.buttonStyle(.link)
      if let row = rows.first, rows.count == 1 {
        let supported = BookingCopyDraft.supports(row, in: model.document)
        Button(L10n.text("Duplicate …")) { duplicate(row.id, stamp) }
          .disabled(!supported)
          .help(
            supported
              ? L10n.text("Open as new draft")
              : L10n.text(
                "Only simple account transactions without a counterpart, additional amounts or an investment plan"
              ))
        if row.ownerType == "portfolio", row.crossEntryId == nil,
          ["DELIVERY_INBOUND", "DELIVERY_OUTBOUND"].contains(row.type)
        {
          DeliveryReversalButton(model: model, row: row).id(row.id)
        }
      }
      Button(role: .destructive) {
        let ids = Set(rows.map(\.id))
        deletion = PendingDeletion(
          ids: ids, affectedCount: journal.affectedRows(deleting: ids).count,
          stamp: DocumentStamp(model))
      } label: {
        Label(L10n.text("Delete selection …"), systemImage: "trash")
      }
    }
  }

  private func deletionMessage(_ pending: PendingDeletion) -> String {
    if pending.counterpartCount == 0 {
      return L10n.text("Selected transactions to delete: %@", String(pending.ids.count))
    }
    return
      L10n.text(
        "Transactions to delete: %@ selected and %@ associated counterparts.",
        String(pending.ids.count), String(pending.counterpartCount))
  }

  private func export(
    _ rows: [PortfolioCore.Transaction], document: PortfolioDocument, filename: String
  ) {
    guard !rows.isEmpty else { return }
    let panel = NSSavePanel()
    panel.allowedContentTypes = [.commaSeparatedText]
    panel.nameFieldStringValue = filename
    guard panel.runModal() == .OK, let url = panel.url else { return }
    do {
      try exportBookingRows(rows, document: document).write(
        to: url, atomically: true, encoding: .utf8)
      model.status = L10n.text("Transactions exported: %@", String(rows.count))
    } catch { model.error = error.localizedDescription }
  }

  package init(
    model: FeatureModel, scope: Binding<BookingJournalScope>, type: Binding<String>,
    create: @escaping (BookingContext) -> Void, edit: @escaping (PortfolioCore.Transaction) -> Void,
    openDetail: @escaping (LedgerDetailTarget) -> Void,
    duplicate: @escaping (String, DocumentStamp) -> Void, onFirstBooking: @escaping () -> Void,
    onImport: @escaping () -> Void, initialSelection: Set<String> = []
  ) {
    self.model = model
    self._scope = scope
    self._type = type
    self.create = create
    self.edit = edit
    self.openDetail = openDetail
    self.duplicate = duplicate
    self.onFirstBooking = onFirstBooking
    self.onImport = onImport
    _selection = State(initialValue: initialSelection)
  }
}
