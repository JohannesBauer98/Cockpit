import ReferenceCases
@testable import VermoegenApp
import CoreGraphics
import CoreText
import Foundation
import PortfolioCore
import PortfolioIO
import PortfolioMarketData
import PortfolioPersistence

@MainActor func checkContextualBookingImport() throws {
  let account = Account(id: "import-account", name: "Verrechnung", currency: "EUR")
  let otherAccount = Account(id: "import-other-account", name: account.name, currency: "EUR")
  let depot = Portfolio(id: "import-depot", name: "Depot", referenceAccountId: account.id)
  let otherDepot = Portfolio(
    id: "import-other-depot", name: depot.name, referenceAccountId: otherAccount.id)
  let document = PortfolioDocument(
    accounts: [otherAccount, account], portfolios: [otherDepot, depot])
  let project = UUID()
  let accountLaunch = BookingImportLaunch(project: project, target: .account(account.id), format: .csv)
  let depotLaunch = BookingImportLaunch(project: project, target: .portfolio(depot.id), format: .pdf)
  guard let cashTargets = accountLaunch.initialTargets(in: document, project: project),
    let depotTargets = depotLaunch.initialTargets(in: document, project: project)
  else {
    throw CheckFailure(description: "Accounts and portfolios could not be resolved in the import context")
  }
  try require(
    cashTargets == BookingImportTargets(accountId: account.id, portfolioId: nil)
      && depotTargets == BookingImportTargets(accountId: account.id, portfolioId: depot.id)
      && depotLaunch.initialTargets(in: document, project: UUID()) == nil,
    "Import preselection uses IDs in the open project even when accounts and portfolios share names")

  var changed = document
  changed.accounts.removeLast()
  let noReference = depotLaunch.initialTargets(in: changed, project: project)
  try require(
    noReference == BookingImportTargets(accountId: nil, portfolioId: depot.id)
      && accountLaunch.initialTargets(in: changed, project: project) == nil
      && (try? noReference?.context(in: changed)) == nil
      && (try? depotTargets.context(in: changed)) == nil,
    "A missing settlement account stays unselected and a deleted account blocks the preview")

  changed = document
  changed.portfolios.removeLast()
  try require(
    depotLaunch.initialTargets(in: changed, project: project) == nil
      && (try? depotTargets.context(in: changed)) == nil,
    "A portfolio deleted since selection is rejected before preview")

  let cash = parseCSV(
    "Datum;Typ;Betrag;Währung\n2025-01-01;DEPOSIT;50,00;EUR",
    context: try cashTargets.context(in: document))
  try require(
    cash.errors.isEmpty && cash.transactions.count == 1
      && cash.transactions.first?.ownerType == "account"
      && cash.transactions.first?.ownerId == account.id,
    "The CSV preview creates a deposit for the selected account")

  let input = PDFImportInput(
    id: "postbank-buy", filename: "Kauf02.pdf",
    text: try String(contentsOf: ReferenceCase.resolve("reference/importers/postbank-Kauf02.txt"), encoding: .utf8))
  let batch = parsePDFBatch([input], context: try depotTargets.context(in: document))
  let preview = assembleImportBatch(batch, including: [input.id]).preview
  try require(
    preview.errors.isEmpty && preview.transactions.count == 2
      && preview.transactions.first { $0.ownerType == "portfolio" }?.ownerId == depot.id
      && preview.transactions.first { $0.ownerType == "account" }?.ownerId == account.id
      && preview.transactions.first?.crossEntryId != nil
      && preview.transactions.first?.crossEntryId == preview.transactions.last?.crossEntryId
      && document.transactions.isEmpty && document.securities.isEmpty,
    "The Postbank preview links the selected portfolio and settlement account before applying changes")

  let foreignAccount = Account(id: "import-usd", name: account.name, currency: "USD")
  var multiCurrency = document
  multiCurrency.accounts.append(foreignAccount)
  let pdfContext = try depotTargets.context(
    in: multiCurrency,
    currencyAccounts: ["USD": foreignAccount.id, "CHF": otherAccount.id, "EUR": account.id],
    pdfTransferAccountId: otherAccount.id)
  try require(
    pdfContext.accountId == account.id && pdfContext.pdfTransferAccount?.id == otherAccount.id
      && pdfContext.currencyAccountIds == ["USD": foreignAccount.id],
    "PDF settlement accounts by currency and same-currency counteraccounts remain distinct")
  try require(
    (try? depotTargets.context(in: multiCurrency, pdfTransferAccountId: foreignAccount.id)) == nil
      && (try? depotTargets.context(in: multiCurrency, pdfTransferAccountId: account.id)) == nil,
    "PDF import rejects the same account or a counteraccount with the wrong currency")

  let foreignInput = PDFImportInput(
    id: "ebase-foreign", filename: "Umsatzabrechnung04.pdf",
    text: try String(contentsOf: ReferenceCase.resolve("reference/ebase/Umsatzabrechnung04.txt"), encoding: .utf8))
  let foreignBatch = parsePDFBatch([foreignInput], context: pdfContext)
  let foreignPreview = assembleImportBatch(foreignBatch, including: [foreignInput.id]).preview
  let foreignPayments = foreignPreview.transactions.filter { $0.ownerType == "account" }
  try require(
    foreignPreview.errors.isEmpty && !foreignPayments.isEmpty
      && foreignPayments.allSatisfy { $0.currency == "USD" && $0.ownerId == foreignAccount.id },
    "The ebase PDF preview uses the explicitly assigned USD account")
}

struct CheckContextualBookingImportScenario: ViewCheckSuite {
  static let name = "bookings.contextualbookingimport"
  static func run() throws { try checkContextualBookingImport() }
}
