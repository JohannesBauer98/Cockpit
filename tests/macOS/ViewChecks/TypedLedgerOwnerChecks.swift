import AppPresentation
@testable import CockpitApp
import PortfolioCore

@MainActor
func runTypedLedgerOwnerChecks(_ check: (Bool, String) throws -> Void) throws {
  let shared = "shared"
  let account = Account(id: shared, name: "Liquiditätsreserve", currency: "EUR")
  let depot = Portfolio(id: shared, name: "Anlagedepot", referenceAccountId: shared)
  let security = Security(id: "asset", name: "Testwert", currency: "EUR")
  let deposit = Transaction(
    id: "deposit", ownerType: "account", ownerId: shared, type: "DEPOSIT",
    date: "2025-01-01", amount: "150", currency: "EUR", shares: "0")
  let cashLeg = Transaction(
    id: "cash", ownerType: "account", ownerId: shared, type: "BUY",
    date: "2025-01-02", amount: "100", currency: "EUR", shares: "0",
    securityId: security.id, crossEntryId: "buy")
  let depotLeg = Transaction(
    id: "depot", ownerType: "portfolio", ownerId: shared, type: "BUY",
    date: "2025-01-02", amount: "100", currency: "EUR", shares: "1",
    securityId: security.id, crossEntryId: "buy")
  var document = PortfolioDocument(
    securities: [security], accounts: [account], portfolios: [depot],
    transactions: [deposit, cashLeg, depotLeg])
  document.portfolioGroups = [
    PortfolioGroup(id: "depotOnly", name: "Nur Depot", portfolioIds: [shared], accountIds: []),
  ]
  let accountScope = BookingJournalScope.owner(.account(shared))
  let depotScope = BookingJournalScope.owner(.portfolio(shared))
  let journal = BookingJournal(document)
  try check(
    journal.rows(scope: accountScope).map(\.id) == [deposit.id, cashLeg.id]
      && journal.rows(scope: depotScope).map(\.id) == [depotLeg.id],
    "The journal distinguishes accounts and portfolios sharing an ID, including counterentries")
  try check(
    journal.rows(scope: .group("depotOnly")).map(\.id) == [depotLeg.id],
    "A portfolio group excludes unlinked bookings from an account with the same ID")
  try check(
    journal.counterpartNames(for: [cashLeg, depotLeg])
      == [cashLeg.id: depot.name, depotLeg.id: account.name],
    "Gegenbuchungen verwenden den Namen des typisierten Ziels")
  let index = WorkbenchSearchIndex(document: document, sections: [])
  try check(
    index.results(matching: "Einlage Liquiditätsreserve").map(\.id) == [.transaction(deposit.id)]
      && index.results(matching: "Einlage Anlagedepot").isEmpty,
    "Global search resolves transactions to their actual destinations")
  let cashDefaults = BookingDefaults(document, context: BookingContext(owner: accountScope.target))
  let depotDefaults = BookingDefaults(document, context: BookingContext(owner: depotScope.target))
  try check(
    cashDefaults.ownerType == "account" && cashDefaults.type == "DEPOSIT"
      && depotDefaults.ownerType == "portfolio" && depotDefaults.type == "BUY",
    "A journal transaction preserves its owner type when an account and portfolio share an ID")
  let dividend = securityBookingContext(
    security, type: "DIVIDENDS", scope: .portfolio(shared), document: document)
  try check(
    dividend.owner == .account(shared) && LedgerDetailTarget(depotLeg) == .portfolio(shared),
    "Dividends and search navigation preserve the destination type")
  try check(journal.recentRows(scope: accountScope).map(\.id) == [cashLeg.id, deposit.id]
    && journal.recentRows(scope: depotScope).map(\.id) == [depotLeg.id],
    "Recent booking cards keep the correct side when an account and portfolio share an ID")
  var portfolioOnly = document
  portfolioOnly.transactions = [depotLeg]
  try check(!ledgerAccountCurrencyIsLocked(shared, in: portfolioOnly),
    "A portfolio booking with the same ID does not lock the account currency")
  try saveLedgerAccount(id: shared, name: "Renamed reserve", currency: "USD", note: "Updated",
    retired: true, in: &portfolioOnly)
  try check(portfolioOnly.accounts[0].currency == "USD" && portfolioOnly.portfolios == document.portfolios
    && portfolioOnly.transactions == [depotLeg],
    "Changing an unused account currency preserves the same-ID portfolio and its bookings")
  var metadata = document
  try saveLedgerAccount(id: shared, name: "Renamed reserve", currency: "EUR", note: "Updated",
    retired: true, in: &metadata)
  try check(ledgerAccountCurrencyIsLocked(shared, in: metadata)
    && metadata.accounts[0].name == "Renamed reserve" && metadata.accounts[0].note == "Updated"
    && metadata.accounts[0].retired == true && metadata.transactions == document.transactions,
    "A booked account still allows name, note and inactive status edits in its fixed currency")
  document.accounts = []
  try check(
    !accountScope.exists(in: document) && depotScope.exists(in: document),
    "A deleted account cannot resolve to a portfolio with the same ID")
}
