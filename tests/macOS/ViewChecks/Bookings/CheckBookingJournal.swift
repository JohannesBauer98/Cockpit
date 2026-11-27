@testable import CockpitApp
import CoreGraphics
import CoreText
import Foundation
import PortfolioCore
import PortfolioIO
import PortfolioMarketData
import PortfolioPersistence

@MainActor func checkBookingJournal() throws {
  var journalDocument = lookupDocument
  journalDocument.securities[0].wkn = "AB1234"
  journalDocument.transactions[0].amount = "100.95"
  journalDocument.transactions[1].amount = "100.95"
  journalDocument.transactions[1].shares = "1.23456"
  journalDocument.transactions[1].units = [
    TransactionUnit(type: "FEE", amount: "1.5", currency: "USD"),
    TransactionUnit(type: "TAX", amount: "0.22", currency: "USD"),
  ]
  let purchase = journalDocument.transactions[1]
  let deposit = PortfolioCore.Transaction(
    id: "remaining", ownerType: "account", ownerId: euroAccount.id, type: "DEPOSIT",
    date: "2025-03-01", amount: "430", currency: "EUR", shares: "0", note: "Verbleibt")
  let outgoing = PortfolioCore.Transaction(
    id: "outgoing", ownerType: "account", ownerId: euroAccount.id, type: "TRANSFER_OUT",
    date: "2025-04-01", amount: "90", currency: "EUR", shares: "0", crossEntryId: "fx")
  let incoming = PortfolioCore.Transaction(
    id: "incoming", ownerType: "account", ownerId: dollarAccount.id, type: "TRANSFER_IN",
    date: "2025-04-01", amount: "100", currency: "USD", shares: "0", crossEntryId: "fx")
  journalDocument.transactions += [deposit, outgoing, incoming]
  let group = PortfolioGroup(
    id: "journal-group", name: "Teilkonto", portfolioIds: [], accountIds: [dollarAccount.id],
    weights: [dollarAccount.id: 5000])
  journalDocument.portfolioGroups = [group]
  journalDocument.plans = [
    InvestmentPlan(
      id: "journal-plan", name: "Sparplan", securityId: searchSecurity.id,
      portfolioId: secondPortfolio.id, accountId: dollarAccount.id, start: "2025-01-02",
      amount: "100.95", transactionIds: [purchase.id])
  ]
  let journal = BookingJournal(journalDocument)
  try require(
    journal.rows(scope: .all) == [purchase, deposit, outgoing]
      && journal.rows(scope: .owner(.account(dollarAccount.id))).map(\.id) == [cashTrade.id, incoming.id],
    "The global journal deduplicates trades while the account journal shows its stored transaction sides")
  var recentDocument = journalDocument
  var latest = deposit
  latest.id = "latest"
  latest.date = "2025-05-01T12:00:00"
  var sameTime = latest
  sameTime.id = "latest-added-last"
  recentDocument.transactions += [latest, sameTime]
  let recent = BookingJournal(recentDocument)
  try require(
    recent.recentRows(scope: .all).map(\.id) == [sameTime.id, latest.id, outgoing.id, deposit.id]
      && recent.recentRows(scope: .owner(.account(dollarAccount.id))).map(\.id) == [incoming.id, cashTrade.id]
      && recent.recentRows(scope: .owner(.portfolio(secondPortfolio.id))) == [purchase]
      && recent.recentRows(scope: .owner(.account("missing"))).isEmpty,
    "Recent transactions preserve journal scope and show at most four newest entries")
  let grouped = journal.rows(scope: .group(group.id))
  try require(
    grouped == [purchase, outgoing]
      && journal.counterpartNames(for: grouped)[purchase.id] == dollarAccount.name,
    "The group journal includes counterpart owners and shows original amounts, units, and types")
  for search in [" US1234567890 ", "ab1234", "APPL", "Dollarreserve", "100,9", "1,235"] {
    try require(
      journal.rows(scope: .all, search: search).contains(purchase),
      "Journal search matches identifiers, counteraccounts, or German number prefixes (\(search))")
  }
  try require(
    journal.rows(scope: .all, search: "10,0").isEmpty,
    "Decimal prefix search requires the same integer part")
  for search in ["100,9", "1,235", "Verbleibt"] {
    try require(
      journal.rows(scope: .all, search: search, includeFinancialDetails: false).isEmpty,
      "Journal search excludes masked amounts, quantities, and notes")
  }
  try require(
    journal.rows(scope: .all, search: "AB1234", includeFinancialDetails: false) == [purchase],
    "Journal search still matches security identifiers when values are masked")
  try require(
    journal.rows(scope: .all, kind: BookingKindGroup.taxes.rawValue) == [purchase]
      && journal.rows(scope: .all, kind: BookingKindGroup.fees.rawValue) == [purchase]
      && journal.rows(scope: .all, kind: BookingKindGroup.transfers.rawValue) == [outgoing]
      && bookingCreationType(BookingKindGroup.trades.rawValue) == nil,
    "Transaction groups account for units, transfers, and entry defaults")
  let clipped = visibleBookingSelection(
    [purchase.id, deposit.id],
    rows: journal.rows(scope: .group(group.id), dates: "2025-01-01"..."2025-02-01"))
  try require(
    clipped == [purchase], "Changing filters removes hidden transactions from the selection")
  let csv = exportBookingRows([outgoing, purchase], document: journalDocument)
  let lines = csv.components(separatedBy: "\r\n")
  try require(
    lines.count == 3 && lines[1].contains("TRANSFER_OUT") && lines[2].contains("100.95")
      && !csv.contains("Verbleibt"),
    "The CSV includes only the selected view or selection in table order")
  let initial = try parsePortfolioXML(exportPortfolioXML(journalDocument))
  var deleted = initial
  let ids: Set<String> = [purchase.id, incoming.id, outgoing.id]
  let affected = BookingJournal(initial).affectedRows(deleting: ids)
  let deletionCount = try LedgerCommands.deleteTransactions(ids, in: &deleted)
  let reparsed = try parsePortfolioXML(exportPortfolioXML(deleted))
  let reparsedGroup = reparsed.portfolioGroups?.first
  try require(
    affected.count == 4 && deletionCount == affected.count
      && reparsed.transactions.map(\.id) == [deposit.id]
      && reparsed.plans.first?.transactionIds.isEmpty == true
      && reparsedGroup?.accountIds == group.accountIds
      && reparsedGroup?.portfolioIds == group.portfolioIds
      && group.accountIds.allSatisfy { reparsedGroup?.accountWeight($0) == group.accountWeight($0) }
      && group.portfolioIds.allSatisfy { reparsedGroup?.portfolioWeight($0) == group.portfolioWeight($0) },
    "Confirmed bulk deletion removes selected pairs and plan links exactly once through the XML round trip"
  )
}

struct CheckBookingJournalScenario: ViewCheckSuite {
  static let name = "bookings.bookingjournal"
  static func run() throws { try checkBookingJournal() }
}
