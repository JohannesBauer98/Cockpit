import AppCharts
import AppContracts
import AppPresentation
import BookingsState
import PortfolioCore
import SwiftUI

struct PhoneBookingList: View {
  @EnvironmentObject private var model: PhoneModel
  @Environment(\.colorScheme) private var scheme
  @Environment(\.assetVisibility) private var visibility
  @Environment(\.hidesFinancialValues) private var hidden
  let push: (PhoneRoute) -> Void
  @State private var query = ""
  @State private var type = ""
  @State private var scope: BookingJournalScope
  @State private var dateRange: ClosedRange<Date>?
  @State private var dateEditor: DateDraft?
  @State private var sort = JournalSort.date
  @State private var ascending = false
  @State private var selecting = false
  @State private var selection = Set<String>()
  @State private var deletion: JournalDeletion?
  @State private var showsFilters = false
  @State private var exportRequest: PhoneCSVExportRequest?

  private struct DateDraft: Identifiable {
    let id = UUID()
    let range: ClosedRange<Date>
  }

  private struct JournalDeletion {
    let ids: Set<String>
    let counterpartCount: Int
    let stamp: DocumentStamp
  }

  private enum JournalSort: String, CaseIterable, Identifiable {
    case date, type, owner, security, shares, amount
    var id: Self { self }
    var title: String {
      switch self {
      case .date: L10n.text("Date")
      case .type: L10n.text("Transaction type")
      case .owner: L10n.text("Account / Portfolio")
      case .security: L10n.text("Security")
      case .shares: L10n.text("Shares")
      case .amount: L10n.text("Amount")
      }
    }
  }

  init(
    initialScope: BookingJournalScope = .all, initialDateRange: ClosedRange<Date>? = nil,
    push: @escaping (PhoneRoute) -> Void
  ) {
    self.push = push
    _scope = State(initialValue: initialScope)
    _dateRange = State(initialValue: initialDateRange)
    _showsFilters = State(initialValue: initialDateRange != nil)
  }

  var body: some View {
    let document = model.document
    let dates = dateRange.map {
      WorkbenchFormat.iso($0.lowerBound)...WorkbenchFormat.iso($0.upperBound)
    }
    let journal = BookingJournal(document)
    let filtered = journal.rows(scope: scope, kind: type, dates: dates, search: query,
      includeFinancialDetails: !hidden)
    let key = hidden && (sort == .amount || sort == .shares) ? JournalSort.date : sort
    let column = TableColumnSort<PortfolioCore.Transaction>.text(key.rawValue, { $0.date })
    let rows = sortedTableRows(filtered,
      using: currentBookingSortOrder([ascending ? column : column.reversedOrder], document: document),
      hidingFinancialValues: hidden)
    let selected = visibleBookingSelection(selection, rows: rows)
    VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 8) {
        let title = L10n.text("Search transactions")
        PhoneSearchField(title: title, prompt: title, text: $query)
        Button { newBooking(in: document) } label: {
          PhoneCompactLabel(title: L10n.text("New transaction"), symbol: "plus", strong: true, iconOnly: true)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L10n.text("New transaction"))
        .accessibilityIdentifier("phone.booking.new")
        .disabled(hidden)
      }
      journalControls(in: document, canSelect: (selecting || !rows.isEmpty) && !hidden)
      if !filterSummary.isEmpty && !showsFilters {
        Text(filterSummary).font(.caption).foregroundStyle(.secondary)
      }
      if hasActiveFilters && !showsFilters {
        Button(action: resetFilters) {
          Text(L10n.text("Reset filters"))
            .frame(minHeight: PhoneControlMetrics.touchSize)
            .contentShape(Rectangle())
        }
          .buttonStyle(.plain).foregroundStyle(WorkbenchStyle.teal)
          .accessibilityIdentifier("phone.journal.reset-filters")
      }
      if showsFilters { filters(in: document) }
      if let target = scope.target, let owner = target.resolve(in: document) {
        Button {
          switch target {
          case .account(let id): push(.account(id))
          case .portfolio(let id): push(.portfolio(id))
          }
        } label: { PhoneCompactLabel(title: owner.detailLabel, symbol: "arrow.right") }
          .buttonStyle(.plain)
      }
      if rows.isEmpty && document.transactions.isEmpty {
        PhoneAction(title: L10n.text("Import data"), symbol: "square.and.arrow.down", prominent: false) {
          push(.section(.transfer))
        }
      }
      if !selected.isEmpty && !hidden {
        PhoneBulkSelectionBar(count: selected.count, clearID: "phone.journal.clear-selection",
          clear: { selection = [] }) {
          Menu {
            Button {
              export(selected, filename: "Cockpit-Selected-Transactions.csv")
            } label: { Label(L10n.text("Selection as CSV …"), systemImage: "square.and.arrow.up") }
            Button(L10n.text("Delete selection …"), role: .destructive) {
              let ids = Set(selected.map(\.id))
              deletion = JournalDeletion(ids: ids,
                counterpartCount: journal.affectedRows(deleting: ids).count - ids.count, stamp: model.stamp)
            }.accessibilityIdentifier("phone.journal.delete-selection")
          } label: {
            PhoneCompactLabel(title: L10n.text("Journal actions"), symbol: "ellipsis", iconOnly: true)
          }.accessibilityIdentifier("phone.journal.actions")
        }
      }
    }.phoneCSVExporter($exportRequest)
    PhoneBookingRows(rows: rows, push: push, selection: selecting && !hidden ? $selection : nil,
      groupByMonth: key == .date)
      .confirmationDialog(L10n.text("Delete selected transactions?"),
        isPresented: Binding(get: { deletion != nil }, set: { if !$0 { deletion = nil } }),
        titleVisibility: .visible, presenting: deletion) { pending in
          Button(L10n.text("Delete"), role: .destructive) {
            guard !hidden else { return }
            Task {
              if await model.bookings.deleteTransactionsInBackground(pending.ids, expected: pending.stamp) {
                selection = []
                selecting = false
              }
            }
          }
        } message: { pending in
          Text(pending.counterpartCount == 0
            ? L10n.text("Selected transactions to delete: %@", String(pending.ids.count))
            : L10n.text("Transactions to delete: %@ selected and %@ associated counterparts.",
              String(pending.ids.count), String(pending.counterpartCount)))
        }
      .onChange(of: hidden) {
        if hidden {
          query = ""
          selecting = false
          selection = []
          deletion = nil
          if sort == .amount || sort == .shares { sort = .date }
        }
      }
      .onChange(of: rows.map(\.id)) { _, visible in selection.formIntersection(visible) }
      .onChange(of: scope.exists(in: document), initial: true) { _, exists in if !exists { scope = .all } }
      .sheet(item: $dateEditor) { draft in
        ChartDateRangeEditor(dates: draft.range, title: L10n.text("Custom period"),
          applyTitle: L10n.text("Apply date filter")) { dateRange = $0 }
      }
  }

  private func journalControls(in document: PortfolioDocument, canSelect: Bool) -> some View {
    ViewThatFits(in: .horizontal) {
      HStack(spacing: 8) {
        scopeControl(in: document).fixedSize(horizontal: true, vertical: false)
        Spacer(minLength: 0)
        filterButton.fixedSize(horizontal: true, vertical: false)
        if canSelect { selectionButton.fixedSize(horizontal: true, vertical: false) }
      }
      VStack(alignment: .leading, spacing: 6) {
        scopeControl(in: document)
        PhoneControlGroup {
          filterButton
          if canSelect { selectionButton }
        }
      }
    }
  }

  private var filterButton: some View {
    Button { showsFilters.toggle() } label: {
      PhoneCompactLabel(title: L10n.text("Filters"), symbol: "line.3.horizontal.decrease", compact: true)
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier("phone.journal.filters")
    .accessibilityValue(filterSummary)
    .accessibilityAddTraits(showsFilters ? .isSelected : [])
  }

  private var selectionButton: some View {
    Button {
      selecting.toggle()
      if !selecting { selection = [] }
    } label: {
      Text(L10n.text(selecting ? "Done" : "Select"))
        .font(.subheadline.weight(.semibold)).foregroundStyle(PhoneTheme.accent(scheme))
        .frame(minWidth: 44, minHeight: 44)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(L10n.text(selecting ? "Done" : "Select transactions"))
    .accessibilityIdentifier("phone.journal.select")
  }

  private var dateLabel: String? {
    dateRange.map {
      WorkbenchFormat.dayLabel(WorkbenchFormat.iso($0.lowerBound)) + " – "
        + WorkbenchFormat.dayLabel(WorkbenchFormat.iso($0.upperBound))
    }
  }

  private var filterSummary: String {
    var labels: [String] = []
    if !type.isEmpty { labels.append(BookingKindGroup(rawValue: type)?.title ?? bookingLabel(type)) }
    if let dateLabel { labels.append(dateLabel) }
    if sort != .date || ascending {
      labels.append(sort.title + " · " + L10n.text(ascending ? "Ascending" : "Descending"))
    }
    return labels.joined(separator: " · ")
  }

  private var hasActiveFilters: Bool {
    scope != .all || !type.isEmpty || dateRange != nil || !WorkbenchFormat.trimmed(query).isEmpty
      || sort != .date || ascending
  }

  private func resetFilters() {
    query = ""
    type = ""
    scope = .all
    dateRange = nil
    sort = .date
    ascending = false
    selection = []
  }

  private func editDateRange() {
    let calendar = WorkbenchFormat.calendar
    let today = calendar.startOfDay(for: .now)
    let start = calendar.date(byAdding: .year, value: -1, to: today) ?? today
    dateEditor = DateDraft(range: dateRange ?? (start...today))
  }

  private func scopeControl(in document: PortfolioDocument) -> some View {
    PhoneScopeMenu(document: document, all: BookingJournalScope.all,
      allTitle: L10n.text("All accounts & portfolios"), selection: scope,
      account: { .owner(.account($0)) }, portfolio: { .owner(.portfolio($0)) }, group: { .group($0) },
      includesAccount: { _ in true },
      includesPortfolio: { visibility.includes(retired: $0.retired) || scope == .owner(.portfolio($0.id)) },
      select: { scope = $0 }) { title in
        PhoneCompactLabel(title: scope == .all ? L10n.text("Entire Portfolio") : title,
          symbol: "chevron.down", compact: true)
      }
      .accessibilityIdentifier("phone.journal.scope")
  }

  private func filters(in document: PortfolioDocument) -> some View {
    let allTypes = L10n.text("All transaction types")
    let selectedType = type.isEmpty ? allTypes : BookingKindGroup(rawValue: type)?.title ?? bookingLabel(type)
    let entirePeriod = L10n.text("Entire period")
    let customPeriod = L10n.text("Custom period")
    return PhoneCard {
      Menu {
        typeOption(allTypes, value: "")
        Section(L10n.text("Transaction groups")) {
          ForEach(BookingKindGroup.allCases) { typeOption($0.title, value: $0.rawValue) }
        }
        Section(L10n.text("Individual transaction types")) {
          ForEach(Set(document.transactions.map(\.type)).sorted(), id: \.self) {
            typeOption(bookingLabel($0), value: $0)
          }
        }
      } label: {
        SelectionFieldLabel(title: selectedType, symbol: "line.3.horizontal.decrease",
          active: !type.isEmpty, wraps: true)
      }
      .accessibilityLabel(L10n.text("Transaction type")).accessibilityValue(selectedType)
      .phoneControlRow(inset: 12)
      Divider()
      Menu {
        Button(action: editDateRange) { Label(customPeriod, systemImage: "calendar") }
        if dateRange != nil {
          Button(L10n.text("Clear date filter")) { dateRange = nil }
        }
      } label: {
        SelectionFieldLabel(title: dateLabel ?? entirePeriod,
          symbol: "calendar", active: dateRange != nil, wraps: true)
      }
      .accessibilityLabel(L10n.text("Period")).accessibilityValue(dateLabel ?? entirePeriod)
      .accessibilityIdentifier("phone.journal.period")
      .phoneControlRow(inset: 12)
      Divider()
      Picker(L10n.text("Sort by"), selection: $sort) {
        ForEach(JournalSort.allCases.filter { !hidden || ($0 != .amount && $0 != .shares) }) {
          Text($0.title).tag($0)
        }
      }.phoneControlRow(inset: 12).accessibilityIdentifier("phone.journal.sort")
      Toggle(L10n.text("Ascending"), isOn: $ascending).phoneControlRow(inset: 12)
      if hasActiveFilters {
        Button(L10n.text("Reset filters"), action: resetFilters)
          .phoneControlRow(inset: 12).accessibilityIdentifier("phone.journal.reset-filters")
      }
    }
  }

  private func typeOption(_ title: String, value: String) -> some View {
    Button { type = value } label: {
      if type == value { Label(title, systemImage: "checkmark") } else { Text(title) }
    }
  }

  private func newBooking(in document: PortfolioDocument) {
    if document.accounts.isEmpty && document.portfolios.isEmpty {
      push(.editEntity(.account, nil))
    } else if let kind = bookingCreationType(type) {
      push(.newContextBooking(BookingContext(owner: scope.target, type: kind)))
    } else if let target = scope.target {
      switch target.resolve(in: document) {
      case .account(let account) where account.retired != true: push(.newLedgerBooking(target))
      case .portfolio(let portfolio) where portfolio.retired != true: push(.newLedgerBooking(target))
      default: push(.editBooking(nil))
      }
    } else { push(.editBooking(nil)) }
  }

  private func export(_ rows: [PortfolioCore.Transaction], filename: String) {
    guard !hidden else { return }
    exportRequest = PhoneCSVExportRequest(filename: filename, contents: exportBookingRows(rows, document: model.document))
  }

}

struct PhoneBookingRows: View {
  @EnvironmentObject private var model: PhoneModel
  let rows: [PortfolioCore.Transaction]
  let push: (PhoneRoute) -> Void
  var selection: Binding<Set<String>>? = nil
  var groupByMonth = false
  var showsTypeFirst = false
  var recentScope: BookingJournalScope?
  @State private var limit = 40

  private struct Month: Identifiable {
    let id: String
    var rows: [PortfolioCore.Transaction]
  }

  private var months: [Month] {
    rows.prefix(limit).reduce(into: []) { result, row in
      let key = String(row.date.prefix(7))
      if result.last?.id == key {
        result[result.count - 1].rows.append(row)
      } else {
        result.append(Month(id: key, rows: [row]))
      }
    }
  }

  var body: some View {
    if rows.isEmpty {
      PhoneEmpty(title: L10n.text("No transactions"), symbol: "list.bullet.rectangle")
    } else {
      VStack(alignment: .leading, spacing: 12) {
        if groupByMonth {
          ForEach(months) { month in
            let title = WorkbenchFormat.day(month.id + "-01").map {
              $0.formatted(.dateTime.month(.wide).year().locale(AppLanguage.current.locale))
            } ?? month.id
            PhoneSection(title) { rowCard(month.rows) }
          }
        } else {
          rowCard(Array(rows.prefix(limit)))
        }
        if rows.count > limit {
          PhoneAction(title: L10n.text("Show more"), symbol: "ellipsis", prominent: false) { limit += 40 }
        }
      }
    }
  }

  private func rowCard(_ rows: [PortfolioCore.Transaction]) -> some View {
    let owners = recentScope == .all ? LedgerOwnerNames(model.document) : nil
    let typeFirst = showsTypeFirst || recentScope != nil
    return PhoneCard {
      ForEach(rows) { row in
        let selected = selection?.wrappedValue.contains(row.id) == true
        Button {
          if let selection {
            if selected { selection.wrappedValue.remove(row.id) } else { selection.wrappedValue.insert(row.id) }
          } else { push(.booking(row.id)) }
        } label: {
          let type = bookingLabel(row.type)
          let security = model.security(row.securityId)?.name
          let day = WorkbenchFormat.dayLabel(row.date)
          let detail = recentScope != nil ? security : security.flatMap { _ in typeFirst ? nil : type }
          let context = [day, detail, owners?[row]]
            .compactMap { $0 }.joined(separator: " · ")
          PhoneRow(title: typeFirst ? type : security ?? type,
            detail: context,
            symbol: selection != nil ? (selected ? "checkmark.circle.fill" : "circle")
              : (row.ownerType == "portfolio" ? "chart.line.uptrend.xyaxis" : "banknote"),
            value: WorkbenchFormat.money(row.amount, row.currency), next: selection == nil)
        }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
        if row.id != rows.last?.id { Divider().padding(.leading, 54) }
      }
    }
  }
}

struct PhoneBookingCopy: Hashable {
  let draft: BookingCopyDraft

  static func == (lhs: Self, rhs: Self) -> Bool { lhs.draft.id == rhs.draft.id }
  func hash(into hasher: inout Hasher) { hasher.combine(draft.id) }
}

struct PhoneBookingDetail: View {
  @EnvironmentObject private var model: PhoneModel
  @Environment(\.colorScheme) private var scheme
  @Environment(\.dynamicTypeSize) private var typeSize
  @ScaledMetric(relativeTo: .subheadline) private var fieldLabelWidth = 112.0
  @Environment(\.hidesFinancialValues) private var hidden
  let id: String
  let push: (PhoneRoute) -> Void
  let close: () -> Void
  @State private var deleting = false
  @State private var deletionStamp: DocumentStamp?
  @State private var reversal: PhoneDeliveryReversal?

  var body: some View {
    if let row = model.document.transactions.first(where: { $0.id == id }) {
      let security = model.security(row.securityId)
      let date = WorkbenchFormat.dayLabel(row.date)
      PhoneCard {
        VStack(alignment: .leading, spacing: 8) {
          Text(bookingLabel(row.type))
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(PhoneTheme.accent(scheme))
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(PhoneTheme.accent(scheme).opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
          if let security { Text(security.name).font(.headline) }
          Text(date).font(.subheadline).foregroundStyle(.secondary)
          FinancialValue(WorkbenchFormat.money(row.amount, row.currency))
            .font(.largeTitle.weight(.bold)).monospacedDigit()
            .padding(.top, 4)
            .accessibilityIdentifier("phone.booking.amount")
        }.padding(16)
      }
      PhoneSection(L10n.text("Booking data")) {
        PhoneCard {
          bookingField(row.ownerType == "portfolio" ? "Portfolio" : "Account", model.owner(row))
          if let security {
            Divider().padding(.horizontal, 14)
            Button { push(.security(security.id)) } label: {
              bookingField("Security", security.name, link: true)
            }.buttonStyle(.plain)
            Divider().padding(.horizontal, 14)
            bookingField("Number of shares", WorkbenchFormat.number(row.shares), sensitive: true)
          }
          ForEach(Array(row.units.enumerated()), id: \.offset) { _, unit in
            Divider().padding(.horizontal, 14)
            bookingField(unit.type == "FEE" ? "Fees" : unit.type == "TAX" ? "Taxes" : "Gross amount",
              WorkbenchFormat.money(unit.amount, unit.currency), sensitive: true)
          }
          if let note = row.note, !note.isEmpty {
            Divider().padding(.horizontal, 14)
            bookingField("Note", note, sensitive: true)
          }
          if let peer = BookingJournal(model.document).peer(of: row) {
            Divider().padding(.horizontal, 14)
            Button { push(.booking(peer.id)) } label: {
              PhoneRow(title: model.owner(peer), detail: bookingLabel(peer.type),
                symbol: "arrow.left.arrow.right", value: WorkbenchFormat.money(peer.amount, peer.currency), next: true)
            }.buttonStyle(.plain).accessibilityIdentifier("phone.booking.counterpart")
          }
        }
      }
      PhoneAction(title: L10n.text("Edit"), symbol: "pencil") { push(.editBooking(id)) }
        .disabled(hidden).accessibilityLabel(L10n.text("Edit Transaction"))
      if row.ownerType == "portfolio", row.crossEntryId == nil,
        ["DELIVERY_INBOUND", "DELIVERY_OUTBOUND"].contains(row.type) {
        PhoneAction(title: L10n.text("Reverse Delivery"), symbol: "arrow.left.arrow.right", prominent: false) {
          do {
            let preview = try previewDeliveryReversal(model.document, transactionId: row.id)
            reversal = PhoneDeliveryReversal(preview: preview, stamp: model.stamp)
          } catch { model.error = error.localizedDescription }
        }.disabled(hidden).accessibilityIdentifier("phone.booking.reverse")
          .sheet(item: $reversal) { request in
            PhoneDeliveryReversalReview(request: request, close: { reversal = nil })
          }
      }
      PhoneControlGroup {
        if BookingCopyDraft.supports(row, in: model.document) {
          Button {
            guard let draft = BookingCopyDraft(sourceId: id, document: model.document, stamp: model.stamp) else { return }
            push(.copyBooking(PhoneBookingCopy(draft: draft)))
          } label: {
            secondaryAction("Duplicate …", symbol: "plus.square.on.square")
              .foregroundStyle(PhoneTheme.accent(scheme))
          }.accessibilityIdentifier("phone.booking.duplicate")
          if !typeSize.isAccessibilitySize { Divider().frame(height: 18) }
        }
        Button(role: .destructive) {
          deletionStamp = model.stamp
          deleting = true
        } label: {
          secondaryAction("Delete …", symbol: "trash").foregroundStyle(.red)
        }.accessibilityLabel(L10n.text("Delete transaction"))
      }.buttonStyle(.borderless).disabled(hidden)
        .confirmationDialog(L10n.text("Delete this transaction?"), isPresented: $deleting, titleVisibility: .visible) {
          Button(L10n.text("Delete transaction"), role: .destructive) {
            guard !hidden, let deletionStamp else { return }
            Task {
              if model.session.requireCurrentDocument(deletionStamp),
                await model.bookings.deleteTransactionInBackground(id) { close() }
            }
          }
        } message: {
          Text(L10n.text("Linked entries are deleted together. You can undo this change."))
        }
    } else { PhoneEmpty(title: L10n.text("Transaction is no longer available"), symbol: "tray") }
  }

  private func bookingField(_ title: String, _ value: String, sensitive: Bool = false, link: Bool = false) -> some View {
    let layout = typeSize.isAccessibilitySize
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
      : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
    return layout {
      Text(L10n.text(title)).foregroundStyle(.secondary)
        .frame(width: typeSize.isAccessibilitySize ? nil : fieldLabelWidth, alignment: .leading)
      HStack(spacing: 8) {
        Group {
          if sensitive { FinancialValue(value) }
          else { Text(value) }
        }.fontWeight(.medium)
          .frame(maxWidth: .infinity, alignment: .leading)
          .multilineTextAlignment(.leading)
          .foregroundStyle(link ? PhoneTheme.accent(scheme) : Color.primary)
        if link {
          Image(systemName: "chevron.right").font(.caption2.weight(.semibold))
            .foregroundStyle(.secondary).accessibilityHidden(true)
        }
      }
    }.font(.subheadline)
      .padding(.vertical, 4)
      .phoneControlRow(inset: 14)
      .frame(maxWidth: .infinity, alignment: .leading)
      .contentShape(Rectangle())
      .accessibilityElement(children: .combine)
  }

  private func secondaryAction(_ title: String, symbol: String) -> some View {
    Label(L10n.text(title), systemImage: symbol)
      .font(.subheadline.weight(.semibold))
      .frame(maxWidth: .infinity, minHeight: 44)
      .contentShape(Rectangle())
  }
}

struct PhoneBookingEditor: View {
  @EnvironmentObject private var model: PhoneModel
  @Environment(\.colorScheme) private var scheme
  @Environment(\.hidesFinancialValues) private var hidden
  let original: PortfolioCore.Transaction?
  let copyDraft: BookingCopyDraft?
  let close: () -> Void

  @State private var expected: DocumentStamp
  @State private var date: Date
  @State private var time: String
  @State private var owner: String
  @State private var type: String
  @State private var security: String
  @State private var amount: String
  @State private var shares: String
  @State private var note: String
  @State private var targetOwner = ""
  @State private var targetAmount = ""
  @State private var currency: String
  @State private var peer = ""
  @State private var fee: String
  @State private var tax: String
  @State private var foreignGross = ForeignGrossDraft()
  @State private var exDate: DividendExDateDraft
  @State private var trade: BookingTradeDraft
  @State private var prepared = false
  @State private var saving = false
  @State private var showsAdditional: Bool

  init(original: PortfolioCore.Transaction?, stamp: DocumentStamp,
       initialTarget: LedgerDetailTarget? = nil, defaults: BookingDefaults? = nil,
       copyDraft: BookingCopyDraft? = nil, close: @escaping () -> Void) {
    self.original = original
    self.copyDraft = copyDraft
    let seed = original ?? copyDraft?.source
    self.close = close
    _expected = State(initialValue: stamp)
    _date = State(initialValue: WorkbenchFormat.day(seed?.date) ?? Date())
    let time = WorkbenchFormat.transactionTime(seed?.date)
    _time = State(initialValue: time)
    _showsAdditional = State(initialValue: !time.isEmpty || seed?.note?.isEmpty == false)
    let contextualOwner = switch initialTarget {
    case .account(let id): "account:" + id
    case .portfolio(let id): "portfolio:" + id
    case nil: ""
    }
    let owner = seed.map { "\($0.ownerType):\($0.ownerId)" }
      ?? defaults.flatMap { $0.ownerId.isEmpty ? nil : "\($0.ownerType):\($0.ownerId)" } ?? contextualOwner
    _owner = State(initialValue: owner)
    _type = State(initialValue: seed?.type ?? defaults?.type ?? (owner.hasPrefix("portfolio:") ? "BUY" : "DEPOSIT"))
    _security = State(initialValue: seed?.securityId ?? defaults?.securityId ?? "")
    _amount = State(initialValue: seed?.amount ?? "")
    _shares = State(initialValue: seed?.shares ?? "")
    _note = State(initialValue: seed?.note ?? "")
    _currency = State(initialValue: seed?.currency ?? "")
    _fee = State(initialValue: seed?.units.first(where: { $0.type == "FEE" })?.amount ?? "")
    _tax = State(initialValue: seed?.units.first(where: { $0.type == "TAX" })?.amount ?? "")
    _exDate = State(initialValue: DividendExDateDraft(seed?.exDate))
    _trade = State(initialValue: BookingTradeDraft(calculatesFromQuote: original == nil))
  }

  private var isPortfolio: Bool { owner.hasPrefix("portfolio:") }
  private var ownerID: String { String(owner.split(separator: ":", maxSplits: 1).last ?? "") }
  private var canEditOwnerAssignment: Bool {
    guard let original, original.ownerType == "portfolio" else { return false }
    if isTrade { return counterpart != nil }
    return original.crossEntryId == nil && ["DELIVERY_INBOUND", "DELIVERY_OUTBOUND"].contains(original.type)
  }
  private var canEditReferenceAccountAssignment: Bool {
    original != nil && isTrade && counterpart != nil
  }
  private var types: [String] {
    if copyDraft != nil { return BookingCopyDraft.types }
    return isPortfolio ? portfolioBookingTypes : accountBookingTypes
  }
  private var isTrade: Bool { isPortfolio && ["BUY", "SELL"].contains(type) }
  private var editableCharges: Bool { BookingSettlementDraft.editableCharges(original) }
  private var showsCharges: Bool {
    BookingSettlementDraft.showsCharges(type: type, portfolio: isPortfolio, original: original)
  }
  private var usesQuote: Bool { isTrade && trade.calculatesFromQuote && editableCharges }
  private var foreignPair: CurrencyPair? {
    ForeignGrossDraft.pair(type: type, securityCurrency: model.security(security)?.currency, bookingCurrency: currency)
  }
  private var counterpart: PortfolioCore.Transaction? {
    if isTrade { return BookingSettlementDraft.tradeCounterpart(of: original, in: model.document) }
    return BookingSettlementDraft.counterpart(of: original, in: model.document)
  }
  private var destinationCurrency: String? {
    counterpart?.currency ?? model.document.accounts.first { $0.id == targetOwner }?.currency
  }

  private var simpleCashEntry: Bool {
    !isPortfolio && type != "DIVIDENDS" && type != "TRANSFER_OUT" && counterpart == nil
      && security.isEmpty && !showsCharges
  }

  private var incomplete: Bool { owner.isEmpty || (!usesQuote && amount.isEmpty) }
  private var validationMessage: String? {
    guard original != nil else { return nil }
    guard expected == model.stamp, model.isReady else {
      return L10n.text(
        "The portfolio has changed since this draft was opened. Close the draft and reopen the editor."
      )
    }
    do {
      _ = try preparedBooking()
      return nil
    } catch { return error.localizedDescription }
  }
  private var ownerSelection: String {
    if owner.hasPrefix("account:"), let account = model.document.accounts.first(where: { $0.id == ownerID }) {
      return account.name
    }
    if owner.hasPrefix("portfolio:"), let portfolio = model.document.portfolios.first(where: { $0.id == ownerID }) {
      return portfolio.name
    }
    return L10n.text("Select an account")
  }
  private var securitySelection: String { model.security(security)?.name ?? L10n.text("None") }
  private var referenceAccountSelection: String {
    model.document.accounts.first(where: { $0.id == peer })?.name ?? L10n.text("None")
  }
  private var portfolioChoices: [Portfolio] {
    let retained = original?.ownerType == "portfolio" ? original?.ownerId ?? "" : ""
    return model.document.portfolios.filter { $0.retired != true || $0.id == retained }
  }
  private var referenceAccountChoices: [Account] {
    let retained = original == nil ? "" : counterpart?.ownerId ?? peer
    return model.document.accounts.filter { $0.retired != true || $0.id == retained }
  }

  var body: some View {
    PhoneTaskLayout {
      FinancialContent(minHeight: 110) {
        VStack(alignment: .leading, spacing: PhoneControlMetrics.sectionSpacing) { form }
      }
    } footer: {
      if !hidden {
        PhoneAction(title: L10n.text(copyDraft == nil ? "Save transaction" : "Save as New Transaction"),
          symbol: "checkmark") { Task { await save() } }
          .accessibilityIdentifier("phone.booking.save")
          .disabled(incomplete || validationMessage != nil || saving)
        if original == nil && copyDraft == nil {
          Button(L10n.text("Save & New")) { Task { await save(andNew: true) } }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(incomplete ? Color.secondary : PhoneTheme.accent(scheme))
            .frame(minHeight: 44).disabled(incomplete || validationMessage != nil || saving)
        }
      }
    }
    .onAppear {
      guard !prepared else { return }
      prepared = true
      if let original {
        foreignGross = ForeignGrossDraft(original: original, pair: foreignPair)
        targetAmount = counterpart?.amount ?? ""
        peer = counterpart?.ownerId ?? ""
      } else {
        if copyDraft != nil, !model.document.accounts.contains(where: { $0.id == ownerID && $0.retired != true }) {
          owner = ""
        }
        ownerChanged()
      }
    }
  }

  @ViewBuilder private var form: some View {
    PhoneSection(L10n.text("Transaction details")) {
      PhoneCard {
        if original == nil {
          LabeledContent(L10n.text("Type")) {
            Picker(L10n.text("Type"), selection: $type) {
              ForEach(types, id: \.self) { Text(bookingLabel($0)).tag($0) }
            }.pickerStyle(.menu).labelsHidden().accessibilityIdentifier("phone.booking.type")
          }.phoneControlRow()
          Divider().padding(.leading, 13)
          PhoneSelectionMenu(title: L10n.text("Account or portfolio"), selection: ownerSelection,
            showsTitle: true) {
            Picker(L10n.text("Account or portfolio"), selection: $owner) {
              Text(L10n.text("Select an account")).tag("")
              ForEach(model.document.accounts.filter {
                $0.retired != true && (copyDraft == nil || $0.currency == copyDraft?.source.currency)
              }) { Text($0.name).tag("account:" + $0.id) }
              if copyDraft == nil {
                ForEach(model.document.portfolios.filter { $0.retired != true }) { Text($0.name).tag("portfolio:" + $0.id) }
              }
            }.pickerStyle(.inline)
          }.phoneControlRow().accessibilityIdentifier("phone.booking.owner")
          .onChange(of: owner) { ownerChanged() }
        } else if let original {
          PhoneRow(title: L10n.text("Type"), symbol: "list.bullet.rectangle",
            value: bookingLabel(type), sensitive: false)
          if canEditOwnerAssignment {
            Divider().padding(.leading, 13)
            PhoneSelectionMenu(title: L10n.text("Portfolio"), selection: ownerSelection,
              showsTitle: true) {
              Picker(L10n.text("Portfolio"), selection: $owner) {
                ForEach(portfolioChoices) {
                  Text(assetStatusLabel($0.name, retired: $0.retired)).tag("portfolio:" + $0.id)
                }
              }.pickerStyle(.inline)
            }.phoneControlRow().accessibilityIdentifier("phone.booking.owner")
          } else {
            Divider().padding(.leading, 13)
            PhoneRow(title: original.ownerType == "portfolio" ? L10n.text("Portfolio") : L10n.text("Account"),
              value: model.owner(original), sensitive: false)
          }
        }
        Divider().padding(.leading, 13)
        DatePicker(L10n.text("Date"), selection: $date, displayedComponents: .date)
          .phoneControlRow()
        if simpleCashEntry {
          Divider().padding(.leading, 13)
          LabeledContent(L10n.text("Amount")) {
            HStack(spacing: 6) {
              TextField(L10n.text("Amount"), text: $amount, prompt: Text("0,00"))
                .textFieldStyle(.plain).multilineTextAlignment(.trailing).monospacedDigit()
                #if os(iOS)
                .keyboardType(.decimalPad)
                #endif
              Text(currency).foregroundStyle(.secondary)
            }
          }.phoneControlRow()
        }
        if isPortfolio || type == "DIVIDENDS" || !security.isEmpty {
          Divider().padding(.leading, 13)
          PhoneSelectionMenu(title: L10n.text("Security"), selection: securitySelection,
            showsTitle: true) {
            Picker(L10n.text("Security"), selection: $security) {
              Text(L10n.text("None")).tag("")
              ForEach(model.document.securities) { Text($0.name).tag($0.id) }
            }.pickerStyle(.inline)
          }.phoneControlRow().accessibilityIdentifier("phone.booking.security")
        }
        if isTrade && (original == nil || canEditReferenceAccountAssignment) {
          Divider().padding(.leading, 13)
          PhoneSelectionMenu(title: L10n.text("Reference Account"), selection: referenceAccountSelection,
            showsTitle: true) {
            Picker(L10n.text("Reference Account"), selection: $peer) {
              Text(L10n.text("None")).tag("")
              ForEach(referenceAccountChoices) {
                Text(assetStatusLabel($0.name, retired: $0.retired)).tag($0.id)
              }
            }.pickerStyle(.inline)
          }.phoneControlRow().accessibilityIdentifier("phone.booking.reference-account")
            .onChange(of: peer) {
              if original == nil, let account = model.document.accounts.first(where: { $0.id == peer }) {
                currency = account.currency
              }
            }
          if let validationMessage {
            Divider().padding(.leading, 13)
            Text(validationMessage)
              .font(.footnote).foregroundStyle(WorkbenchStyle.negative)
              .padding(.horizontal, 13).padding(.vertical, 8)
              .accessibilityIdentifier("phone.booking.validation")
          }
        }
        if type == "DIVIDENDS" {
          if let day = WorkbenchFormat.day(exDate.day) {
            DatePicker(L10n.text("Ex-Date"), selection: Binding(get: { day },
              set: { exDate.choose(WorkbenchFormat.iso($0)) }), displayedComponents: .date).phoneControlRow()
            Button(L10n.text("Clear Ex-Date")) { exDate.clear() }.phoneControlRow()
          } else {
            Button(L10n.text("Set Ex-Date")) { exDate.choose(WorkbenchFormat.iso(date)) }.phoneControlRow()
          }
        }
      }
    }
    if !simpleCashEntry {
      settlement
    }
    PhoneCard {
      DisclosureGroup(L10n.text("Additional details"), isExpanded: $showsAdditional) {
        PhoneField(label: L10n.text("Time"), value: $time)
        PhoneField(label: L10n.text("Note"), value: $note).padding(.top, 8)
      }.padding(13)
    }
  }

  private var settlement: some View {
    PhoneSection(L10n.text("Settlement")) {
      PhoneCard {
        if isTrade && editableCharges {
          Toggle(L10n.text("Calculate from price"), isOn: $trade.calculatesFromQuote).phoneControlRow()
        }
        if usesQuote {
          PhoneField(label: L10n.text("Price"), value: $trade.quote,
            decimal: true, showsKeyboardDone: true).padding(13)
          if let suggested = BookingTradeDraft.suggestedPrice(model.security(security), date: WorkbenchFormat.iso(date)) {
            Button(L10n.text("Use latest quote")) { trade.quote = suggested.value }.padding(.horizontal, 13)
          }
          if let result = try? trade.calculate(type: type, shares: shares, fees: fee, taxes: tax,
             rate: foreignPair == nil ? nil : foreignGross.rate) {
            PhoneRow(title: L10n.text("Amount"), value: WorkbenchFormat.money(result.total, currency))
          }
        } else {
          PhoneField(label: L10n.text("Amount"), value: $amount,
            decimal: true, showsKeyboardDone: true).padding(13)
        }
        PhoneRow(title: L10n.text("Currency"), value: currency, sensitive: false)
        if isPortfolio {
          PhoneField(label: L10n.text("Shares"), value: $shares,
            decimal: true, showsKeyboardDone: true).padding(13)
        }
        if showsCharges {
          if editableCharges {
            PhoneField(label: L10n.text("Fees"), value: $fee,
              decimal: true, showsKeyboardDone: true).padding(13)
            PhoneField(label: L10n.text("Taxes"), value: $tax,
              decimal: true, showsKeyboardDone: true).padding(13)
          } else {
            PhoneRow(title: L10n.text("Imported charges are preserved"), symbol: "lock")
          }
        }
        if type == "TRANSFER_OUT", original == nil {
          Picker(L10n.text("Destination"), selection: $targetOwner) {
            Text(L10n.text("None")).tag("")
            if isPortfolio {
              ForEach(AssetVisibility.active.portfolios(in: model.document).filter { $0.id != ownerID }) { Text($0.name).tag($0.id) }
            } else {
              ForEach(AssetVisibility.active.accounts(in: model.document).filter { $0.id != ownerID }) { Text($0.name).tag($0.id) }
            }
          }.phoneControlRow().accessibilityIdentifier("phone.booking.destination")
        }
        if !isPortfolio, let destinationCurrency, currency != destinationCurrency,
           counterpart != nil || (type == "TRANSFER_OUT" && original == nil) {
          PhoneField(label: L10n.text("%@ (%@)", L10n.text("Target amount"), destinationCurrency),
            value: $targetAmount, decimal: true, showsKeyboardDone: true).padding(13)
        }
        if let pair = foreignPair {
          PhoneField(label: L10n.text("Exchange rate"), value: $foreignGross.rate,
            decimal: true, showsKeyboardDone: true).padding(13)
          if !usesQuote {
            PhoneField(label: L10n.text("%@ (%@)", L10n.text("Gross Amount in Foreign Currency"), pair.base),
              value: $foreignGross.amount, decimal: true, showsKeyboardDone: true).padding(13)
          }
        }
      }
    }
  }

  private func ownerChanged() {
    if !types.contains(type) { type = types.first ?? "DEPOSIT" }
    targetOwner = ""
    targetAmount = ""
    if isPortfolio {
      peer = model.document.portfolios.first { $0.id == ownerID }?.referenceAccountId ?? ""
      currency = model.document.accounts.first { $0.id == peer }?.currency ?? model.document.baseCurrency
    } else {
      peer = ""
      currency = model.document.accounts.first { $0.id == ownerID }?.currency ?? model.document.baseCurrency
    }
  }

  private func preparedBooking() throws -> PreparedBooking {
    try BookingSettlementDraft(ownerType: isPortfolio ? "portfolio" : "account",
      ownerId: ownerID, type: type, date: date, time: time, amount: amount, currency: currency,
      shares: shares, securityId: security, note: note, peer: peer, target: targetOwner,
      targetAmount: targetAmount, fee: fee, tax: tax, foreignGross: foreignGross,
      exDate: exDate, trade: trade).prepare(in: model.document, original: original)
  }

  private func save(andNew: Bool = false) async {
    guard !hidden, !saving, model.session.requireCurrentDocument(expected) else { return }
    saving = true
    defer { saving = false }
    do {
      if let copyDraft {
        let transaction = try copyDraft.transaction(ownerId: ownerID, type: type, date: date,
          time: time, amount: amount, note: note, in: model.document, stamp: model.stamp)
        if await model.bookings.saveTransactionInBackground(transaction) { close() }
        return
      }
      let booking = try preparedBooking()
      if await model.bookings.saveTransactionInBackground(booking.transaction, peerAccountId: nonempty(peer),
        targetOwnerId: nonempty(targetOwner), targetAmount: booking.targetAmount) {
        if andNew {
          expected = model.stamp
          amount = ""; shares = ""; note = ""; fee = ""; tax = ""
          foreignGross.amount = ""; targetAmount = ""
        } else {
          close()
        }
      }
    } catch { model.error = error.localizedDescription }
  }
}
