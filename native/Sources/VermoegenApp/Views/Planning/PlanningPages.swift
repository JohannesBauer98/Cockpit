import Foundation
import PortfolioCore
import SwiftUI

struct WatchlistsPage: View {
  @ObservedObject var model: AppModel
  let onSecurity: (String) -> Void
  @Environment(\.assetVisibility) private var visibility
  @State private var selectedID: String?
  @State private var editing: EditableItem<Watchlist>?

  var body: some View {
    let lists = model.document.watchlists
    VStack(alignment: .leading, spacing: WorkbenchStyle.pageSpacing) {
      PageTitle(
        title: "Watchlists", subtitle: L10n.text("Follow securities in personal lists.")
      ) {
        Button {
          editing = EditableItem(row: nil)
        } label: {
          Label(L10n.text("Add watchlist"), systemImage: "plus")
        }.buttonStyle(.borderedProminent)
      }
      QuoteUpdateProgress(model: model)
      DataWarnings(
        title: L10n.text("Quote Update Notes"), messages: model.quoteWarnings, maxMessageHeight: 120)
      if lists.isEmpty {
        Panel {
          EmptyPanel(
            L10n.text("No watchlists"),
            L10n.text("Create a list for securities you want to follow."),
            symbol: "star")
        }
      } else {
        browser(lists)
      }
    }
    .frame(maxHeight: .infinity, alignment: .topLeading)
    .onChange(of: lists.map(\.id)) { _, ids in
      if let selectedID, !ids.contains(selectedID) { self.selectedID = nil }
    }
    .sheet(item: $editing) { item in
      WatchlistSheet(row: item.row, model: model)
    }
  }

  private func browser(_ lists: [Watchlist]) -> some View {
    let allTitle = L10n.text("All")
    let membership = WatchlistMembership(
      lists: lists, securities: visibility.securities(in: model.document))
    let selected = lists.first { $0.id == selectedID }
    let members = selected.map { membership.byList[$0.id, default: []] } ?? membership.all
    return Panel {
      HStack(spacing: 0) {
        VStack(alignment: .leading, spacing: 12) {
          Text(L10n.text("My Watchlists")).font(.headline).accessibilityAddTraits(.isHeader)
            .padding(.horizontal, 8)
          ScrollView {
            LazyVStack(alignment: .leading, spacing: 3) {
              selectorRow(allTitle, icon: "list.bullet", id: nil, count: membership.all.count)
              Divider().padding(.vertical, 3).padding(.horizontal, 8)
              ForEach(lists) { list in
                selectorRow(
                  list.name, icon: "star", id: list.id,
                  count: membership.byList[list.id, default: []].count)
              }
            }
          }
        }
        .padding(12)
        .frame(width: 216)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(WorkbenchStyle.background)
        Divider()
        VStack(alignment: .leading, spacing: 16) {
          detailHeader(title: selected?.name ?? allTitle, list: selected, members: members)
          if members.isEmpty {
            Text(
              (selected?.securityIds.isEmpty ?? !membership.hasAssignments)
                ? L10n.text("No securities assigned yet.")
                : L10n.text("No visible securities.")
            )
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, minHeight: 120)
          } else {
            WatchlistSecurityTable(members: members, onSecurity: onSecurity)
              .id(selected?.id)
          }
        }
        .padding(WorkbenchStyle.panelInset)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      }
      .clipShape(RoundedRectangle(cornerRadius: WorkbenchStyle.panelCorner))
    }
  }

  private func selectorRow(_ title: String, icon: String, id: String?, count: Int) -> some View {
    let isSelected = selectedID == id
    return Button {
      selectedID = id
    } label: {
      HStack(spacing: 9) {
        Image(systemName: icon).frame(width: 16).accessibilityHidden(true)
        Text(title).lineLimit(2).fontWeight(isSelected ? .semibold : .regular)
        Spacer(minLength: 4)
        Text(count, format: .number)
          .font(.caption.monospacedDigit())
          .padding(.horizontal, 7)
          .padding(.vertical, 3)
          .background(.primary.opacity(0.07), in: Capsule())
          .accessibilityHidden(true)
      }
      .padding(.horizontal, 8)
      .padding(.vertical, 5)
      .frame(minHeight: 36)
      .foregroundStyle(isSelected ? WorkbenchStyle.teal : .primary)
      .background {
        if isSelected { RoundedRectangle(cornerRadius: 8).fill(WorkbenchStyle.teal.opacity(0.14)) }
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityValue(L10n.text("Visible securities: %@", String(count)))
    .accessibilityAddTraits(isSelected ? .isSelected : [])
    .help(title)
  }

  private func detailHeader(title: String, list: Watchlist?, members: [Security]) -> some View {
    let heading = VStack(alignment: .leading, spacing: 4) {
      Text(title).font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
      Text(L10n.text("Visible securities: %@", String(members.count)))
        .font(.subheadline).foregroundStyle(.secondary)
    }
    let actions = HStack(spacing: 8) {
      SelectionQuoteUpdateMenu(model: model, securities: members, title: L10n.text("Update quotes"))
      if let list {
        Button {
          editing = EditableItem(row: list)
        } label: {
          Label(L10n.text("Edit"), systemImage: "pencil")
        }
        .buttonStyle(.bordered)
        .help(L10n.text("Edit %@", list.name))
      }
    }.fixedSize()
    return ViewThatFits(in: .horizontal) {
      HStack(spacing: 12) {
        heading
        Spacer(minLength: 0)
        actions
      }
      VStack(alignment: .leading, spacing: 8) {
        heading
        actions
      }
    }
  }
}

struct WatchlistMembership {
  let byList: [String: [Security]]
  let all: [Security]
  let hasAssignments: Bool

  init(lists: [Watchlist], securities: [Security]) {
    let securitiesByID = Dictionary(
      securities.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    var byList: [String: [Security]] = [:]
    var all: [Security] = []
    var allIDs: Set<String> = []
    for list in lists {
      var listIDs: Set<String> = []
      let members = list.securityIds.compactMap { id in
        listIDs.insert(id).inserted ? securitiesByID[id] : nil
      }
      byList[list.id] = members
      all.append(contentsOf: members.filter { allIDs.insert($0.id).inserted })
    }
    self.byList = byList
    self.all = all
    hasAssignments = lists.contains { !$0.securityIds.isEmpty }
  }
}

private struct WatchlistSecurityTable: View {
  @State private var order: [TableColumnSort<Security>] = []
  let members: [Security]
  let onSecurity: (String) -> Void

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: 8)
    let rows = sortedTableRows(members, using: order)
    VStack(spacing: 0) {
      HStack(spacing: 12) {
        TableSortHeader(title: L10n.text("Security"),
          comparator: .text("name", { assetStatusLabel($0.name, retired: $0.retired) }), order: $order)
          .frame(maxWidth: .infinity, alignment: .leading)
        TableSortHeader(title: L10n.text("Identifier"), comparator: .text("identifier", {
          [$0.ticker, $0.isin, $0.wkn].compactMap { $0 }.first { !$0.isEmpty }
        }), order: $order).frame(width: 110, alignment: .leading)
        TableSortHeader(title: L10n.text("Currency"), comparator: .text("currency", { $0.currency }), order: $order)
          .frame(width: 70, alignment: .leading)
        Color.clear.frame(width: 14, height: 14).accessibilityHidden(true)
      }
      .padding(.horizontal, 14)
      .font(.subheadline.weight(.semibold))
      .padding(.vertical, 9)
      .background(WorkbenchStyle.background)
      .accessibilityAddTraits(.isHeader)
      Divider()
      ScrollView {
        LazyVStack(spacing: 0) {
          ForEach(rows) { security in
            Button {
              onSecurity(security.id)
            } label: {
              columns(
                name: assetStatusLabel(security.name, retired: security.retired),
                identifier: [security.ticker, security.isin, security.wkn]
                  .compactMap { $0 }.first { !$0.isEmpty } ?? "—",
                currency: security.currency
              ) {
                Image(systemName: "chevron.right")
                  .font(.caption.weight(.medium)).foregroundStyle(.secondary)
              }
              .padding(.vertical, 8)
              .frame(minHeight: 36)
              .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if security.id != rows.last?.id { Divider() }
          }
        }
      }
    }
    .clipShape(shape)
    .overlay { shape.strokeBorder(WorkbenchStyle.panelBorder).allowsHitTesting(false) }
  }

  private func columns<Trailing: View>(
    name: String, identifier: String, currency: String, @ViewBuilder trailing: () -> Trailing
  ) -> some View {
    HStack(spacing: 12) {
      Text(name).fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
      Text(identifier).lineLimit(1).truncationMode(.middle).help(identifier)
        .frame(width: 110, alignment: .leading)
      Text(currency).frame(width: 70, alignment: .leading)
      trailing().frame(width: 14, height: 14).accessibilityHidden(true)
    }
    .padding(.horizontal, 14)
  }
}

private struct WatchlistSheet: View {
  let row: Watchlist?
  @ObservedObject var model: AppModel
  @Environment(\.dismiss) private var dismiss
  @Environment(\.assetVisibility) private var visibility
  @State private var name: String
  @State private var members: Set<String>
  @State private var search = ""
  @State private var error: String?
  @State private var deleting = false

  init(row: Watchlist?, model: AppModel) {
    self.row = row
    self.model = model
    _name = State(initialValue: row?.name ?? "")
    _members = State(initialValue: Set(row?.securityIds ?? []))
  }

  var body: some View {
    SheetLayout(
      title: row == nil ? L10n.text("Add watchlist") : L10n.text("Edit watchlist"),
      subtitle: nil,
      error: error, actionTitle: L10n.text("Save"), cancel: { dismiss() }, submit: save
    ) {
      TextField("Name", text: $name)
      Section(L10n.text("%@ selected", String(members.count))) {
        SearchField(placeholder: L10n.text("Search for a security"), value: $search)
        ForEach(
          visibility.securities(in: model.document).filter {
            search.isEmpty || $0.name.localizedStandardContains(search)
              || $0.isin?.localizedStandardContains(search) == true
          }
        ) { item in
          Toggle(
            assetStatusLabel(item.name, retired: item.retired),
            isOn: Binding(
              get: { members.contains(item.id) },
              set: { selected in
                if selected { members.insert(item.id) } else { members.remove(item.id) }
              })
          ).toggleStyle(.checkbox)
        }
      }
      if row != nil {
        Button(L10n.text("Delete watchlist …"), role: .destructive) { deleting = true }
      }
    }
    .confirmationDialog(L10n.text("Delete watchlist?"), isPresented: $deleting) {
      Button(L10n.text("Delete"), role: .destructive, action: remove)
    }
  }

  private func save() {
    if model.updateDocument(
      "Watchlist gespeichert",
      { document in
        let name = try WorkbenchFormat.validatedName(name)
        let ids = (row?.securityIds ?? []).filter { members.contains($0) }
        let newIds = document.securities.map(\.id).filter {
          members.contains($0) && !ids.contains($0)
        }
        upsert(
          Watchlist(id: row?.id ?? UUID().uuidString, name: name, securityIds: ids + newIds),
          in: &document.watchlists)
      })
    {
      dismiss()
    } else {
      error = model.error
      model.error = nil
    }
  }

  private func remove() {
    guard let row else { return }
    if model.updateDocument("Watchlist gelöscht", { $0.watchlists.removeAll { $0.id == row.id } }) {
      dismiss()
    } else {
      error = model.error
      model.error = nil
    }
  }
}

private let planTypes = [
  ("PURCHASE_OR_DELIVERY", L10n.text("Security purchase or inbound delivery")),
  ("DEPOSIT", L10n.text("Deposit")),
  ("REMOVAL", L10n.text("Withdrawal")), ("INTEREST", L10n.text("Interest")),
]

struct PlansPage: View {
  @ObservedObject var model: AppModel
  @State private var editor: EditableItem<InvestmentPlan>?
  @State private var schedule: InvestmentPlan?

  var body: some View {
    PageTitle(
      title: L10n.text("Investment Plans"),
      subtitle: L10n.text("Manage recurring purchases and account transactions.")
    ) {
      Button {
        editor = EditableItem(row: nil)
      } label: {
        Label(L10n.text("Add investment plan"), systemImage: "plus")
      }.buttonStyle(.borderedProminent)
    }
    Panel {
      VStack(alignment: .leading, spacing: 8) {
        PanelTitle(
          L10n.text("Investment Plans"), L10n.text("Review dates and generate due transactions")
        ).padding(
          [.top, .horizontal], 14)
        if model.document.plans.isEmpty {
          EmptyPanel(
            L10n.text("No investment plans"),
            L10n.text("Create an investment plan to record recurring transactions."),
            symbol: "calendar.badge.clock")
        } else {
          table
        }
      }
    }
    .sheet(item: $editor) { item in PlanSheet(row: item.row, model: model) }
    .sheet(item: $schedule) { row in ScheduleSheet(row: row, model: model) }
  }

  private var table: some View {
    SortableTable(model.document.plans) { sort in
      TableColumn(L10n.text("Investment plan"), sortUsing: sort.text("plan", { $0.name })) { row in
        Button {
          schedule = row
        } label: {
          VStack(alignment: .leading, spacing: 2) {
            Text(row.name).fontWeight(.medium).lineLimit(1)
            Text(
              planTypes.first { $0.0 == (row.type ?? "PURCHASE_OR_DELIVERY") }?.1 ?? row.type ?? "—"
            ).font(.caption2).foregroundStyle(.secondary)
          }
        }.buttonStyle(.plain)
      }.width(min: 130, ideal: 210)
      TableColumn(L10n.text("Start date"), sortUsing: sort.text("start", { $0.start })) { row in Text(WorkbenchFormat.dayLabel(row.start)) }.width(
        min: 74, ideal: 92)
      TableColumn(L10n.text("Interval"), sortUsing: sort.number("interval", { $0.interval > 100 ? Double($0.interval - 100) * 7 : Double($0.interval) * 365.25 / 12 })) { row in
        Text(
          row.interval > 100
            ? L10n.text("Every %@ wk.", String(row.interval - 100))
            : L10n.text("Every %@ mo.", String(row.interval)))
      }.width(min: 69, ideal: 89)
      TableColumn(L10n.text("Amount"), sortUsing: sort.decimal("amount", { $0.amount })) { row in
        FinancialValue(WorkbenchFormat.money(row.amount, currency(row))).monospacedDigit()
      }.width(min: 72)
      TableColumn(L10n.text("Executions"), sortUsing: sort.number("executions", { Double($0.transactionIds.count) })) { row in
        Text(String(row.transactionIds.count)).monospacedDigit()
      }.width(min: 69)
      TableColumn(" ") { row in
        HStack {
          Button {
            schedule = row
          } label: {
            Image(systemName: "calendar")
          }.buttonStyle(.borderless).help(L10n.text("Check due dates"))
          EditButton(label: L10n.text("Edit investment plan")) { editor = EditableItem(row: row) }
        }
      }.width(52)
    }.tableStyle(.inset(alternatesRowBackgrounds: true)).frame(
      height: tableHeight(model.document.plans.count, rowHeight: 36))
  }

  private func currency(_ row: InvestmentPlan) -> String {
    let account =
      row.accountId
      ?? model.document.portfolios.first { $0.id == row.portfolioId }?.referenceAccountId
    return model.document.accounts.first { $0.id == account }?.currency
      ?? model.document.baseCurrency
  }
}

struct PlanSheet: View {
  let row: InvestmentPlan?
  private let launch: SecurityPlanLaunch?
  @ObservedObject var model: AppModel
  @Environment(\.dismiss) private var dismiss
  @Environment(\.assetVisibility) private var visibility
  @State private var name: String
  @State private var type: String
  @State private var account: String
  @State private var portfolio: String
  @State private var security: String
  @State private var date: Date
  @State private var interval: Int
  @State private var weekly: Bool
  @State private var amount: String
  @State private var fees: String
  @State private var taxes: String
  @State private var note: String
  @State private var autoGenerate: Bool
  @State private var error: String?
  @State private var deleting = false

  init(row: InvestmentPlan?, model: AppModel, launch: SecurityPlanLaunch? = nil) {
    self.row = row
    self.model = model
    self.launch = launch
    _name = State(initialValue: row?.name ?? "")
    _type = State(initialValue: row?.type ?? "PURCHASE_OR_DELIVERY")
    _account = State(initialValue: row?.accountId ?? "")
    _portfolio = State(initialValue: row?.portfolioId ?? "")
    let selectedSecurity = launch?.security(in: model.document, project: model.documentIdentity)
    _security = State(initialValue: row?.securityId ?? selectedSecurity?.id ?? "")
    _date = State(initialValue: WorkbenchFormat.day(row?.start) ?? Date())
    _interval = State(initialValue: (row?.interval ?? 1) % 100)
    _weekly = State(initialValue: (row?.interval ?? 1) > 100)
    _amount = State(initialValue: row?.amount ?? "")
    _fees = State(initialValue: row?.fees ?? "")
    _taxes = State(initialValue: row?.taxes ?? "")
    _note = State(initialValue: row?.note ?? "")
    _autoGenerate = State(initialValue: row?.autoGenerate ?? false)
  }

  var body: some View {
    SheetLayout(
      title: row == nil ? L10n.text("Add investment plan") : L10n.text("Edit investment plan"),
      subtitle: nil,
      error: error, actionTitle: L10n.text("Save"), cancel: { dismiss() }, submit: save
    ) {
      TextField("Name", text: $name)
      Picker(L10n.text("Transaction type"), selection: $type) {
        ForEach(planTypes, id: \.0) { Text($0.1).tag($0.0) }
      }
      if type == "PURCHASE_OR_DELIVERY" {
        Picker(L10n.text("Security"), selection: $security) {
          Text(L10n.text("Please select")).tag("")
          ForEach(visibility.securities(in: model.document, retaining: [security])) {
            Text(assetStatusLabel($0.name, retired: $0.retired)).tag($0.id)
          }
        }
        Picker(L10n.text("Portfolio"), selection: $portfolio) {
          Text(L10n.text("Please select")).tag("")
          ForEach(visibility.portfolios(in: model.document, retaining: [portfolio])) {
            Text(assetStatusLabel($0.name, retired: $0.retired)).tag($0.id)
          }
        }
      }
      Picker(L10n.text("Account"), selection: $account) {
        Text(
          type == "PURCHASE_OR_DELIVERY"
            ? L10n.text("Inbound delivery without an account transaction") : L10n.text("Please select")
        )
        .tag("")
        ForEach(model.document.accounts) { Text("\($0.name) · \($0.currency)").tag($0.id) }
      }
      DatePicker(L10n.text("Start date"), selection: $date, displayedComponents: .date)
      Stepper(L10n.text("Interval: %@", String(interval)), value: $interval, in: 1...99)
      Picker(L10n.text("Time unit"), selection: $weekly) {
        Text(L10n.text("Months")).tag(false)
        Text(L10n.text("Weeks")).tag(true)
      }
      TextField(L10n.text("Amount in account currency"), text: $amount)
      if type == "PURCHASE_OR_DELIVERY" {
        TextField(L10n.text("Fees included in amount"), text: $fees)
      }
      TextField(L10n.text("Taxes included in amount"), text: $taxes)
      TextField(L10n.text("Note"), text: $note, axis: .vertical).lineLimit(2...3)
      Toggle(L10n.text("Generate due transactions automatically"), isOn: $autoGenerate)
      if autoGenerate {
        Text(L10n.text("When you open this file and daily while it remains open."))
          .font(.caption).foregroundStyle(.secondary)
      }
      if row != nil {
        Button(L10n.text("Delete investment plan …"), role: .destructive) { deleting = true }
      }
    }
    .confirmationDialog(L10n.text("Delete investment plan?"), isPresented: $deleting) {
      Button(L10n.text("Delete"), role: .destructive, action: remove)
    } message: {
      Text(L10n.text("Existing transactions remain in the transaction journal."))
    }
  }

  private func save() {
    if model.updateDocument(
      "Sparplan gespeichert",
      { document in
        let name = try WorkbenchFormat.validatedName(name)
        let purchase = type == "PURCHASE_OR_DELIVERY"
        let amount = try cents(self.amount, label: L10n.text("Amount"))
        let fees = try cents(
          purchase ? self.fees : "0", label: L10n.text("Fees"), defaultZero: true)
        let taxes = try cents(self.taxes, label: L10n.text("Taxes"), defaultZero: true)
        guard (WorkbenchFormat.decimal(amount) ?? 0) > 0,
          (WorkbenchFormat.decimal(fees) ?? 0) + (WorkbenchFormat.decimal(taxes) ?? 0)
            <= (WorkbenchFormat.decimal(amount) ?? 0)
        else {
          throw ViewInputError(
            L10n.text("The amount must be positive and cover fees and taxes."))
        }
        let plan = InvestmentPlan(
          id: row?.id ?? UUID().uuidString, name: name, note: optional(note),
          securityId: purchase ? optional(security) : nil,
          portfolioId: purchase ? optional(portfolio) : nil, accountId: optional(account),
          autoGenerate: autoGenerate, start: WorkbenchFormat.iso(date) + "T00:00",
          interval: interval + (weekly ? 100 : 0), amount: amount, fees: fees, taxes: taxes,
          type: type, transactionIds: row?.transactionIds ?? [], sourcePath: row?.sourcePath)
        try applyInvestmentPlanDraft(
          plan, launch: launch, project: model.documentIdentity, to: &document)
      })
    {
      dismiss()
    } else {
      error = model.error
      model.error = nil
    }
  }

  private func cents(_ value: String, label: String, defaultZero: Bool = false) throws -> String {
    let amount = try WorkbenchFormat.localizedDecimal(
      defaultZero && value.isEmpty ? "0" : value, label: label)
    if amount.range(of: #"^\d+(\.\d{1,2})?$"#, options: .regularExpression) == nil {
      throw ViewInputError(L10n.text("%@ must be accurate to the cent.", label))
    }
    return amount
  }

  private func remove() {
    guard let row else { return }
    if model.updateDocument("Sparplan gelöscht", { $0.plans.removeAll { $0.id == row.id } }) {
      dismiss()
    } else {
      error = model.error
      model.error = nil
    }
  }
}

private struct ScheduleSheet: View {
  let row: InvestmentPlan
  @ObservedObject var model: AppModel
  @Environment(\.dismiss) private var dismiss
  @State private var until = Date()
  @State private var dates: [String] = []
  @State private var checked = false
  @State private var snapshot: PlanPreviewSnapshot?
  @State private var openedIdentity: UUID
  @State private var error: String?

  init(row: InvestmentPlan, model: AppModel) {
    self.row = row
    self.model = model
    _openedIdentity = State(initialValue: model.documentIdentity)
  }

  var body: some View {
    SheetLayout(
      title: L10n.text("Run investment plan"), subtitle: row.name, error: error,
      actionTitle: L10n.text("Generate transactions"), cancel: { dismiss() }, submit: save
    ) {
      DatePicker(L10n.text("Dates through"), selection: $until, displayedComponents: .date)
      Button(L10n.text("Check due dates"), action: preview)
      if checked {
        if dates.isEmpty {
          Text(L10n.text("No executions are due.")).foregroundStyle(.secondary)
        } else {
          Section(L10n.text("Due dates: %@", String(dates.count))) {
            ForEach(dates, id: \.self) { Text(WorkbenchFormat.dayLabel($0)).monospacedDigit() }
          }
        }
      }
    }.onChange(of: until) { _, _ in
      checked = false
      snapshot = nil
      dates = []
      error = nil
    }
  }

  private func preview() {
    do {
      guard model.databaseReady else {
        throw ViewInputError(L10n.text("The database is unavailable."))
      }
      guard openedIdentity == model.documentIdentity,
        model.document.plans.first(where: { $0.id == row.id }) == row
      else {
        throw ViewInputError(
          L10n.text(
            "The portfolio or investment plan changed. Reopen this window."))
      }
      let captured = try PlanPreviewSnapshot.create(document: model.document,
        identity: model.documentIdentity, revision: model.documentRevision,
        planId: row.id, until: WorkbenchFormat.iso(until))
      snapshot = captured
      dates = captured.dates
      checked = true
      error = nil
    } catch let failure { snapshot = nil; checked = false; dates = []; error = failure.localizedDescription }
  }

  private func save() {
    guard checked, let snapshot, !dates.isEmpty else {
      error = L10n.text("Check the due dates first.")
      return
    }
    guard snapshot.until == WorkbenchFormat.iso(until),
      snapshot.isCurrent(
        document: model.document,
        identity: model.documentIdentity, revision: model.documentRevision,
        databaseReady: model.databaseReady)
    else {
      error = L10n.text(
        "The portfolio or investment plan changed since the preview. Check again.")
      return
    }
    if model.updateDocument(
      "Sparplanbuchungen erzeugt",
      { document in
        guard
          snapshot.isCurrent(
            document: document, identity: model.documentIdentity,
            revision: model.documentRevision, databaseReady: model.databaseReady)
        else {
          throw ViewInputError(
            L10n.text(
              "The portfolio or investment plan changed since the preview. Check again."
            ))
        }
        guard let index = document.plans.firstIndex(where: { $0.id == row.id }) else {
          throw ViewInputError(L10n.text("The investment plan is missing."))
        }
        let result = try generatePlanTransactions(
          document, planId: row.id, until: WorkbenchFormat.iso(until),
          allocateId: { UUID().uuidString })
        guard result.dates == dates else {
          throw ViewInputError(
            L10n.text("The due dates changed. Check them again."))
        }
        document.transactions.append(contentsOf: result.transactions)
        document.plans[index].transactionIds = result.planTransactionIds
      })
    {
      dismiss()
    } else {
      error = model.error
      model.error = nil
    }
  }
}
