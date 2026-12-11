import AppCharts
import AppContracts
import AppPresentation
import MarketDataState
import PortfolioCore
import PortfolioMarketData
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
  let push: (PhoneRoute) -> Void
  let importLedger: (PhoneImportKind, LedgerDetailTarget) -> Void

  var body: some View {
    switch route {
    case .security(let id):
      if let row = model.security(id) { security(row) } else { missing }
    case .account(let id): ledger(.account(id))
    case .portfolio(let id): ledger(.portfolio(id))
    case .group(let id):
      if let row = model.document.portfolioGroups?.first(where: { $0.id == id }) {
        summary(row.name, subtitle: nil, kind: .group, id: id)
        PhoneAction(title: L10n.text("Use as report scope"), symbol: "line.3.horizontal.decrease.circle") {
          model.reportScopeSelection = .group(id); push(.section(.performance))
        }
        PhoneAction(title: L10n.text("Open transactions"), symbol: "list.bullet.rectangle", prominent: false) {
          push(.journal(.group(id)))
        }
        PhoneGroupReport(group: row, push: push)
      } else { missing }
    case .watchlist(let id):
      if let row = model.document.watchlists.first(where: { $0.id == id }) {
        summary(row.name, subtitle: nil, kind: .watchlist, id: id)
        PhoneWatchlistMembers(list: row, push: push)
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
        ledgerHeading(row.name, subtitle: row.currency, kind: .account, id: row.id, target: target,
          inactive: row.retired == true)
        ledgerActions(target, note: row.note, inactive: row.retired == true)
      case .portfolio(let row):
        ledgerHeading(row.name, subtitle: nil, kind: .portfolio, id: row.id, target: target,
          inactive: row.retired == true)
        ledgerActions(target, note: row.note, inactive: row.retired == true)
      }
      PhoneLedgerReport(owner: owner, push: push)
    } else { missing }
  }

  private func ledgerHeading(
    _ name: String, subtitle: String?, kind: PhoneEntity, id: String, target: LedgerDetailTarget, inactive: Bool
  ) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      PhoneCard { PhoneRow(title: name, detail: subtitle, symbol: kind.icon) }
      if !inactive {
        PhoneAction(title: L10n.text("Record Transaction"), symbol: "plus") {
          push(.newLedgerBooking(target))
        }.accessibilityIdentifier("phone.ledger.record-transaction")
      }
      PhoneAction(title: L10n.text("Edit details"), symbol: "pencil", prominent: false) {
        push(.editEntity(kind, id))
      }.accessibilityIdentifier("phone.ledger.edit-details")
    }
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
  }

  private func ledgerImportActions(_ target: LedgerDetailTarget) -> some View {
    Menu {
      Button(L10n.text("CSV transactions")) { importLedger(.csv, target) }
      Button(L10n.text("PDF statements")) { importLedger(.pdf, target) }
    } label: {
      PhoneCompactLabel(title: L10n.text("Import transactions"), symbol: "square.and.arrow.down")
    }
  }

  @ViewBuilder private func security(_ row: Security) -> some View {
    PhoneSecurityChart(security: row)
    PhoneSecurityPositions(securityID: row.id, push: push)
    PhoneCard {
      PhoneRowLink(title: L10n.text("Manage Quotes"), symbol: "list.bullet") {
        push(.quoteHistory(row.id))
      }.accessibilityIdentifier("phone.security.quotes")
      Divider().padding(.leading, 54)
      PhoneRowLink(title: L10n.text("Security Events"), symbol: "calendar") {
        push(.securityEvents(row.id))
      }.accessibilityIdentifier("phone.security.events")
      Divider().padding(.leading, 54)
      DisclosureGroup {
        PhoneBookingRows(rows: securityLedgerBookings(row.id, document: model.document)
          .sorted { $0.date > $1.date }, push: push)
      } label: {
        Label(L10n.text("Transactions"), systemImage: "list.bullet.rectangle")
          .font(.subheadline.weight(.semibold)).frame(minHeight: PhoneControlMetrics.touchSize)
      }.padding(.horizontal, 13)
      Divider().padding(.leading, 54)
      PhoneRowLink(title: L10n.text("Edit"), symbol: "pencil") { push(.editEntity(.security, row.id)) }
    }
    if row.retired == true {
      PhoneCard { PhoneRow(title: L10n.text("Inactive"), symbol: "archivebox") }
    }
    if let note = row.note, !note.isEmpty {
      FinancialContent(minHeight: 48) {
        PhoneCard { PhoneRow(title: L10n.text("Note"), detail: note, symbol: "note.text") }
      }
    }
    if canRepairYahooIndexCurrency(row, in: model.document) {
      PhoneAction(title: L10n.text("Correct index currency …"), symbol: "dollarsign.arrow.circlepath",
        prominent: false) { push(.indexCurrencyRepair(row.id)) }
    }
    PhoneSecurityAttributeSummary(security: row, definitions: model.document.securityAttributeDefinitions ?? [])
    if row.retired != true { securityActions(row) }
  }

  private func securityActions(_ row: Security) -> some View {
    let kinds = securityBookingTypes(in: model.document)
    return VStack(spacing: 8) {
      if !kinds.isEmpty {
        Menu {
          ForEach(kinds, id: \.self) { kind in
            Button(bookingLabel(kind)) {
              push(.newContextBooking(securityBookingContext(row, type: kind,
                scope: model.reportScopeSelection, document: model.document)))
            }
          }
        } label: {
          PhoneSecurityActionLabel(title: L10n.text("Record Transaction"), symbol: "plus", primary: true)
        }.buttonStyle(.plain).accessibilityIdentifier("phone.security.record")
      }
      Button { push(.newSecurityPlan(row.id)) } label: {
        PhoneSecurityActionLabel(title: L10n.text("Add investment plan"), symbol: "calendar.badge.plus", primary: false)
      }.buttonStyle(.plain).accessibilityIdentifier("phone.security.add-plan")
    }
  }

  @ViewBuilder private func plan(_ row: InvestmentPlan) -> some View {
    let account = model.document.accounts.first { $0.id == row.accountId }
    let security = model.security(row.securityId)
    summary(row.name, subtitle: security?.name ?? account?.name, kind: .plan, id: row.id)
    PhoneCard {
      let reference = model.document.portfolios.first { $0.id == row.portfolioId }?.referenceAccountId
      let currency = account?.currency
        ?? model.document.accounts.first { $0.id == reference }?.currency
        ?? model.document.baseCurrency
      PhoneRow(title: L10n.text("Amount"), value: WorkbenchFormat.money(row.amount, currency))
      if let title = planTypes.first(where: { $0.0 == (row.type ?? "PURCHASE_OR_DELIVERY") })?.1 {
        PhoneRow(title: L10n.text("Transaction type"), detail: title)
      }
      PhoneRow(title: L10n.text("Start date"), value: WorkbenchFormat.dayLabel(row.start), sensitive: false)
      PhoneRow(title: L10n.text("Interval: %@", String(row.interval % 100)),
        detail: L10n.text(row.interval > 100 ? "Weeks" : "Months"))
      PhoneRow(title: L10n.text("Automatic execution"), value: row.autoGenerate ? L10n.text("On") : L10n.text("Off"), sensitive: false)
    }
    if (1..<100).contains(row.interval) { PhonePlanMonthAction(plan: row).id(row.id) }
    PhoneAction(title: L10n.text("Generate plan transactions"), symbol: "calendar", prominent: false) {
      push(.planRun(row.id))
    }
    PhoneSection(L10n.text("Scheduled dates")) {
      let until = Calendar.current.date(byAdding: .month, value: 3, to: model.valuationDate) ?? model.valuationDate
      if let dates = try? schedulePlan(row, transactions: model.document.transactions,
          until: WorkbenchFormat.iso(until), calendar: investmentPlanCalendar(row, in: model.document)), !dates.isEmpty {
        PhoneCard {
          ForEach(dates.suffix(12), id: \.self) { day in
            PhoneRow(title: WorkbenchFormat.dayLabel(day), symbol: "calendar")
          }
        }
      } else {
        PhoneEmpty(title: L10n.text("No scheduled dates"), symbol: "calendar")
      }
    }
    let linked = Set(row.transactionIds)
    PhoneSection(L10n.text("Transactions")) {
      PhoneBookingRows(rows: model.document.transactions.filter { linked.contains($0.id) }
        .sorted { $0.date > $1.date }, push: push)
    }
  }
}

private struct PhoneSecurityActionLabel: View {
  @Environment(\.colorScheme) private var scheme
  let title: String
  let symbol: String
  let primary: Bool

  var body: some View {
    let accent = PhoneTheme.accent(scheme)
    let shape = RoundedRectangle(cornerRadius: 13)
    return Label(title, systemImage: symbol)
      .font(.subheadline.weight(.semibold))
      .multilineTextAlignment(.center)
      .padding(.horizontal, 12)
      .padding(.vertical, 4)
      .frame(maxWidth: .infinity, minHeight: PhoneControlMetrics.surfaceHeight)
      .foregroundStyle(primary ? .white : accent)
      .background(primary ? (scheme == .dark ? PhoneTheme.ink : accent) : PhoneTheme.surface(scheme), in: shape)
      .overlay { shape.strokeBorder(primary ? .clear : accent) }
      .frame(minHeight: PhoneControlMetrics.touchSize)
      .contentShape(Rectangle())
  }
}

private struct PhoneSecurityChart: View {
  @Environment(\.hidesFinancialValues) private var hidden
  let security: Security
  @State private var window: QuoteChartWindow
  @State private var inspectedDate: Date?

  init(security: Security) {
    self.security = security
    let end = security.prices.compactMap { WorkbenchFormat.day($0.date) }.max()
      ?? WorkbenchFormat.calendar.startOfDay(for: Date())
    _window = State(initialValue: QuoteChartWindow(period: .halfYear, ending: end))
  }

  var body: some View {
    let history = Dictionary(security.prices.map { ($0.date, $0) }, uniquingKeysWith: { _, last in last })
    let end = history.keys.max().flatMap { WorkbenchFormat.day($0) }
    let range = window.range(ending: end)
    let points = history.keys.sorted().compactMap { key -> PriceHistoryChart.Point? in
      guard let price = history[key], let day = WorkbenchFormat.day(key),
        range?.contains(day) ?? true,
        let decimal = WorkbenchFormat.decimal(price.value) else { return nil }
      let value = NSDecimalNumber(decimal: decimal).doubleValue
      guard value.isFinite else { return nil }
      return PriceHistoryChart.Point(date: day, value: value,
        detail: WorkbenchFormat.quote(price.value, security.currency))
    }
    let inspected = inspectedDate.map(WorkbenchFormat.iso).flatMap { history[$0] }
    let shown = inspected ?? lastPrice(security)

    PhoneCard {
      VStack(alignment: .leading, spacing: 6) {
        PhoneControlGroup {
          VStack(alignment: .leading, spacing: 4) {
            Text(L10n.text("Price history")).font(.headline).accessibilityAddTraits(.isHeader)
            if let shown {
              FinancialValue(WorkbenchFormat.quote(shown.value, security.currency))
                .font(.title.weight(.semibold)).monospacedDigit()
                .accessibilityIdentifier("phone.security.chart-value")
              Text(WorkbenchFormat.dayLabel(shown.date)).font(.caption).foregroundStyle(.secondary)
                .accessibilityIdentifier("phone.security.chart-date")
            }
          }.frame(maxWidth: .infinity, alignment: .leading)
          if !history.isEmpty { windowMenu }
        }
        if history.isEmpty {
          Label(L10n.text("No historical quotes"), systemImage: "chart.line.uptrend.xyaxis")
            .font(.subheadline).foregroundStyle(.secondary)
        } else {
          FinancialContent(minHeight: 215) {
            PriceHistoryChart(points: points, valueLabel: L10n.text("Quote"),
              chartLabel: L10n.text("Historical Quote Chart"), height: 215,
              allowsTouchScrubbing: true, inspectedDate: $inspectedDate)
              .id(window.period)
              .id(range)
          }
        }
      }.padding(.horizontal, 13).padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    .onChange(of: hidden) { inspectedDate = nil }
    .onChange(of: range) { inspectedDate = nil }
  }

  private var windowMenu: some View {
    ChartPeriodControl(
      title: L10n.text("Quote period"), periods: ReportPeriod.quoteChoices,
      period: $window.period, dates: window.customDates
    ) { window.customDates = $0 }
    .accessibilityIdentifier("phone.security.quote-period")
  }
}

struct PhoneEntityEditor: View {
  @EnvironmentObject private var model: PhoneModel
  @Environment(\.assetVisibility) private var visibility
  @Environment(\.hidesFinancialValues) private var hidden
  let kind: PhoneEntity
  let id: String?
  let close: () -> Void
  let suggested: Security?
  let onSave: (() -> Void)?

  @State private var expected: DocumentStamp
  @State private var loaded = false
  @State private var name = ""
  @State private var note = ""
  @State private var currency = "EUR"
  @State private var isin = ""
  @State private var wkn = ""
  @State private var quoteSource = SecurityQuoteDraft()
  @State private var securityAttributes = SecurityAttributeDraft()
  @State private var ticker = ""
  @State private var account = ""
  @State private var selectedAccounts: Set<String> = []
  @State private var selectedPortfolios: Set<String> = []
  @State private var groupWeights = GroupWeightDraft()
  @State private var memberSearch = ""
  @State private var showInactiveMembers = false
  @State private var retired = false
  @State private var deleting = false
  @State private var saving = false
  @State private var selectedSecurities: Set<String> = []
  @State private var watchlistSearch = ""

  let onDelete: () -> Void

  init(kind: PhoneEntity, id: String?, stamp: DocumentStamp, suggested: Security? = nil,
       close: @escaping () -> Void, onDelete: @escaping () -> Void, onSave: (() -> Void)? = nil) {
    self.kind = kind
    self.id = id
    self.close = close
    self.suggested = suggested
    self.onSave = onSave
    self.onDelete = onDelete
    _expected = State(initialValue: stamp)
  }

  var body: some View {
    FinancialContent(minHeight: 110) {
      PhoneCard {
        PhoneField(label: L10n.text("Name"), value: $name).padding(13)
        if kind == .security || kind == .account {
          let currencyLocked = kind == .account && ledgerAccountCurrencyIsLocked(id, in: model.document)
          VStack(alignment: .leading, spacing: 5) {
            PhoneField(label: L10n.text("Currency"), value: $currency).disabled(currencyLocked)
            if currencyLocked {
              Text(L10n.text("The account currency is fixed once transactions exist."))
                .font(.caption).foregroundStyle(.secondary)
            }
          }.padding(13)
        }
        if kind == .security {
          PhoneField(label: "ISIN", value: $isin).padding(13)
          PhoneField(label: tickerLabel, value: $ticker).padding(13)
          PhoneField(label: "WKN", value: $wkn).padding(13)
          Toggle(L10n.text("Active"), isOn: Binding(get: { !retired }, set: { retired = !$0 })).phoneControlRow()
        }
        if kind == .portfolio { accountPicker }
        if kind == .account || kind == .portfolio {
          Toggle(L10n.text(kind == .account ? "Account active" : "Active"),
            isOn: Binding(get: { !retired }, set: { retired = !$0 })).phoneControlRow()
        }
        if [.security, .account, .portfolio].contains(kind) {
          PhoneField(label: L10n.text("Note"), value: $note).padding(13)
        }
      }
      if kind == .group {
        groupMembers
      }
      if kind == .watchlist { watchlistChoices }
      if kind == .security {
        PhoneQuoteSourceForm(source: $quoteSource)
        PhoneSecurityAttributeEditor(draft: $securityAttributes, currency: currency)
      }
      PhoneAction(title: L10n.text("Save"), symbol: "checkmark") { Task { await save() } }
        .disabled(saving || WorkbenchFormat.trimmed(name).isEmpty)
      if id != nil, kind != .plan {
        PhoneAction(title: kind == .group ? L10n.text("Delete group") : L10n.text("Delete …"),
          symbol: "trash", prominent: false) { deleting = true }
          .accessibilityIdentifier("phone.entity.delete")
          .confirmationDialog(L10n.text("Delete %@?", kind.title), isPresented: $deleting,
                              titleVisibility: .visible) {
            Button(L10n.text("Delete"), role: .destructive) { Task { await remove() } }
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
    Picker(L10n.text("Reference Account"), selection: $account) {
      Text(L10n.text("None")).tag("")
      ForEach(model.document.accounts) { Text($0.name).tag($0.id) }
    }.phoneControlRow()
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
                  decimal: true, showsKeyboardDone: true)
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

  private func remove() async {
    guard !hidden, !saving, model.session.requireCurrentDocument(expected), let id else { return }
    let description = switch kind {
    case .account: "Konto gelöscht"
    case .portfolio: "Depot gelöscht"
    case .group: "Kontengruppe gelöscht"
    case .watchlist: "Watchlist gelöscht"
    case .security: "Security deleted"
    case .plan: ""
    }
    guard !description.isEmpty else { return }
    saving = true
    defer { saving = false }
    if await model.session.saveEditorChangesInBackground(description, { document in
      switch kind {
      case .account: try removeLedgerOwner(.account(id), from: &document)
      case .portfolio: try removeLedgerOwner(.portfolio(id), from: &document)
      case .group:
        guard let row = document.portfolioGroups?.first(where: { $0.id == id }) else { return }
        try removePortfolioGroup(row, from: &document)
      case .watchlist: document.watchlists.removeAll { $0.id == id }
      case .security: try removeSecurity(id, from: &document)
      case .plan: break
      }
    }) { onDelete() }
  }

  private var watchlistChoices: some View {
    let choices = WatchlistChoices(
      in: model.document, original: model.document.watchlists.first { $0.id == id },
      members: selectedSecurities, visibility: visibility, query: watchlistSearch)
    let prompt = L10n.text("Search for a security")
    return PhoneSection(choices.title) {
      if choices.hiddenCount > 0 {
        Text(L10n.text("Hidden entries stay on the watchlist."))
          .font(.caption).foregroundStyle(.secondary)
      }
      PhoneSearchField(title: prompt, prompt: prompt, text: $watchlistSearch)
      if let emptyTitle = choices.emptyTitle {
        PhoneEmpty(title: emptyTitle, symbol: "magnifyingglass")
      } else {
        PhoneCard {
          ForEach(choices.rows) { row in
            Toggle(assetStatusLabel(row.name, retired: row.retired), isOn: Binding(
              get: { selectedSecurities.contains(row.id) },
              set: { if $0 { selectedSecurities.insert(row.id) } else { selectedSecurities.remove(row.id) } }
            )).padding(13)
          }
        }
      }
    }
  }

  private var tickerLabel: String {
    if quoteSource.feed == "ECBSDW" { return L10n.text("Data Series ID") }
    if quoteSource.feed == "EUROSTATHICP" { return L10n.text("Region Code") }
    if quotePairExamples[quoteSource.feed] != nil { return L10n.text("Trading Pair") }
    return L10n.text("Ticker")
  }

  private func load() {
    guard !loaded else { return }
    loaded = true
    let document = model.document
    currency = document.baseCurrency
    if kind == .security {
      securityAttributes = SecurityAttributeDraft(
        definitions: document.securityAttributeDefinitions ?? [],
        values: model.security(id)?.typedAttributes)
    }
    if let suggested, id == nil, kind == .security {
      loadSecurity(suggested)
      return
    }
    guard let id else { return }
    name = kind.rows(document).first { $0.id == id }?.name ?? ""
    switch kind {
    case .security:
      if let row = model.security(id) { loadSecurity(row) }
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
    case .plan: break
    }
  }

  private func loadSecurity(_ row: Security) {
    name = row.name
    currency = row.currency; note = row.note ?? ""; ticker = row.ticker ?? ""; isin = row.isin ?? ""
    wkn = row.wkn ?? ""; retired = row.retired == true
    quoteSource = SecurityQuoteDraft(row)
  }

  private func save() async {
    guard kind != .plan, !hidden, !saving, model.session.requireCurrentDocument(expected) else { return }
    saving = true
    defer { saving = false }
    do {
      let name = try WorkbenchFormat.validatedName(name)
      dismissKeyboard(animated: false)
      let id = id ?? suggested?.id ?? UUID().uuidString
      let ok = await model.session.saveEditorChangesInBackground("Updated portfolio details",
        statusMessage: L10n.text("Saved locally")) { document in
        switch kind {
        case .security:
          let current = document.securities.first { $0.id == id }
          if self.id != nil, current == nil {
            throw ViewInputError(L10n.text("This security has been removed."))
          }
          var row = current ?? suggested ?? Security(id: id, name: name, currency: currency, feed: "MANUAL")
          let currency = try WorkbenchFormat.validatedCurrency(currency)
          try validateSecurityQuoteCurrency(currency, previous: row, current: current,
            ticker: ticker, feed: quoteSource.feed, document: document)
          if let suggested {
            let quote = discoveryInitialQuote(suggested.latest, details: suggested.latestDetails,
              sourceCurrency: suggested.currency, confirmedCurrency: currency)
            let unchangedSource = optional(ticker) == suggested.ticker
              && quoteSource.feed == suggested.feed && quoteSource.latestQuote.feed == (suggested.latestFeed ?? "")
              && optional(quoteSource.feedURL) == suggested.feedUrl
            row.latest = unchangedSource ? quote.price : nil
            row.latestDetails = unchangedSource ? quote.details : nil
          }
          row.name = name
          row.currency = currency
          row.note = optional(note)
          row.ticker = optional(ticker)
          row.isin = try validatedSecurityISIN(isin, previous: current?.isin)
          row.wkn = optional(wkn.uppercased())
          if retired || row.retired != nil { row.retired = retired }
          try quoteSource.apply(to: &row, original: current)
          try securityAttributes.apply(to: &row, definitions: &document.securityAttributeDefinitions)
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
          let original = document.watchlists.first { $0.id == self.id }
          try saveWatchlist(original: original, name: name, members: selectedSecurities, in: &document)
        case .plan: break
        }
      }
      if ok { (onSave ?? close)() }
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
