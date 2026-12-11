import PaymentsState
@testable import CockpitApp
import AppPresentation
import PortfolioCore

@MainActor
func checkAssetVisibility() throws {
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
