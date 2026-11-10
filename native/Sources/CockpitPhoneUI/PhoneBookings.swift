import AppCharts
import AppContracts
import AppPresentation
import BookingsState
import PortfolioCore
import SwiftUI

struct PhoneBookingList: View {
  @EnvironmentObject private var model: PhoneModel
  @Environment(\.assetVisibility) private var visibility
  @Environment(\.hidesFinancialValues) private var hidden
  let push: (PhoneRoute) -> Void
  @State private var query = ""
  @State private var type = ""
  @State private var scope: BookingJournalScope
  @State private var filterDates = false
  @State private var from = Date.now.addingTimeInterval(-31_536_000)
  @State private var until = Date.now
  @State private var sort = JournalSort.date
  @State private var ascending = false
  @State private var selecting = false
  @State private var selection = Set<String>()
  @State private var deletion: JournalDeletion?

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

  init(initialScope: BookingJournalScope = .all, push: @escaping (PhoneRoute) -> Void) {
    self.push = push
    _scope = State(initialValue: initialScope)
  }

  var body: some View {
    let document = model.document
    let dates = filterDates ? WorkbenchFormat.iso(from)...WorkbenchFormat.iso(max(from, until)) : nil
    let journal = BookingJournal(document)
    let filtered = journal.rows(scope: scope, kind: type, dates: dates, search: query,
      includeFinancialDetails: !hidden)
    let key = hidden && (sort == .amount || sort == .shares) ? JournalSort.date : sort
    let column = TableColumnSort<PortfolioCore.Transaction>.text(key.rawValue, { $0.date })
    let rows = sortedTableRows(filtered,
      using: currentBookingSortOrder([ascending ? column : column.reversedOrder], document: document),
      hidingFinancialValues: hidden)
    let selected = visibleBookingSelection(selection, rows: rows)
    PhoneField(label: L10n.text("Search transactions"), value: $query)
    PhoneCard {
      Picker(L10n.text("Account or portfolio"), selection: $scope) {
        Text(L10n.text("Entire Portfolio")).tag(BookingJournalScope.all)
        Section(L10n.text("Accounts")) {
          ForEach(document.accounts.filter {
            visibility.includes(retired: $0.retired) || scope == .owner(.account($0.id))
          }) { Text($0.name).tag(BookingJournalScope.owner(.account($0.id))) }
        }
        Section(L10n.text("Portfolios")) {
          ForEach(document.portfolios.filter {
            visibility.includes(retired: $0.retired) || scope == .owner(.portfolio($0.id))
          }) { Text($0.name).tag(BookingJournalScope.owner(.portfolio($0.id))) }
        }
        Section(L10n.text("Account Groups")) {
          ForEach(document.portfolioGroups ?? []) { Text($0.name).tag(BookingJournalScope.group($0.id)) }
        }
      }.padding(12).accessibilityIdentifier("phone.journal.scope")
      Divider()
      Picker(L10n.text("Transaction type"), selection: $type) {
        Text(L10n.text("All types")).tag("")
        Section(L10n.text("Transaction groups")) {
          ForEach(BookingKindGroup.allCases) { Text($0.title).tag($0.rawValue) }
        }
        Section(L10n.text("Individual transaction types")) {
          ForEach(Set(document.transactions.map(\.type)).sorted(), id: \.self) { Text(bookingLabel($0)).tag($0) }
        }
      }.padding(12)
      Picker(L10n.text("Period"), selection: $filterDates) {
        Text(L10n.text("Entire period")).tag(false)
        Text(L10n.text("Custom period")).tag(true)
      }.padding(12)
      if filterDates {
        DatePicker(L10n.text("Start date"), selection: $from, in: ...until, displayedComponents: .date).padding(12)
        DatePicker(L10n.text("End date"), selection: $until, in: from..., displayedComponents: .date).padding(12)
      }
      Picker(L10n.text("Sort by"), selection: $sort) {
        ForEach(JournalSort.allCases.filter { !hidden || ($0 != .amount && $0 != .shares) }) {
          Text($0.title).tag($0)
        }
      }.padding(12).accessibilityIdentifier("phone.journal.sort")
      Toggle(L10n.text("Ascending"), isOn: $ascending).padding(12)
      if scope != .all || !type.isEmpty || filterDates || !query.isEmpty {
        Button(L10n.text("Reset filters")) {
          query = ""; type = ""; scope = .all; filterDates = false; selection = []
        }.padding(12)
      }
    }
    if let target = scope.target, let owner = target.resolve(in: document) {
      PhoneAction(title: owner.detailLabel,
        symbol: "arrow.right", prominent: false) {
        switch target {
        case .account(let id): push(.account(id))
        case .portfolio(let id): push(.portfolio(id))
        }
      }
    }
    PhoneAction(title: L10n.text("New transaction"), symbol: "plus") {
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
    }.accessibilityIdentifier("phone.booking.new")
    .disabled(hidden)
    if rows.isEmpty && document.transactions.isEmpty {
      PhoneAction(title: L10n.text("Import data"), symbol: "square.and.arrow.down", prominent: false) {
        push(.section(.transfer))
      }
    }
    if !rows.isEmpty && !hidden {
      PhoneCSVExport(title: L10n.text("Current view as CSV …"), filename: "Cockpit-Journal.csv") {
        exportBookingRows(rows, document: document)
      }
      PhoneAction(title: selecting ? L10n.text("Done") : L10n.text("Select transactions"),
        symbol: "checkmark.circle", prominent: false) {
        selecting.toggle()
        if !selecting { selection = [] }
      }.accessibilityIdentifier("phone.journal.select")
      if selecting && !selected.isEmpty {
        PhoneSection(L10n.text("%@ selected", String(selected.count))) {
          PhoneCSVExport(title: L10n.text("Selection as CSV …"), filename: "Cockpit-Selected-Transactions.csv") {
            exportBookingRows(selected, document: document)
          }
          PhoneAction(title: L10n.text("Clear selection"), symbol: "xmark", prominent: false) { selection = [] }
          PhoneAction(title: L10n.text("Delete selection …"), symbol: "trash", prominent: false) {
            let ids = Set(selected.map(\.id))
            deletion = JournalDeletion(ids: ids, counterpartCount: journal.affectedRows(deleting: ids).count - ids.count,
              stamp: model.stamp)
          }.accessibilityIdentifier("phone.journal.delete-selection")
        }
      }
    }
    PhoneBookingRows(rows: rows, push: push, selection: selecting && !hidden ? $selection : nil)
      .confirmationDialog(L10n.text("Delete selected transactions?"),
        isPresented: Binding(get: { deletion != nil }, set: { if !$0 { deletion = nil } }),
        titleVisibility: .visible, presenting: deletion) { pending in
          Button(L10n.text("Delete"), role: .destructive) {
            guard !hidden else { return }
            if model.bookings.deleteTransactions(pending.ids, expectedIdentity: pending.stamp.identity,
              expectedRevision: pending.stamp.revision) { selection = []; selecting = false }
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
  }
}

struct PhoneBookingRows: View {
  @EnvironmentObject private var model: PhoneModel
  let rows: [PortfolioCore.Transaction]
  let push: (PhoneRoute) -> Void
  var selection: Binding<Set<String>>? = nil
  @State private var limit = 40
  var body: some View {
    if rows.isEmpty {
      PhoneEmpty(title: L10n.text("No transactions"), symbol: "list.bullet.rectangle")
    } else {
      PhoneCard {
        ForEach(rows.prefix(limit)) { row in
          let selected = selection?.wrappedValue.contains(row.id) == true
          Button {
            if let selection {
              if selected { selection.wrappedValue.remove(row.id) } else { selection.wrappedValue.insert(row.id) }
            } else { push(.booking(row.id)) }
          } label: {
            PhoneRow(title: model.security(row.securityId)?.name ?? bookingLabel(row.type),
              detail: "\(WorkbenchFormat.dayLabel(row.date)) · \(bookingLabel(row.type))",
              symbol: selection != nil ? (selected ? "checkmark.circle.fill" : "circle")
                : (row.ownerType == "portfolio" ? "chart.line.uptrend.xyaxis" : "banknote"),
              value: WorkbenchFormat.money(row.amount, row.currency), next: selection == nil)
          }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
          Divider().padding(.leading, 54)
        }
      }
      if rows.count > limit {
        PhoneAction(title: L10n.text("Show more"), symbol: "ellipsis", prominent: false) { limit += 40 }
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
  @Environment(\.hidesFinancialValues) private var hidden
  let id: String
  let push: (PhoneRoute) -> Void
  let close: () -> Void
  @State private var deleting = false
  @State private var deletionStamp: DocumentStamp?
  @State private var reversal: PhoneDeliveryReversal?

  var body: some View {
    if let row = model.document.transactions.first(where: { $0.id == id }) {
      PhoneSection(bookingLabel(row.type)) {
        PhoneCard {
          PhoneRow(title: model.owner(row), detail: WorkbenchFormat.dayLabel(row.date), symbol: "list.bullet.rectangle",
                   value: WorkbenchFormat.money(row.amount, row.currency))
          if let security = model.security(row.securityId) {
            Button { push(.security(security.id)) } label: {
              PhoneRow(title: security.name, symbol: "chart.line.uptrend.xyaxis", next: true)
            }.buttonStyle(.plain)
            PhoneRow(title: L10n.text("Shares"), value: WorkbenchFormat.number(row.shares))
          }
          if let note = row.note, !note.isEmpty {
            FinancialContent(minHeight: 48) {
              PhoneRow(title: L10n.text("Note"), detail: note, symbol: "note.text")
            }
          }
          if let peer = BookingJournal(model.document).peer(of: row) {
            Button { push(.booking(peer.id)) } label: {
              PhoneRow(title: model.owner(peer), detail: bookingLabel(peer.type),
                symbol: "arrow.left.arrow.right", value: WorkbenchFormat.money(peer.amount, peer.currency), next: true)
            }.buttonStyle(.plain).accessibilityIdentifier("phone.booking.counterpart")
          }
          ForEach(Array(row.units.enumerated()), id: \.offset) { _, unit in
            PhoneRow(title: L10n.text(unit.type == "FEE" ? "Fees" : unit.type == "TAX" ? "Taxes" : "Gross amount"),
                     value: WorkbenchFormat.money(unit.amount, unit.currency))
          }
        }
      }
      PhoneAction(title: L10n.text("Edit Transaction"), symbol: "pencil") { push(.editBooking(id)) }.disabled(hidden)
      if BookingCopyDraft.supports(row, in: model.document) {
        PhoneAction(title: L10n.text("Duplicate …"), symbol: "plus.square.on.square", prominent: false) {
          guard let draft = BookingCopyDraft(sourceId: id, document: model.document, stamp: model.stamp) else { return }
          push(.copyBooking(PhoneBookingCopy(draft: draft)))
        }.disabled(hidden).accessibilityIdentifier("phone.booking.duplicate")
      }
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
      PhoneAction(title: L10n.text("Delete transaction"), symbol: "trash", prominent: false) {
        deletionStamp = model.stamp
        deleting = true
      }.disabled(hidden)
        .confirmationDialog(L10n.text("Delete this transaction?"), isPresented: $deleting, titleVisibility: .visible) {
          Button(L10n.text("Delete transaction"), role: .destructive) {
            if !hidden, let deletionStamp, model.session.requireCurrentDocument(deletionStamp),
              model.bookings.deleteTransaction(id) { close() }
          }
        } message: {
          Text(L10n.text("Linked entries are deleted together. You can undo this change."))
        }
    } else { PhoneEmpty(title: L10n.text("Transaction is no longer available"), symbol: "tray") }
  }
}

struct PhoneBookingEditor: View {
  @EnvironmentObject private var model: PhoneModel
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

  init(original: PortfolioCore.Transaction?, stamp: DocumentStamp,
       initialTarget: LedgerDetailTarget? = nil, defaults: BookingDefaults? = nil,
       copyDraft: BookingCopyDraft? = nil, close: @escaping () -> Void) {
    self.original = original
    self.copyDraft = copyDraft
    let seed = original ?? copyDraft?.source
    self.close = close
    _expected = State(initialValue: stamp)
    _date = State(initialValue: WorkbenchFormat.day(seed?.date) ?? Date())
    _time = State(initialValue: WorkbenchFormat.transactionTime(seed?.date))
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
    BookingSettlementDraft.counterpart(of: original, in: model.document)
  }
  private var destinationCurrency: String? {
    counterpart?.currency ?? model.document.accounts.first { $0.id == targetOwner }?.currency
  }

  var body: some View {
    FinancialContent(minHeight: 110) {
      PhoneSection(L10n.text("Transaction details")) {
        PhoneCard {
          if original == nil {
            Picker(L10n.text("Account or portfolio"), selection: $owner) {
              Text(L10n.text("Select an account")).tag("")
              ForEach(model.document.accounts.filter {
                $0.retired != true && (copyDraft == nil || $0.currency == copyDraft?.source.currency)
              }) { Text($0.name).tag("account:" + $0.id) }
              if copyDraft == nil {
                ForEach(model.document.portfolios.filter { $0.retired != true }) { Text($0.name).tag("portfolio:" + $0.id) }
              }
            }.padding(13).accessibilityIdentifier("phone.booking.owner")
            Picker(L10n.text("Type"), selection: $type) {
              ForEach(types, id: \.self) { Text(bookingLabel($0)).tag($0) }
            }.padding(13).accessibilityIdentifier("phone.booking.type")
            .onChange(of: owner) { ownerChanged() }
          } else if let original {
            PhoneRow(title: bookingLabel(type), detail: model.owner(original), symbol: "list.bullet.rectangle")
          }
          Divider()
          DatePicker(L10n.text("Date"), selection: $date, displayedComponents: .date).padding(13)
          PhoneField(label: L10n.text("Time"), value: $time).padding([.horizontal, .bottom], 13)
          if isPortfolio || type == "DIVIDENDS" || !security.isEmpty {
            Divider()
            Picker(L10n.text("Security"), selection: $security) {
              Text(L10n.text("None")).tag("")
              ForEach(model.document.securities) { Text($0.name).tag($0.id) }
            }.padding(13).accessibilityIdentifier("phone.booking.security")
          }
          if isTrade && original == nil {
            Picker(L10n.text("Reference Account"), selection: $peer) {
              Text(L10n.text("None")).tag("")
              ForEach(AssetVisibility.active.accounts(in: model.document)) { Text($0.name).tag($0.id) }
            }.padding(13)
              .onChange(of: peer) { if let account = model.document.accounts.first(where: { $0.id == peer }) { currency = account.currency } }
          }
          if type == "DIVIDENDS" {
            if let day = WorkbenchFormat.day(exDate.day) {
              DatePicker(L10n.text("Ex-Date"), selection: Binding(get: { day },
                set: { exDate.choose(WorkbenchFormat.iso($0)) }), displayedComponents: .date).padding(13)
              Button(L10n.text("Clear Ex-Date")) { exDate.clear() }.padding(13)
            } else {
              Button(L10n.text("Set Ex-Date")) { exDate.choose(WorkbenchFormat.iso(date)) }.padding(13)
            }
          }
        }
      }
      PhoneSection(L10n.text("Settlement")) {
        PhoneCard {
          if isTrade && editableCharges {
            Toggle(L10n.text("Calculate from price"), isOn: $trade.calculatesFromQuote).padding(13)
          }
          if usesQuote {
            PhoneField(label: L10n.text("Price"), value: $trade.quote, decimal: true).padding(13)
            if let suggested = BookingTradeDraft.suggestedPrice(model.security(security), date: WorkbenchFormat.iso(date)) {
              Button(L10n.text("Use latest quote")) { trade.quote = suggested.value }.padding(.horizontal, 13)
            }
            if let result = try? trade.calculate(type: type, shares: shares, fees: fee, taxes: tax,
               rate: foreignPair == nil ? nil : foreignGross.rate) {
              PhoneRow(title: L10n.text("Amount"), value: WorkbenchFormat.money(result.total, currency))
            }
          } else {
            PhoneField(label: L10n.text("Amount"), value: $amount, decimal: true).padding(13)
          }
          PhoneRow(title: L10n.text("Currency"), value: currency, sensitive: false)
          if isPortfolio {
            PhoneField(label: L10n.text("Shares"), value: $shares, decimal: true).padding(13)
          }
          if showsCharges {
            if editableCharges {
              PhoneField(label: L10n.text("Fees"), value: $fee, decimal: true).padding(13)
              PhoneField(label: L10n.text("Taxes"), value: $tax, decimal: true).padding(13)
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
            }.padding(13).accessibilityIdentifier("phone.booking.destination")
          }
          if !isPortfolio, let destinationCurrency, currency != destinationCurrency,
             counterpart != nil || (type == "TRANSFER_OUT" && original == nil) {
            PhoneField(label: L10n.text("%@ (%@)", L10n.text("Target amount"), destinationCurrency),
              value: $targetAmount, decimal: true).padding(13)
          }
          if let pair = foreignPair {
            PhoneField(label: L10n.text("Exchange rate"), value: $foreignGross.rate, decimal: true).padding(13)
            if !usesQuote {
              PhoneField(label: L10n.text("%@ (%@)", L10n.text("Gross Amount in Foreign Currency"), pair.base),
                value: $foreignGross.amount, decimal: true).padding(13)
            }
          }
        }
      }
      PhoneCard { PhoneField(label: L10n.text("Note"), value: $note).padding(13) }
      PhoneAction(title: L10n.text(copyDraft == nil ? "Save transaction" : "Save as New Transaction"),
        symbol: "checkmark") { save() }
        .accessibilityIdentifier("phone.booking.save")
        .disabled(owner.isEmpty || (!usesQuote && amount.isEmpty))
      if original == nil && copyDraft == nil {
        PhoneAction(title: L10n.text("Save & New"), symbol: "plus", prominent: false) { save(andNew: true) }
          .disabled(owner.isEmpty || (!usesQuote && amount.isEmpty))
      }
    }
    PhoneAction(title: L10n.text("Cancel"), symbol: "xmark", prominent: false, action: close)
      .onAppear {
        guard !prepared else { return }
        prepared = true
        if let original {
          foreignGross = ForeignGrossDraft(original: original, pair: foreignPair)
          targetAmount = counterpart?.amount ?? ""
        } else {
          if copyDraft != nil, !model.document.accounts.contains(where: { $0.id == ownerID && $0.retired != true }) {
            owner = ""
          }
          ownerChanged()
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

  private func save(andNew: Bool = false) {
    guard !hidden, model.session.requireCurrentDocument(expected) else { return }
    do {
      if let copyDraft {
        let transaction = try copyDraft.transaction(ownerId: ownerID, type: type, date: date,
          time: time, amount: amount, note: note, in: model.document, stamp: model.stamp)
        if model.bookings.saveTransaction(transaction) { close() }
        return
      }
      let booking = try BookingSettlementDraft(ownerType: isPortfolio ? "portfolio" : "account",
        ownerId: ownerID, type: type, date: date, time: time, amount: amount, currency: currency,
        shares: shares, securityId: security, note: note, peer: peer, target: targetOwner,
        targetAmount: targetAmount, fee: fee, tax: tax, foreignGross: foreignGross,
        exDate: exDate, trade: trade).prepare(in: model.document, original: original)
      if model.bookings.saveTransaction(booking.transaction, peerAccountId: nonempty(peer),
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
