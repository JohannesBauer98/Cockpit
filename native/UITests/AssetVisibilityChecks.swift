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
  let overview = try calculateOverview(document, options: OverviewOptions(date: date))
  let holdings = AssetVisibility.active.visibleHoldings(overview.holdings, in: document)
  try require(
    holdings.count == 1 && holdings.first?.portfolioId == depot.id
      && holdings.first?.securityId == active.id,
    "Bestandszeilen filtern inaktive Wertpapiere und inaktive Depots unabhängig voneinander")
  try require(
    AssetVisibility.all.visibleHoldings(overview.holdings, in: document).count == 4
      && overview.totalValue == "40",
    "Alle Bestände sind einblendbar und in der Gesamtsumme enthalten")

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
    "Zahlungsmatrix filtert einzelne Anlagen und erhält Gesamtsummen sowie Buchungsreferenzen")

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
      "Dashboard erhält Monats- und Gesamtsumme, wenn alle Ertragszeilen ausgeblendet sind")
  } else {
    try require(false, "Dashboard berechnet die gefilterte Ertragsliste")
  }

  let search = WorkbenchSearchIndex(document: document, sections: [])
  let securityResults = search.results(matching: inactive.name).map(\.id)
  let portfolioResults = search.results(matching: archive.name).map(\.id)
  try require(
    !securityResults.contains(.security(inactive.id)) && !portfolioResults.contains(.portfolio(archive.id))
      && securityResults.contains(.transaction("archive-inactive"))
      && search.results(matching: cash.name).map(\.id).contains(.account(cash.id)),
    "Suche blendet inaktive Stammdaten aus; Buchungen und Konten bleiben auffindbar")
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
    "Kontenliste blendet inaktive Konten aus und beim Einschalten vollständig wieder ein")
  let newBooking = BookingDefaults(archiveDocument, context: BookingContext(type: "SELL"))
  let explicitBooking = BookingDefaults(
    archiveDocument, context: BookingContext(owner: .portfolio(archive.id), type: "SELL"))
  try require(
    newBooking.ownerType == "portfolio" && newBooking.ownerId.isEmpty && newBooking.type == "SELL"
      && explicitBooking.ownerId == archive.id,
    "Neubuchung wählt kein inaktives Depot vor; ein expliziter Buchungskontext bleibt erhalten")
}
