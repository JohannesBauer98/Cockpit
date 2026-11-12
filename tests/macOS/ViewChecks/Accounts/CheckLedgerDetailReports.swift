@testable import CockpitApp
import FeatureAccounts
import AppPresentation
import CoreGraphics
import CoreText
import Foundation
import PortfolioCore
import PortfolioIO
import PortfolioMarketData
import PortfolioPersistence

@MainActor func checkLedgerDetailReports() throws {
  for count in [0, 1, 2, 10, 15, 16, 23, 30, 31] {
    for size in [10, 15] {
      let pages = PortfolioPositionsPage(totalCount: count, pageSize: size)
      let indices = (0..<pages.pageCount).flatMap { index in
        Array(PortfolioPositionsPage(totalCount: count, pageSize: size, requestedPage: index).range)
      }
      try require(indices == Array(0..<count),
        "Position pages cover every row exactly once across size and boundary cases")
    }
  }
  let last = PortfolioPositionsPage(totalCount: 23, requestedPage: 1)
  let shrunk = PortfolioPositionsPage(totalCount: 2, requestedPage: 1)
  try require(last.range == 15..<23 && last.pageCount == 2 && shrunk.range == 0..<2,
    "The final page includes its last position and a shrinking report clamps stale pages")
  let notes = PortfolioDetailNote.grouped(
    portfolio: ["Shared", "Portfolio only", "Shared"],
    referenceAccount: ["Shared", "Account only", "Account only"])
  try require(notes.map(\.message) == ["Shared", "Portfolio only", "Account only"]
    && notes[0].affectsPortfolio && notes[0].affectsReferenceAccount
    && notes[1].affectsPortfolio && !notes[1].affectsReferenceAccount
    && !notes[2].affectsPortfolio && notes[2].affectsReferenceAccount
    && PortfolioDetailNote.grouped(portfolio: [], referenceAccount: []).isEmpty,
    "Identical notes appear once, preserve both scopes and retain distinct messages")

  let security = Security(
    id: "detail-security", name: "Wertpapier", currency: "USD",
    prices: [Price(date: "2025-01-01", value: "12")])
  let usd = Account(id: "detail-usd", name: "Abrechnung", currency: "USD")
  let eur = Account(id: "detail-eur", name: "Abrechnung", currency: "EUR", retired: true)
  let first = Portfolio(id: "detail-depot", name: "Depot", referenceAccountId: usd.id)
  let second = Portfolio(
    id: "detail-other", name: "Depot", referenceAccountId: eur.id, retired: true)
  let empty = Portfolio(id: "detail-empty", name: "Leeres Depot")
  let transactions = [
    Transaction(
      id: "detail-funding", ownerType: "account", ownerId: usd.id, type: "DEPOSIT",
      date: "2025-01-01", amount: "1000", currency: "USD", shares: "0"),
    Transaction(
      id: "detail-buy-cash", ownerType: "account", ownerId: usd.id, type: "BUY",
      date: "2025-01-02T09:00", amount: "100", currency: "USD", shares: "0", securityId: security.id,
      crossEntryId: "detail-buy"),
    Transaction(
      id: "detail-buy-security", ownerType: "portfolio", ownerId: first.id, type: "BUY",
      date: "2025-01-02T09:00", amount: "100", currency: "USD", shares: "10", securityId: security.id,
      crossEntryId: "detail-buy"),
    Transaction(
      id: "detail-transfer-out", ownerType: "account", ownerId: usd.id, type: "TRANSFER_OUT",
      date: "2025-01-03", amount: "40", currency: "USD", shares: "0", crossEntryId: "detail-transfer"),
    Transaction(
      id: "detail-transfer-in", ownerType: "account", ownerId: eur.id, type: "TRANSFER_IN",
      date: "2025-01-03", amount: "20", currency: "EUR", shares: "0", crossEntryId: "detail-transfer"),
    Transaction(
      id: "detail-other-security", ownerType: "portfolio", ownerId: second.id,
      type: "DELIVERY_INBOUND", date: "2025-01-01", amount: "28", currency: "USD", shares: "2",
      securityId: security.id),
    Transaction(
      id: "detail-future-funding", ownerType: "account", ownerId: usd.id, type: "DEPOSIT",
      date: "2025-01-07", amount: "99", currency: "USD", shares: "0"),
  ]
  var document = PortfolioDocument(
    baseCurrency: "EUR", securities: [security], accounts: [eur, usd],
    portfolios: [first, second, empty], transactions: transactions,
    exchangeRates: [ExchangeRate(date: "2025-01-01", baseCurrency: "EUR", currency: "USD", rate: "2")])
  let options = OverviewOptions(date: "2025-01-04", from: "2025-01-02")
  let account = try calculateLedgerDetail(.account(usd.id), document: document, options: options)
  try require(
    account.overview.baseCurrency == "USD" && account.overview.balances.map(\.accountId) == [usd.id]
      && account.overview.balances.first?.balance == "860" && account.overview.holdings.isEmpty
      && account.overview.timeline.map(\.date) == ["2025-01-02", "2025-01-03", "2025-01-04"]
      && account.overview.timeline.map(\.value) == [900, 860, 860],
    "Account details compute daily balances in the account currency for the selected period and account")

  let depot = try calculateLedgerDetail(.portfolio(first.id), document: document, options: options)
  try require(
    depot.overview.securitiesValue == "60" && depot.overview.totalValue == "60"
      && depot.overview.balances.isEmpty && depot.overview.holdings.map(\.portfolioId) == [first.id]
      && depot.overview.holdings.map(\.shares) == ["10"]
      && depot.positions.first?.metrics.value == "60"
      && depot.referenceBalance?.accountId == usd.id && depot.referenceBalance?.currency == "USD"
      && depot.referenceBalance?.balance == "860" && document.transactions == transactions,
    "Portfolio details value the selected portfolio and display its unchanged settlement balance separately")

  let balances = try calculateLedgerBalances(document: document, date: options.date)
  try require(
    balances.cashValue == "450" && balances.accountBalances == [usd.id: "860", eur.id: "20"]
      && balances.portfolioValues == [first.id: "60", second.id: "12", empty.id: "0"]
      && balances.portfolioTotal == "72",
    "Cutoff-date list values include FX and both totals with inactive accounts and portfolios")

  var withoutQuotes = document
  withoutQuotes.securities[0].prices = []
  let fallback = try calculateLedgerBalances(document: withoutQuotes, date: options.date)
  try require(
    fallback.portfolioValues[first.id] == "50" && fallback.portfolioValues[second.id] == "14"
      && fallback.portfolioTotal == "64",
    "The portfolio total adds valuations from each portfolio's latest transaction")

  document.exchangeRates = []
  let missingFX = try calculateLedgerBalances(document: document, date: options.date)
  try require(
    missingFX.cashValue == nil && missingFX.accountBalances == balances.accountBalances
      && missingFX.portfolioValues == [empty.id: "0"] && missingFX.portfolioTotal == nil,
    "Missing FX rates leave only affected values unavailable")
  let unavailable = try calculateLedgerDetail(
    .portfolio(first.id), document: document, options: options)
  try require(
    unavailable.overview.securitiesValue == nil && unavailable.overview.holdings.first?.value == "120"
      && unavailable.overview.warnings.contains { $0.contains("Wechselkurs USD/EUR") }
      && unavailable.positions.count == 1 && unavailable.positions.first?.metrics.value == nil
      && unavailable.positions.first?.metrics.gain == nil
      && unavailable.referenceBalance?.balance == "860",
    "Missing FX leaves the portfolio total unavailable and preserves values in their original currencies")

  var edits = document
  try saveLedgerAccount(id: nil, name: "Temporary account", currency: "CHF", note: "Example",
    retired: false, in: &edits)
  try require(edits.accounts.count == document.accounts.count + 1, "The new account is available to the editor")
  let unused = edits.accounts[document.accounts.count]
  try saveLedgerAccount(id: unused.id, name: "Reserve", currency: "GBP", note: nil,
    retired: true, in: &edits)
  try require(edits.accounts.last?.name == "Reserve" && edits.accounts.last?.currency == "GBP"
    && edits.accounts.last?.retired == true && edits.accounts.last?.note == nil,
    "The shared editor can change an unused account and mark it inactive")
  let beforeRejectedEdit = edits
  let usedCurrencyEdit: Void? = try? saveLedgerAccount(id: usd.id, name: usd.name, currency: "CHF",
    note: nil, retired: false, in: &edits)
  let usedDeletion: Void? = try? removeLedgerOwner(.account(usd.id), from: &edits)
  try require(usedCurrencyEdit == nil && usedDeletion == nil && beforeRejectedEdit == edits,
    "A booked account cannot change its currency or be removed")
  try removeLedgerOwner(.account(unused.id), from: &edits)
  try require(edits.accounts == document.accounts && edits.transactions == document.transactions,
    "Removing an unused account preserves the existing accounts and bookings")

  document.portfolios.removeFirst()
  let stale = try? calculateLedgerDetail(.portfolio(first.id), document: document, options: options)
  try require(
    stale == nil && LedgerDetailTarget.account(first.id).resolve(in: document) == nil
      && LedgerDetailTarget.portfolio(second.id).resolve(in: document) != nil,
    "A removed portfolio does not resolve to another portfolio with the same name")
}

struct CheckLedgerDetailReportsScenario: ViewCheckSuite {
  static let name = "accounts.ledgerdetailreports"
  static func run() throws { try checkLedgerDetailReports() }
}
