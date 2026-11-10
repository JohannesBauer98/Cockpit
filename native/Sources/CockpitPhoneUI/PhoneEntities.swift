import AppCharts
import AppContracts
import AppPresentation
import PortfolioCore
import SwiftUI

enum PhoneEntity: String, Hashable {
  case security, account, portfolio, group, watchlist, plan

  var title: String {
    switch self {
    case .security: L10n.text("Security")
    case .account: L10n.text("Cash account")
    case .portfolio: L10n.text("Securities account")
    case .group: L10n.text("Account Group")
    case .watchlist: L10n.text("Watchlist")
    case .plan: L10n.text("Investment Plan")
    }
  }
  var icon: String {
    switch self {
    case .security: "chart.line.uptrend.xyaxis"
    case .account: "building.columns"
    case .portfolio: "briefcase"
    case .group: "folder"
    case .watchlist: "star"
    case .plan: "calendar.badge.clock"
    }
  }
  func route(_ id: String) -> PhoneRoute {
    switch self {
    case .security: .security(id)
    case .account: .account(id)
    case .portfolio: .portfolio(id)
    case .group: .group(id)
    case .watchlist: .watchlist(id)
    case .plan: .plan(id)
    }
  }
  func rows(_ document: PortfolioDocument) -> [PhoneEntityRow] {
    switch self {
    case .security: document.securities.map { .init(id: $0.id, name: $0.name, detail: $0.isin ?? $0.currency) }
    case .account: document.accounts.map { .init(id: $0.id, name: $0.name, detail: $0.currency) }
    case .portfolio: document.portfolios.map { .init(id: $0.id, name: $0.name, detail: nil) }
    case .group: (document.portfolioGroups ?? []).map {
      .init(id: $0.id, name: $0.name, detail: L10n.text("Members: %@", String($0.accountIds.count + $0.portfolioIds.count)))
    }
    case .watchlist: document.watchlists.map {
      .init(id: $0.id, name: $0.name, detail: L10n.text("Securities: %@", String($0.securityIds.count)))
    }
    case .plan: document.plans.map { .init(id: $0.id, name: $0.name, detail: WorkbenchFormat.dayLabel($0.start)) }
    }
  }
}

struct PhoneEntityRow: Identifiable {
  let id: String
  let name: String
  let detail: String?
}

struct PhoneEntityDetail: View {
  @EnvironmentObject private var model: PhoneModel
  let route: PhoneRoute
  @State private var quoteInterval = false
  let push: (PhoneRoute) -> Void
  let importLedger: (PhoneImportKind, LedgerDetailTarget) -> Void
  let importQuotes: (String) -> Void

  var body: some View {
    switch route {
    case .security(let id):
      if let row = model.security(id) { security(row) } else { missing }
    case .account(let id): ledger(.account(id))
    case .portfolio(let id): ledger(.portfolio(id))
    case .group(let id):
      if let row = model.document.portfolioGroups?.first(where: { $0.id == id }) {
        summary(row.name, subtitle: nil, kind: .group, id: id)
        PhoneSection(L10n.text("Members")) {
          PhoneCard {
            ForEach(model.document.accounts.filter { row.accountIds.contains($0.id) }) { account in
              Button { push(.account(account.id)) } label: {
                PhoneRow(title: account.name, symbol: "building.columns",
                  value: WorkbenchFormat.percent(Double(row.accountWeight(account.id)) / 100), sensitive: false, next: true)
              }.buttonStyle(.plain)
            }
            ForEach(model.document.portfolios.filter { row.portfolioIds.contains($0.id) }) { portfolio in
              Button { push(.portfolio(portfolio.id)) } label: {
                PhoneRow(title: portfolio.name, symbol: "briefcase",
                  value: WorkbenchFormat.percent(Double(row.portfolioWeight(portfolio.id)) / 100), sensitive: false, next: true)
              }.buttonStyle(.plain)
            }
          }
        }
        PhoneAction(title: L10n.text("Use as report scope"), symbol: "line.3.horizontal.decrease.circle") {
          model.reportScopeSelection = .group(id); push(.home)
        }
        PhoneAction(title: L10n.text("Open transactions"), symbol: "list.bullet.rectangle", prominent: false) {
          push(.journal(.group(id)))
        }
      } else { missing }
    case .watchlist(let id):
      if let row = model.document.watchlists.first(where: { $0.id == id }) {
        summary(row.name, subtitle: nil, kind: .watchlist, id: id)
        PhoneSection(L10n.text("Securities")) {
          if row.securityIds.isEmpty { PhoneEmpty(title: L10n.text("No securities found"), symbol: "star") }
          else {
            PhoneCard {
              ForEach(row.securityIds.compactMap(model.security)) { item in
                Button { push(.security(item.id)) } label: {
                  PhoneRow(title: item.name, detail: item.isin ?? item.currency,
                           symbol: "chart.line.uptrend.xyaxis", next: true)
                }.buttonStyle(.plain)
              }
            }
          }
        }
      } else { missing }
    case .plan(let id):
      if let row = model.document.plans.first(where: { $0.id == id }) { plan(row) } else { missing }
    default: EmptyView()
    }
  }

  private var missing: some View { PhoneEmpty(title: L10n.text("Item is no longer available"), symbol: "tray") }

  private func summary(_ name: String, subtitle: String?, kind: PhoneEntity, id: String) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      PhoneCard { PhoneRow(title: name, detail: subtitle, symbol: kind.icon) }
      PhoneAction(title: L10n.text("Edit"), symbol: "pencil", prominent: false) { push(.editEntity(kind, id)) }
    }
  }

  @ViewBuilder private func ledger(_ target: LedgerDetailTarget) -> some View {
    if let owner = target.resolve(in: model.document) {
      switch owner {
      case .account(let row):
        summary(row.name, subtitle: row.currency, kind: .account, id: row.id)
        ledgerActions(target, note: row.note, inactive: row.retired == true)
      case .portfolio(let row):
        summary(row.name, subtitle: nil, kind: .portfolio, id: row.id)
        ledgerActions(target, note: row.note, inactive: row.retired == true)
      }
      PhoneLedgerReport(owner: owner, push: push)
    } else { missing }
  }

  @ViewBuilder private func ledgerActions(_ target: LedgerDetailTarget, note: String?, inactive: Bool) -> some View {
    if inactive {
      PhoneCard { PhoneRow(title: L10n.text("Inactive"), symbol: "archivebox") }
    } else {
      ledgerImportActions(target)
    }
    if let note, !note.isEmpty {
      PhoneCard {
        FinancialContent(minHeight: 48) {
          PhoneRow(title: L10n.text("Note"), detail: note, symbol: "note.text")
        }
      }
    }
    PhoneAction(title: L10n.text("Open transactions"), symbol: "list.bullet.rectangle", prominent: false) {
      push(.journal(.owner(target)))
    }.accessibilityIdentifier("phone.ledger.open-transactions")
  }

  private func ledgerImportActions(_ target: LedgerDetailTarget) -> some View {
    Menu {
      Button(L10n.text("CSV transactions")) { importLedger(.csv, target) }
      Button(L10n.text("PDF statements")) { importLedger(.pdf, target) }
    } label: {
      Label(L10n.text("Import transactions"), systemImage: "square.and.arrow.down")
        .frame(minHeight: 44)
    }.buttonStyle(.bordered)
  }

  @ViewBuilder private func security(_ row: Security) -> some View {
    summary(row.name, subtitle: [row.ticker, row.isin, row.currency].compactMap { $0 }.joined(separator: " · "),
            kind: .security, id: row.id)
    let prices = Dictionary(row.prices.map { ($0.date, $0) }, uniquingKeysWith: { _, last in last })
      .values.sorted { $0.date > $1.date }
    let end = WorkbenchFormat.day(prices.first?.date) ?? Date()
    let from = WorkbenchFormat.calendar.date(byAdding: .year, value: -1, to: end).map(WorkbenchFormat.iso) ?? ""
    PhoneSection(L10n.text("Quotes")) {
      if prices.isEmpty { PhoneEmpty(title: L10n.text("No historical quotes"), symbol: "chart.line.uptrend.xyaxis") }
      else {
        PhoneCard {
          PhoneRow(title: L10n.text("Latest quote"), detail: WorkbenchFormat.dayLabel(row.latest?.date ?? prices.first?.date),
                   value: WorkbenchFormat.quote(row.latest?.value ?? prices.first?.value, row.currency))
          Picker(L10n.text("Quote period"), selection: $quoteInterval) {
            Text(L10n.text("1 year")).tag(false)
            Text(L10n.text("All Time", key: "period.all")).tag(true)
          }.pickerStyle(.segmented).labelsHidden().padding(13)
          PriceHistoryChart(points: prices.reversed().compactMap { price in
            guard quoteInterval || price.date >= from,
              let day = WorkbenchFormat.day(price.date),
              let decimal = WorkbenchFormat.decimal(price.value) else { return nil }
            let value = NSDecimalNumber(decimal: decimal).doubleValue
            guard value.isFinite else { return nil }
            return PriceHistoryChart.Point(date: day, value: value, detail: WorkbenchFormat.quote(price.value, row.currency))
          }, valueLabel: L10n.text("Quote"), chartLabel: L10n.text("Historical Quote Chart"), height: 215)
          .id(quoteInterval).padding(14)
        }
      }
    }
    PhoneAction(title: L10n.text("Import quotes"), symbol: "tablecells", prominent: false) {
      importQuotes(row.id)
    }
    if row.feed != nil, row.feed != "MANUAL" {
      PhoneAction(title: L10n.text("Update quotes"), symbol: "arrow.clockwise", prominent: false) {
        model.updateQuotes(row)
      }.disabled(model.updating)
    }
    PhoneSection(L10n.text("Transactions")) {
      PhoneBookingRows(rows: model.document.transactions.filter { $0.securityId == row.id }
        .sorted { $0.date > $1.date }, push: push)
    }
  }

  @ViewBuilder private func plan(_ row: InvestmentPlan) -> some View {
    let account = model.document.accounts.first { $0.id == row.accountId }
    let security = model.security(row.securityId)
    summary(row.name, subtitle: security?.name ?? account?.name, kind: .plan, id: row.id)
    PhoneCard {
      PhoneRow(title: L10n.text("Amount"), value: WorkbenchFormat.money(row.amount, account?.currency ?? model.document.baseCurrency))
      PhoneRow(title: L10n.text("Start date"), value: WorkbenchFormat.dayLabel(row.start), sensitive: false)
      PhoneRow(title: L10n.text("Automatic execution"), value: row.autoGenerate ? L10n.text("On") : L10n.text("Off"), sensitive: false)
    }
    PhoneAction(title: L10n.text("Generate plan transactions"), symbol: "calendar.badge.plus", prominent: false) {
      push(.planRun(row.id))
    }
    PhoneSection(L10n.text("Scheduled dates")) {
      let until = Calendar.current.date(byAdding: .month, value: 3, to: model.valuationDate) ?? model.valuationDate
      if let dates = try? schedulePlan(row, transactions: model.document.transactions,
          until: WorkbenchFormat.iso(until), calendar: security?.calendar ?? "default"), !dates.isEmpty {
        PhoneCard {
          ForEach(dates.suffix(12), id: \.self) { day in
            PhoneRow(title: WorkbenchFormat.dayLabel(day), symbol: "calendar")
          }
        }
      } else {
        PhoneEmpty(title: L10n.text("No scheduled dates"), symbol: "calendar")
      }
    }
  }
}

struct PhoneEntityEditor: View {
  @EnvironmentObject private var model: PhoneModel
  @Environment(\.hidesFinancialValues) private var hidden
  let kind: PhoneEntity
  let id: String?
  let close: () -> Void

  @State private var expected: DocumentStamp
  @State private var loaded = false
  @State private var name = ""
  @State private var note = ""
  @State private var currency = "EUR"
  @State private var isin = ""
  @State private var ticker = ""
  @State private var account = ""
  @State private var portfolio = ""
  @State private var security = ""
  @State private var selectedAccounts: Set<String> = []
  @State private var selectedPortfolios: Set<String> = []
  @State private var groupWeights = GroupWeightDraft()
  @State private var memberSearch = ""
  @State private var showInactiveMembers = false
  @State private var retired = false
  @State private var deleting = false
  @State private var selectedSecurities: Set<String> = []
  @State private var amount = ""
  @State private var start = Date()
  @State private var interval = 1
  @State private var automatic = false

  let onDelete: () -> Void

  init(kind: PhoneEntity, id: String?, stamp: DocumentStamp, close: @escaping () -> Void,
       onDelete: @escaping () -> Void) {
    self.kind = kind
    self.id = id
    self.close = close
    self.onDelete = onDelete
    _expected = State(initialValue: stamp)
  }

  var body: some View {
    FinancialContent(minHeight: 110) {
      PhoneCard {
        PhoneField(label: L10n.text("Name"), value: $name).padding(13)
        if kind == .security || kind == .account {
          PhoneField(label: L10n.text("Currency"), value: $currency).padding(13)
        }
        if kind == .security {
          PhoneField(label: "ISIN", value: $isin).padding(13)
          PhoneField(label: "Ticker", value: $ticker).padding(13)
        }
        if kind == .portfolio || kind == .plan { accountPicker }
        if kind == .account || kind == .portfolio {
          Toggle(L10n.text(kind == .account ? "Account active" : "Active"),
            isOn: Binding(get: { !retired }, set: { retired = !$0 })).padding(13)
        }
        if kind == .plan {
          Picker(L10n.text("Securities account"), selection: $portfolio) {
            Text(L10n.text("None")).tag("")
            ForEach(model.document.portfolios) { Text($0.name).tag($0.id) }
          }.padding(13)
          Picker(L10n.text("Security"), selection: $security) {
            Text(L10n.text("None")).tag("")
            ForEach(model.document.securities) { Text($0.name).tag($0.id) }
          }.padding(13)
          PhoneField(label: L10n.text("Amount"), value: $amount, decimal: true).padding(13)
          DatePicker(L10n.text("Start date"), selection: $start, displayedComponents: .date).padding(13)
          Picker(L10n.text("Interval"), selection: $interval) {
            Text(L10n.text("Monthly")).tag(1)
            Text(L10n.text("Quarterly")).tag(3)
            Text(L10n.text("Yearly")).tag(12)
            if ![1, 3, 12].contains(interval) { Text(String(interval)).tag(interval) }
          }.padding(13)
          Toggle(L10n.text("Automatic execution"), isOn: $automatic).padding(13)
        }
        if [.security, .account, .portfolio, .plan].contains(kind) {
          PhoneField(label: L10n.text("Note"), value: $note).padding(13)
        }
      }
      if kind == .group {
        groupMembers
      }
      if kind == .watchlist { choices(.security, selection: $selectedSecurities) }
      PhoneAction(title: L10n.text("Save"), symbol: "checkmark", action: save)
        .disabled(WorkbenchFormat.trimmed(name).isEmpty)
      if id != nil, kind != .security {
        PhoneAction(title: kind == .group ? L10n.text("Delete group") : L10n.text("Delete …"),
          symbol: "trash", prominent: false) { deleting = true }
          .accessibilityIdentifier("phone.entity.delete")
          .confirmationDialog(L10n.text("Delete %@?", kind.title), isPresented: $deleting,
                              titleVisibility: .visible) {
            Button(L10n.text("Delete"), role: .destructive, action: remove)
          } message: {
            Text(kind == .group
              ? L10n.text("The accounts, portfolios and their transactions remain in the portfolio.")
              : L10n.text("The entry will be removed from the current portfolio."))
          }
      }
    }
    PhoneAction(title: L10n.text("Cancel"), symbol: "xmark", prominent: false, action: close)
      .onAppear(perform: load)
  }

  private var accountPicker: some View {
    Picker(L10n.text(kind == .portfolio ? "Reference Account" : "Cash account"), selection: $account) {
      Text(L10n.text("None")).tag("")
      ForEach(model.document.accounts) { Text($0.name).tag($0.id) }
    }.padding(13)
  }

  private var groupMembers: some View {
    let document = model.document
    let targets = Set(selectedAccounts.map(LedgerDetailTarget.account) + selectedPortfolios.map(LedgerDetailTarget.portfolio))
    let members = groupMemberChoices(in: document, showInactive: showInactiveMembers,
      selected: targets, search: memberSearch, filter: .all)
    let hiddenCount = groupMemberChoices(in: document, showInactive: true, selected: targets,
      search: "", filter: .all).filter { $0.retired == true && targets.contains($0.id) }.count
    let sharedIDs = Set(document.accounts.map(\.id)).intersection(document.portfolios.map(\.id))
    return PhoneSection(L10n.text("Members")) {
      PhoneField(label: L10n.text("Search accounts and portfolios"), value: $memberSearch)
      Toggle(L10n.text("Show inactive"), isOn: $showInactiveMembers)
      if !showInactiveMembers, hiddenCount > 0 {
        Text(L10n.text("%@ selected inactive entries are hidden.", String(hiddenCount)))
          .font(.caption).foregroundStyle(.secondary)
      }
      if members.isEmpty {
        PhoneEmpty(title: L10n.text("No matching accounts or portfolios"), symbol: "magnifyingglass")
      } else {
        PhoneCard {
          ForEach(members) { member in
            let selected = targets.contains(member.id)
            let name = assetStatusLabel(member.name, retired: member.retired)
            VStack(alignment: .leading, spacing: 7) {
              Toggle(isOn: Binding(get: { selected }, set: { setGroupMember(member.id, selected: $0) })) {
                Label(name, systemImage: member.isAccount ? "building.columns" : "briefcase")
              }.frame(minHeight: 44)
              if selected {
                PhoneField(label: L10n.text("Weight for %@ in percent", name),
                  value: Binding(get: { groupWeights[member.id] }, set: { groupWeights[member.id] = $0 }),
                  decimal: true)
              }
            }.padding(.horizontal, 13).padding(.vertical, 6)
          }
        }
      }
      Text(L10n.text("The weight applies to each account or portfolio and ranges from 0.01 to 100 percent."))
        .font(.caption).foregroundStyle(.secondary)
      if !sharedIDs.isDisjoint(with: selectedAccounts.union(selectedPortfolios)) {
        Text(L10n.text("A selected account or portfolio shares its ID. This group is saved in Cockpit and in SQLite backups. PP XML export is unavailable."))
          .font(.caption).foregroundStyle(.secondary)
      }
    }
  }

  private func setGroupMember(_ target: LedgerDetailTarget, selected: Bool) {
    switch target {
    case .account(let id):
      if selected { selectedAccounts.insert(id) } else { selectedAccounts.remove(id) }
    case .portfolio(let id):
      if selected { selectedPortfolios.insert(id) } else { selectedPortfolios.remove(id) }
    }
  }

  private func remove() {
    guard !hidden, model.session.requireCurrentDocument(expected), let id else { return }
    let description = switch kind {
    case .account: "Konto gelöscht"
    case .portfolio: "Depot gelöscht"
    case .group: "Kontengruppe gelöscht"
    case .watchlist: "Watchlist gelöscht"
    case .plan: "Sparplan gelöscht"
    case .security: ""
    }
    guard !description.isEmpty else { return }
    if model.session.updateDocument(description, statusMessage: nil, { document in
      switch kind {
      case .account: try removeLedgerOwner(.account(id), from: &document)
      case .portfolio: try removeLedgerOwner(.portfolio(id), from: &document)
      case .group:
        guard let row = document.portfolioGroups?.first(where: { $0.id == id }) else { return }
        try removePortfolioGroup(row, from: &document)
      case .watchlist: document.watchlists.removeAll { $0.id == id }
      case .plan: document.plans.removeAll { $0.id == id }
      case .security: break
      }
    }) { onDelete() }
  }

  private func choices(_ entity: PhoneEntity, selection: Binding<Set<String>>) -> some View {
    PhoneSection(entity.title) {
      PhoneCard {
        ForEach(entity.rows(model.document)) { row in
          Toggle(row.name, isOn: Binding(get: { selection.wrappedValue.contains(row.id) }, set: {
            if $0 { selection.wrappedValue.insert(row.id) } else { selection.wrappedValue.remove(row.id) }
          })).padding(13)
        }
      }
    }
  }

  private func load() {
    guard !loaded else { return }
    loaded = true
    let document = model.document
    currency = document.baseCurrency
    guard let id else { return }
    name = kind.rows(document).first { $0.id == id }?.name ?? ""
    switch kind {
    case .security:
      if let row = model.security(id) {
        currency = row.currency; note = row.note ?? ""; ticker = row.ticker ?? ""; isin = row.isin ?? ""
      }
    case .account:
      if let row = document.accounts.first(where: { $0.id == id }) {
        currency = row.currency; note = row.note ?? ""; retired = row.retired == true
      }
    case .portfolio:
      if let row = document.portfolios.first(where: { $0.id == id }) {
        account = row.referenceAccountId ?? ""; note = row.note ?? ""; retired = row.retired == true
      }
    case .group:
      if let row = document.portfolioGroups?.first(where: { $0.id == id }) {
        selectedAccounts = Set(row.accountIds); selectedPortfolios = Set(row.portfolioIds)
        groupWeights = GroupWeightDraft(row)
      }
    case .watchlist:
      selectedSecurities = Set(document.watchlists.first { $0.id == id }?.securityIds ?? [])
    case .plan:
      if let row = document.plans.first(where: { $0.id == id }) {
        account = row.accountId ?? ""; portfolio = row.portfolioId ?? ""; security = row.securityId ?? ""
        amount = row.amount; note = row.note ?? ""; interval = row.interval
        start = WorkbenchFormat.day(row.start) ?? Date(); automatic = row.autoGenerate
      }
    }
  }

  private func save() {
    guard !hidden, model.session.requireCurrentDocument(expected) else { return }
    do {
      let name = try WorkbenchFormat.validatedName(name)
      let id = id ?? UUID().uuidString
      let ok = model.session.updateDocument("Updated portfolio details", statusMessage: L10n.text("Saved locally")) { document in
        switch kind {
        case .security:
          var row = document.securities.first { $0.id == id } ?? Security(id: id, name: name, currency: currency, feed: "MANUAL")
          row.name = name; row.currency = try WorkbenchFormat.validatedCurrency(currency)
          row.note = optional(note); row.ticker = optional(ticker); row.isin = optional(isin)
          put(row, into: &document.securities)
        case .account:
          try saveLedgerAccount(id: self.id, name: name, currency: currency, note: optional(note),
            retired: retired, in: &document)
        case .portfolio:
          try saveLedgerPortfolio(id: self.id, name: name, reference: optional(account),
            note: optional(note), retired: retired, in: &document)
        case .group:
          let original = document.portfolioGroups?.first { $0.id == id }
          try savePortfolioGroup(in: &document, original: original, id: id, name: name,
            accounts: selectedAccounts, portfolios: selectedPortfolios, weights: groupWeights)
        case .watchlist:
          put(Watchlist(id: id, name: name,
            securityIds: document.securities.map(\.id).filter(selectedSecurities.contains)), into: &document.watchlists)
        case .plan:
          guard !account.isEmpty, security.isEmpty == portfolio.isEmpty else {
            throw ViewInputError(L10n.text("Choose a cash account and, for a security plan, a security and portfolio."))
          }
          var row = document.plans.first { $0.id == id } ?? InvestmentPlan(id: id, name: name,
            start: WorkbenchFormat.iso(start), amount: "0")
          row.name = name; row.note = optional(note); row.accountId = optional(account)
          row.portfolioId = optional(portfolio); row.securityId = optional(security)
          row.start = WorkbenchFormat.iso(start); row.interval = interval; row.autoGenerate = automatic
          row.amount = try WorkbenchFormat.localizedDecimal(amount, label: L10n.text("Amount"), fractionDigits: 2)
          put(row, into: &document.plans)
        }
      }
      if ok { close() }
    } catch { model.error = error.localizedDescription }
  }

  private func optional(_ text: String) -> String? {
    let trimmed = WorkbenchFormat.trimmed(text)
    return trimmed.isEmpty ? nil : trimmed
  }

  private func put<T: Identifiable>(_ row: T, into rows: inout [T]) {
    if let index = rows.firstIndex(where: { $0.id == row.id }) { rows[index] = row }
    else { rows.append(row) }
  }
}
