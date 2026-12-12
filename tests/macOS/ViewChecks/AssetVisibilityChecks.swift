import PaymentsState
@testable import CockpitApp
import AppContracts
import AppPresentation
import PortfolioCore

@MainActor
func checkAssetVisibility() throws {
  try checkWatchlistDraft()
  let date = "2025-01-02"
  let active = Security(
    id: "active", name: "Offenes Wertpapier", currency: "EUR",
    prices: [Price(date: date, value: "10")])
  let inactive = Security(
    id: "inactive", name: "Archivwertpapier", currency: "EUR", retired: true,
    prices: [Price(date: date, value: "10")])
  let cash = Account(id: "cash", name: "Verrechnung", currency: "EUR", retired: true)
  let depot = Portfolio(id: "depot", name: "Offenes Depot", retired: false)
  let archive = Portfolio(id: "archive", name: "Archivdepot", retired: true)
  let transactions = [depot, archive].flatMap { owner in
    [active, inactive].map { asset in
      PortfolioCore.Transaction(
        id: "\(owner.id)-\(asset.id)", ownerType: "portfolio", ownerId: owner.id,
        type: "DELIVERY_INBOUND", date: date, amount: "10", currency: "EUR", shares: "1",
        securityId: asset.id)
    }
  }
  let document = PortfolioDocument(
    securities: [active, inactive], accounts: [cash], portfolios: [depot, archive],
    transactions: transactions)

  let unlisted = Security(id: "unlisted", name: "Unlisted security", currency: "EUR")
  let watchlists = [
    Watchlist(id: "first", name: "First", securityIds: [active.id, inactive.id, "missing", active.id]),
    Watchlist(id: "second", name: "Second", securityIds: [inactive.id, active.id]),
    Watchlist(id: "empty", name: "Empty"),
  ]
  var watchlistDocument = document
  watchlistDocument.securities.append(unlisted)
  let activeMembership = WatchlistMembership(
    lists: watchlists, securities: AssetVisibility.active.securities(in: watchlistDocument))
  let allMembership = WatchlistMembership(
    lists: watchlists, securities: AssetVisibility.all.securities(in: watchlistDocument))
  try require(
    activeMembership.all.map(\.id) == [active.id]
      && activeMembership.byList["first"]?.map(\.id) == [active.id]
      && activeMembership.byList["empty"]?.isEmpty == true,
    "Watchlist counts and rows exclude hidden, missing, and duplicate members")
  try require(
    allMembership.all.map(\.id) == [active.id, inactive.id]
      && allMembership.byList["second"]?.map(\.id) == [inactive.id, active.id],
    "All watchlists use the first occurrence of each listed member and preserve individual list order")

  watchlistDocument.watchlists = watchlists
  let first = watchlists[0]
  let selection = Set(first.securityIds)
  let choices = WatchlistChoices(in: watchlistDocument, original: first, members: selection,
    visibility: .active, query: "")
  try require(choices.selectedCount == activeMembership.byList[first.id]?.count
    && choices.hiddenCount == 2 && choices.rows.map(\.id) == [active.id, unlisted.id],
    "The editor counts visible members once and groups inactive and unresolved assignments as hidden")
  let filtered = WatchlistChoices(in: watchlistDocument, original: first, members: selection,
    visibility: .active, query: " unlisted ")
  try require(filtered.rows.map(\.id) == [unlisted.id] && filtered.selectedCount == 1
    && filtered.hiddenCount == 2 && filtered.emptyTitle == nil,
    "Searching for an unselected security does not change either membership count")
  let noMatches = WatchlistChoices(in: watchlistDocument, original: first, members: selection,
    visibility: .all, query: "no match")
  try require(noMatches.rows.isEmpty && noMatches.emptyTitle != nil
    && noMatches.selectedCount == allMembership.byList[first.id]?.count && noMatches.hiddenCount == 1,
    "Showing inactive securities counts them even with no matches and excludes missing references")
  let changed = selection.subtracting([active.id]).union([unlisted.id])
  let edited = WatchlistChoices(in: watchlistDocument, original: first, members: changed,
    visibility: .active, query: "")
  try require(edited.rows.map(\.id) == choices.rows.map(\.id) && edited.selectedCount == 1,
    "Toggling securities leaves rows in place")
  try saveWatchlist(original: first, name: first.name, members: changed, in: &watchlistDocument)
  try require(watchlistDocument.watchlists[0].securityIds == [inactive.id, "missing", unlisted.id],
    "Saving the visible selection retains hidden and unresolved members in order")
  let reopened = WatchlistChoices(in: watchlistDocument, original: watchlistDocument.watchlists[0],
    members: changed, visibility: .active, query: "")
  try require(reopened.rows.map(\.id) == [unlisted.id, active.id],
    "Reopening a watchlist places existing members first")

  let original = watchlists[1]
  try saveWatchlist(original: original, name: "Renamed", members: [active.id, inactive.id, unlisted.id],
    in: &watchlistDocument)
  try require(watchlistDocument.watchlists[1].securityIds == [inactive.id, active.id, unlisted.id]
    && watchlistDocument.watchlists[1].name == "Renamed",
    "Editing a watchlist preserves its existing order, including inactive members, and appends new members")
  let rejected: Void? = try? saveWatchlist(original: original, name: "Old draft", members: [],
    in: &watchlistDocument)
  try require(rejected == nil && watchlistDocument.watchlists[1].name == "Renamed",
    "A stale watchlist form cannot overwrite a newer edit")

  let overview = try calculateOverview(document, options: OverviewOptions(date: date))
  let holdings = AssetVisibility.active.visibleHoldings(overview.holdings, in: document)
  try require(
    holdings.count == 1 && holdings.first?.portfolioId == depot.id
      && holdings.first?.securityId == active.id,
    "Holding rows filter inactive securities and portfolios independently")
  try require(
    AssetVisibility.all.visibleHoldings(overview.holdings, in: document).count == 4
      && overview.totalValue == "40",
    "All holdings can be shown and are included in the total")

  let payments = [
    PaymentSample(vehicleId: active.id, date: date, amount: "10", transactionId: "paid"),
    PaymentSample(vehicleId: inactive.id, date: date, amount: "5", transactionId: "archived"),
  ]
  let visiblePayments = PaymentMatrix(
    payments, from: "2025-01-01", to: date, grouping: .month, names: ledgerNames(document),
    hidden: AssetVisibility.active.hiddenSecurityIDs(in: document))
  let allPayments = PaymentMatrix(
    payments, from: "2025-01-01", to: date, grouping: .month, names: ledgerNames(document),
    hidden: AssetVisibility.all.hiddenSecurityIDs(in: document))
  try require(
    visiblePayments.rows.map(\.id) == [.asset(active.id)] && visiblePayments.hasHiddenRows
      && allPayments.rows.count == 2 && !allPayments.hasHiddenRows
      && visiblePayments.total == .known(15) && visiblePayments.total == allPayments.total
      && visiblePayments.transactionIds == ["paid", "archived"],
    "The payments matrix filters individual investments and preserves totals and transaction references")

  var earningsDocument = document
  earningsDocument.transactions.append(
    PortfolioCore.Transaction(
      id: "dividend", ownerType: "account", ownerId: cash.id, type: "DIVIDENDS",
      date: date, amount: "5", currency: "EUR", shares: "0", securityId: inactive.id))
  var cache = DashboardReportCache(
    document: earningsDocument, costMethod: "fifo",
    hiddenSecurities: AssetVisibility.active.hiddenSecurityIDs(in: earningsDocument))
  let dashboardEarnings = cache.evaluate(
    DashboardWidget(type: "EARNINGS"), kind: .earnings,
    interval: DashboardInterval(start: "2025-01-01", end: date))
  if case .earnings(let months, _, let total, _, _) = dashboardEarnings.report {
    try require(
      months.count == 1 && months.first?.rows.isEmpty == true && months.first?.total == 5
        && months.first?.hasHiddenRows == true && total == 5,
      "The dashboard preserves monthly and overall totals when all income rows are hidden")
  } else {
    try require(false, "The dashboard failed to calculate the filtered income list")
  }

  let search = WorkbenchSearchIndex(document: document, sections: [])
  let securityResults = search.results(matching: inactive.name).map(\.id)
  let portfolioResults = search.results(matching: archive.name).map(\.id)
  try require(
    !securityResults.contains(.security(inactive.id)) && !portfolioResults.contains(.portfolio(archive.id))
      && securityResults.contains(.transaction("archive-inactive"))
      && search.results(matching: cash.name).map(\.id).contains(.account(cash.id)),
    "Search hides inactive assets and keeps transactions and accounts discoverable")
  try require(
    search.results(matching: inactive.name, visibility: .all).first?.id == .security(inactive.id)
      && search.results(matching: archive.name, visibility: .all).first?.id == .portfolio(archive.id),
    "Suchfilter blendet beide Arten inaktiver Stammdaten wieder ein")

  let archiveDocument = PortfolioDocument(
    securities: [inactive], accounts: [cash], portfolios: [archive])
  let activeAccount = Account(id: "active-account", name: "Girokonto", currency: "EUR", retired: false)
  let legacyAccount = Account(id: "legacy-account", name: "Tagesgeld", currency: "EUR")
  let accounts = PortfolioDocument(accounts: [cash, activeAccount, legacyAccount])
  try require(
    AssetVisibility.active.accounts(in: accounts).map(\.id) == [activeAccount.id, legacyAccount.id]
      && AssetVisibility.active.accounts(in: archiveDocument).isEmpty
      && AssetVisibility.all.accounts(in: accounts).map(\.id) == [cash.id, activeAccount.id, legacyAccount.id],
    "Inactive accounts disappear and return when the filter is toggled")
  let newBooking = BookingDefaults(archiveDocument, context: BookingContext(type: "SELL"))
  let explicitBooking = BookingDefaults(
    archiveDocument, context: BookingContext(owner: .portfolio(archive.id), type: "SELL"))
  try require(
    newBooking.ownerType == "portfolio" && newBooking.ownerId.isEmpty && newBooking.type == "SELL"
      && explicitBooking.ownerId.isEmpty,
    "New transactions skip inactive portfolios even with an explicit booking context")
  let accountBooking = BookingDefaults(
    accounts, context: BookingContext(owner: .account(cash.id), type: "DEPOSIT"))
  let emptyAccountBooking = BookingDefaults(
    PortfolioDocument(accounts: [cash]), context: BookingContext(type: "DEPOSIT"))
  try require(
    accountBooking.ownerId == activeAccount.id && emptyAccountBooking.ownerId.isEmpty,
    "Account defaults skip inactive contexts and remain empty when no active account exists")
  let activePortfolio = Portfolio(
    id: "active-portfolio", name: "Active portfolio", referenceAccountId: cash.id)
  let tradeDocument = PortfolioDocument(
    accounts: [cash, activeAccount], portfolios: [archive, activePortfolio])
  let tradeBooking = BookingDefaults(
    tradeDocument, context: BookingContext(owner: .portfolio(archive.id), type: "BUY"))
  try require(
    tradeBooking.ownerId == activePortfolio.id && tradeBooking.peerAccountId.isEmpty,
    "Trade defaults skip inactive portfolios and leave an inactive reference account unselected")
  let activeContext = BookingDefaults(
    tradeDocument, context: BookingContext(owner: .account(activeAccount.id), type: "DEPOSIT"))
  let legacyContext = BookingDefaults(
    accounts, context: BookingContext(owner: .account(legacyAccount.id), type: "DEPOSIT"))
  try require(
    activeContext.ownerId == activeAccount.id && legacyContext.ownerId == legacyAccount.id,
    "Active contexts and legacy accounts without a retired flag remain available")
}

@MainActor
private func checkWatchlistDraft() throws {
  let gamma = Security(id: "gamma", name: "Gamma", currency: "EUR", isin: "DE0000000123",
    wkn: "ABC789", ticker: "GMM")
  let others = (1...39).map { Security(id: "fund-\($0)", name: "Fund \($0)", currency: "EUR") }
  let active = ["Alpha", "Beta"].map { Security(id: $0.lowercased(), name: $0, currency: "EUR") }
  let archived = (1...10).map {
    Security(id: "archived-\($0)", name: "Archived Fund \($0)", currency: "EUR", retired: true)
  }
  let catalogue = [gamma] + others + active + archived
  let assigned = (active + archived).map(\.id)
  for missing in [[], ["missing"]] {
    let list = Watchlist(id: "list", name: "Aktien", securityIds: assigned + missing)
    var document = PortfolioDocument(securities: catalogue)
    document.watchlists = [list]
    var draft = Set(list.securityIds)
    func choices(_ query: String = "", _ visibility: AssetVisibility = .active) -> WatchlistChoices {
      WatchlistChoices(in: document, original: list, members: draft, visibility: visibility, query: query)
    }
    let opening = choices()
    try require(opening.selectedCount == 2 && opening.hiddenCount == 10 + missing.count
      && opening.rows.map(\.id) == (active + [gamma] + others).map(\.id) && opening.retentionNote != nil,
      "Active groups checked securities ahead of 40 other candidates in document order")
    if missing.isEmpty {
      try require(opening.title == (AppLanguage.current == .german
        ? "2 ausgewählt · 10 ausgeblendet" : "2 selected · 10 hidden"), "Localize both counts")
    }
    let all = choices("", .all)
    try require(all.selectedCount == 12 && all.hiddenCount == missing.count
      && all.rows.map(\.id) == assigned + ([gamma] + others).map(\.id)
      && (all.retentionNote == nil) == missing.isEmpty, "All still excludes unresolved IDs")
    if !missing.isEmpty {
      let edited = draft.subtracting([archived[0].id])
      let updated = WatchlistChoices(in: document, original: list, members: edited, visibility: .all, query: "")
      let note = AppLanguage.current == .german
        ? "Ausgeblendete Wertpapiere bleiben beim Speichern auf der Watchlist."
        : "Hidden securities stay on the watchlist when you save."
      try require(updated.selectedCount == 11 && updated.hiddenCount == 1 && updated.retentionNote == note,
        "After deselecting a visible inactive security, only hidden securities are promised retention")
      var saved = document
      try saveWatchlist(original: list, name: list.name, members: edited, in: &saved)
      try require(saved.watchlists[0].securityIds == active.map(\.id) + archived.dropFirst().map(\.id) + missing,
        "Save removes the deselected inactive security and retains the unresolved ID in order")
    }
    for query in [" gamma ", "gmm", "DE0000000123", "abc789"] {
      let result = choices(query)
      try require(result.rows == [gamma] && result.title == opening.title,
        "Searching by name, ticker, ISIN or WKN keeps the original counts")
    }
    try require(choices("ZZZ999").emptyTitle == L10n.text("No matching securities")
      && choices("  ").rows == opening.rows, "Clearing an unmatched query restores the catalogue")
    var renamed = document
    try saveWatchlist(original: list, name: "Renamed", members: draft, in: &renamed)
    try require(renamed.watchlists[0].securityIds == list.securityIds, "Rename retains every assignment")
    draft.remove("alpha")
    try require(choices().selectedCount == 1 && choices().rows == opening.rows, "Alpha stays in place")
    draft.insert(gamma.id)
    try require(choices("Gamma").title == opening.title && choices().rows == opening.rows,
      "Selecting through search does not move Gamma after clearing")
    try saveWatchlist(original: list, name: list.name, members: draft, in: &document)
    let saved = document.watchlists[0]
    try require(saved.securityIds == ["beta"] + archived.map(\.id) + missing + ["gamma"],
      "Saving the filtered draft retains hidden and unresolved IDs and appends Gamma")
    let reopened = WatchlistChoices(in: document, original: saved, members: Set(saved.securityIds),
      visibility: .active, query: "")
    try require(reopened.title == opening.title && reopened.rows.prefix(2).map(\.id) == ["gamma", "beta"],
      "Reopening orders the new members by document position")
    for index in document.securities.indices { document.securities[index].retired = true }
    let hidden = choices()
    try require(hidden.selectedCount == 0 && hidden.hiddenCount == draft.count
      && hidden.emptyTitle == L10n.text("No visible securities."), "All hidden differs from no matches")
  }
  var document = PortfolioDocument(securities: catalogue + [gamma])
  let empty = WatchlistChoices(in: document, original: nil, members: [], visibility: .active, query: "")
  try require(empty.title == L10n.text("%@ selected", "0") && empty.retentionNote == nil
    && empty.rows.count == 42, "An empty draft deduplicates candidates and omits the hidden suffix")
  try saveWatchlist(original: nil, name: "New", members: ["beta", "gamma"], in: &document)
  try require(document.watchlists[0].securityIds == ["gamma", "beta"], "Append each new ID once in document order")
}
