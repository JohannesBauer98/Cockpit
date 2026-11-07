@testable import VermoegenApp
import CoreGraphics
import CoreText
import Foundation
import PortfolioCore
import PortfolioIO
import PortfolioMarketData
import PortfolioPersistence

@MainActor func checkBookingImportLabels() throws {
  let sharedId = "konto-123456"
  let otherId = "zweites-123456"
  let accounts = [
    Account(id: sharedId, name: "Abrechnung", currency: "EUR"),
    Account(id: otherId, name: "Abrechnung", currency: "EUR"),
    Account(id: "usd", name: "Abrechnung", currency: "USD"),
  ]
  let portfolios = [
    Portfolio(id: sharedId, name: "Depot"),
    Portfolio(id: otherId, name: "Depot"),
    Portfolio(id: "similar", name: "Depot · ID 123456"),
    Portfolio(id: "empty", name: BookingImportLabels.noPortfolio),
  ]
  let security = Security(id: sharedId, name: "Wertpapier", currency: "EUR")
  let document = PortfolioDocument(securities: [security], accounts: accounts, portfolios: portfolios)
  let labels = BookingImportLabels(document)
  try require(
    Set(accounts.map { labels.account($0.id) }).count == accounts.count
      && labels.account(sharedId).hasPrefix("Abrechnung · EUR · ID ")
      && labels.account(otherId).hasPrefix("Abrechnung · EUR · ID ")
      && labels.account("usd") == "Abrechnung · USD",
    "Accounts with matching names, currencies, and ID suffixes remain distinguishable")
  try require(
    Set(portfolios.map { labels.portfolio($0.id) }).count == portfolios.count
      && labels.portfolio("similar") == portfolios[2].name
      && labels.portfolio("empty") != BookingImportLabels.noPortfolio,
    "Portfolio labels are distinct from other display names and the empty selection")
  let reordered = BookingImportLabels(
    PortfolioDocument(accounts: Array(accounts.reversed()), portfolios: Array(portfolios.reversed())))
  try require(
    accounts.allSatisfy { labels.account($0.id) == reordered.account($0.id) }
      && portfolios.allSatisfy { labels.portfolio($0.id) == reordered.portfolio($0.id) },
    "Import labels remain stable when the input order changes")

  let accountRow = Transaction(
    id: "cash", ownerType: "account", ownerId: sharedId, type: "DIVIDENDS",
    date: "2025-01-01", amount: "50", currency: "EUR", shares: "0", securityId: sharedId)
  var depotRow = accountRow
  depotRow.ownerType = "portfolio"
  let fromPreview = Security(id: "new", name: "Aus Beleg", currency: "EUR")
  let previewLabels = BookingImportLabels(document, newSecurities: [fromPreview])
  try require(
    previewLabels.owner(accountRow) == "Konto · " + labels.account(sharedId)
      && previewLabels.owner(depotRow) == "Depot · " + labels.portfolio(sharedId)
      && previewLabels.security(accountRow.securityId) == security.name
      && previewLabels.security(fromPreview.id) == fromPreview.name,
    "CSV and PDF previews resolve accounts, portfolios, and securities by type when they share an ID")
}

struct CheckBookingImportLabelsScenario: ViewCheckSuite {
  static let name = "bookings.bookingimportlabels"
  static func run() throws { try checkBookingImportLabels() }
}
