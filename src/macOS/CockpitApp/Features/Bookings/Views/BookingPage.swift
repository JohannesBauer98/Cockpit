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
  @Environment(\.hidesFinancialValues) private var hidesFinancialValues
  @State private var search = ""
  @State private var showsKinds = false
  @State private var dateRange: ClosedRange<Date>?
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
    let dates = dateRange.map {
      WorkbenchFormat.iso($0.lowerBound)...WorkbenchFormat.iso($0.upperBound)
    }
    let rows = journal.rows(
      scope: scope, kind: type, dates: dates, search: search,
      includeFinancialDetails: !hidesFinancialValues)
    let ordered = sortedTableRows(
      rows, using: currentBookingSortOrder(order, document: document),
      hidingFinancialValues: hidesFinancialValues)
    let selected = visibleBookingSelection(selection, rows: ordered)
    let inspected = selected.count == 1 ? selected.first : nil
    let minimumPaneHeight: CGFloat = inspected == nil ? 0 : 400
    let inspectorHeight = max(minimumPaneHeight, tableHeight(rows.count, rowHeight: 36))
    journalHeading(document, count: rows.count)
    Panel {
      VStack(alignment: .leading, spacing: 9) {
        filters(document, ordered: ordered, selected: selected)
        if !selected.isEmpty {
          selectionBar(selected, journal: journal, stamp: stamp)
        }
      }
      .padding(.horizontal, 14).padding(.vertical, 10)
    }
    Group {
      if rows.isEmpty {
        Panel {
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
        }
      } else {
        WorkbenchColumns(
          minimumPrimaryWidth: 641, secondaryWidth: inspected == nil ? 0 : 338,
          spacing: inspected == nil ? 0 : WorkbenchStyle.pageSpacing
        ) {
          Panel {
            BookingTable(
              rows: rows, document: document, selection: $selection, order: $order,
              counterpartNames: journal.counterpartNames(for: rows),
              duplicate: { duplicate($0, stamp) }, edit: edit, compact: inspected != nil,
              showsActionColumnTitle: true,
              minimumHeight: minimumPaneHeight
            )
            .accessibilityHint(L10n.text("Use Shift or Command to select multiple transactions."))
          }
          if let inspected {
            TransactionInspector(transaction: inspected, document: document, scrolls: true, edit: edit)
              .frame(height: inspectorHeight)
              .id(inspected.id)
          } else {
            Color.clear.frame(width: 0, height: 0).accessibilityHidden(true)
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

  private func journalHeading(_ document: PortfolioDocument, count: Int) -> some View {
    let heading = HStack(spacing: 10) {
      Text(L10n.text("Transactions"))
        .font(.system(size: 26, weight: .semibold)).tracking(-0.5)
        .accessibilityAddTraits(.isHeader)
      Text(count == 1 ? L10n.text("1 transaction")
        : L10n.text("%@ transactions", count.formatted(.number.locale(AppLanguage.current.locale))))
        .font(.caption.weight(.medium)).foregroundStyle(.secondary)
        .padding(.horizontal, 8).padding(.vertical, 4)
        .background(.quaternary, in: Capsule())
        .accessibilityIdentifier("journal.result-count")
    }
    let actions = HStack {
      if let target = scope.target, let owner = target.resolve(in: document) {
        Button(owner.detailLabel) { openDetail(target) }
      }
      if document.accounts.isEmpty && document.portfolios.isEmpty {
        Button(action: onFirstBooking) {
          Label(L10n.text("Create account"), systemImage: "building.columns")
        }.cockpitProminentButtonStyle()
      } else {
        Button {
          create(BookingContext(owner: scope.target, type: bookingCreationType(type)))
        } label: {
          Label(L10n.text("Record Transaction"), systemImage: "plus")
        }.cockpitProminentButtonStyle()
      }
    }
    return ViewThatFits(in: .horizontal) {
      HStack(spacing: 12) {
        heading
        Spacer(minLength: 12)
        actions
      }
      VStack(alignment: .leading, spacing: 8) {
        heading
        actions
      }
    }
    .accessibilityElement(children: .contain)
  }

  private func resetFilters() {
    search = ""
    scope = .all
    type = ""
    dateRange = nil
  }

  private var hasActiveFilters: Bool {
    scope != .all || !type.isEmpty || dateRange != nil || !WorkbenchFormat.trimmed(search).isEmpty
  }

  private var journalSearch: some View {
    SearchField(
      placeholder: hidesFinancialValues
        ? L10n.text("Name or ISIN") : L10n.text("Search transactions …"),
      value: $search, maxWidth: .infinity
    ).frame(minWidth: 220, minHeight: 30)
  }

  private func filters(
    _ document: PortfolioDocument, ordered: [PortfolioCore.Transaction],
    selected: [PortfolioCore.Transaction]
  ) -> some View {
    let scopePicker = BookingScopePicker(document: document, scope: $scope)
    let kinds = kindFilter(document)
    let period = BookingPeriodFilter(range: $dateRange)
    let actions = HStack(spacing: 8) {
      if hasActiveFilters {
        Button(L10n.text("Reset filters"), action: resetFilters)
          .buttonStyle(.plain).foregroundStyle(WorkbenchStyle.teal)
          .fixedSize()
          .accessibilityIdentifier("journal.reset-filters")
      }
      journalExportMenu(document, ordered: ordered, selected: selected)
    }
    let filterFields = HStack(spacing: 8) {
      scopePicker.frame(width: 210)
      kinds.frame(width: 184)
      period.frame(width: dateRange == nil ? 172 : 225)
    }
    let searchAndActions = HStack(spacing: 8) {
      journalSearch
      actions
    }
    return ViewThatFits(in: .horizontal) {
      HStack(spacing: 8) {
        filterFields
        searchAndActions
      }
      VStack(alignment: .leading, spacing: 8) {
        ViewThatFits(in: .horizontal) {
          filterFields
          VStack(alignment: .leading, spacing: 8) {
            scopePicker
            kinds
            period
          }
        }
        ViewThatFits(in: .horizontal) {
          searchAndActions
          VStack(alignment: .trailing, spacing: 8) {
            journalSearch
            actions
          }
        }
      }
    }
  }

  private func journalExportMenu(
    _ document: PortfolioDocument, ordered: [PortfolioCore.Transaction],
    selected: [PortfolioCore.Transaction]
  ) -> some View {
    Menu {
      Button(L10n.text("Current view as CSV …")) {
        export(ordered, document: document, filename: "Buchungsansicht.csv")
      }
      Button(L10n.text("Selection as CSV …")) {
        export(selected, document: document, filename: "Buchungsauswahl.csv")
      }.disabled(selected.isEmpty)
    } label: {
      SelectionFieldLabel(title: L10n.text("Export"), symbol: "square.and.arrow.up")
    }
    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
    .accessibilityLabel(L10n.text("Export"))
    .accessibilityIdentifier("journal.export")
    .disabled(ordered.isEmpty)
  }

  private func kindFilter(_ document: PortfolioDocument) -> some View {
    let all = L10n.text("All transaction types")
    let title = type.isEmpty ? all : BookingKindGroup(rawValue: type)?.title ?? bookingLabel(type)
    let kinds = Set(document.transactions.map(\.type)).union(
      bookingCreationType(type).map { [$0] } ?? []
    ).sorted { bookingLabel($0) < bookingLabel($1) }
    return Button {
      showsKinds = true
    } label: {
      SelectionFieldLabel(title: title, symbol: "line.3.horizontal.decrease", active: !type.isEmpty)
    }
    .buttonStyle(.plain)
    .accessibilityLabel(L10n.text("Transaction type"))
    .accessibilityValue(title)
    .accessibilityIdentifier("journal.kind")
    .help(title)
    .popover(isPresented: $showsKinds, arrowEdge: .bottom) {
      SelectionPopover(title: L10n.text("Transaction type"), width: 330) {
        EmptyView()
      } filters: {
        EmptyView()
      } rows: {
        kindOption(all, value: "")
        SelectionGroupHeading(L10n.text("Transaction groups"))
        ForEach(BookingKindGroup.allCases) { group in kindOption(group.title, value: group.rawValue) }
        if !kinds.isEmpty {
          SelectionGroupHeading(L10n.text("Individual transaction types"))
          ForEach(kinds, id: \.self) { kind in kindOption(bookingLabel(kind), value: kind) }
        }
      } footer: {
        EmptyView()
      }
    }
  }

  private func kindOption(_ title: String, value: String) -> some View {
    SelectionOptionRow(title: title, symbol: value.isEmpty ? "line.3.horizontal.decrease" : "list.bullet",
      selected: type == value, action: {
        type = value
        showsKinds = false
      }) { EmptyView() }
  }

  private func selectionBar(
    _ rows: [PortfolioCore.Transaction], journal: BookingJournal, stamp: DocumentStamp
  ) -> some View {
    SelectionActionBar(count: rows.count, clear: { selection = [] }) {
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
    onImport: @escaping () -> Void, initialSelection: Set<String> = [],
    initialDateRange: ClosedRange<Date>? = nil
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
    _dateRange = State(initialValue: initialDateRange)
  }
}
