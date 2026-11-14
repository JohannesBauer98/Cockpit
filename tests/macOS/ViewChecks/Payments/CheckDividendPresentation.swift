import ReferenceCases
import AppPresentation
import PaymentsState
@testable import CockpitApp
import CoreGraphics
import CoreText
import Foundation
import PortfolioCore
import PortfolioIO
import PortfolioMarketData
import PortfolioPersistence

@MainActor func checkDividendPresentation() throws {
  let eventDocument = try parsePortfolioXML(
    String(
      contentsOf: ReferenceCase(id: "xml/security-events-null").file("input/security-events-null"), encoding: .utf8))
  guard var security = eventDocument.securities.first else {
    throw CheckFailure(description: "Security for dividend events is missing")
  }
  let originalRows = DividendEventRow.rows(security.events ?? [])
  try require(
    originalRows.count == 3 && originalRows.map(\.exDate) == ["2025-04-01", nil, nil]
      && originalRows.map(\.paymentDate) == [nil, "2025-03-15", nil]
      && originalRows.map(\.amountLabel) == ["4,56 USD", "1,23 EUR", "7,89 EUR"]
      && originalRows[1].sourceLabel == "Fixture",
    "PP dividend events show ex-date, payment date, and original currency independently")
  let fullEvent = SecurityEvent(
    date: "2025-03-01", type: "DIVIDEND_PAYMENT", source: "divvydiary.com",
    paymentDate: "2025-03-15", amount: "0.25", currency: "USD")
  let openEvent = SecurityEvent(date: "2025-02-30", type: "DIVIDEND_PAYMENT")
  security.events = [openEvent, fullEvent]
  let rows = DividendEventRow.rows(security.events ?? [])
  try require(
    rows[0].sourceLabel == "DivvyDiary" && rows[1].exDate == nil && rows[1].paymentDate == nil
      && rows[1].amountLabel == "Offen" && rows[1].sourceLabel == "Offen",
    "Unknown dividend fields remain unavailable and the provider label is readable")
  security.events = [fullEvent]
  let importedTime = "2025-05-31T07:35:08.123456"
  var draft = DividendExDateDraft(importedTime)
  let proposal = try DividendExDateProposal.find(for: security, bookingDay: "2025-03-17")
  try require(
    proposal?.exDate == "2025-03-01" && draft.value == importedTime
      && proposal?.isCurrent(for: security.id, bookingDay: "2025-03-17") == true
      && proposal?.isCurrent(for: security.id, bookingDay: "2025-03-18") == false
      && proposal?.isCurrent(for: "other", bookingDay: "2025-03-17") == false,
    "An ex-date suggestion leaves the input unchanged and remains tied to the security and booking date")
  if let proposal { draft.choose(proposal.exDate) }
  try require(
    draft.value == "2025-03-01T00:00:00", "Explicitly applying the suggestion sets the ex-date at midnight")
  draft.choose("2025-05-31")
  try require(
    draft.value == importedTime,
    "The imported time is preserved exactly when the original ex-date stays the same")
  draft.clear()
  try require(draft.value == nil, "The ex-date can be cleared explicitly")

  var booking = try parsePortfolioXML(
    String(contentsOf: ReferenceCase.resolve("reference/synthetic.xml"), encoding: .utf8))
  guard let index = booking.transactions.firstIndex(where: { $0.type == "DIVIDENDS" }) else {
    throw CheckFailure(description: "Dividend transaction for XML verification is missing")
  }
  let id = booking.transactions[index].id
  let dividend = booking.transactions[index]
  let date = String(dividend.date.prefix(10))
  let scoped = ReportAnalysisRequest(document: booking, scope: .account(dividend.ownerId),
    options: OverviewOptions(date: date))
  let (payments, options) = try paymentReport(scoped, mode: .dividends, gross: true)
  let (clientPayments, _) = try paymentReport(ReportAnalysisRequest(
    document: booking, scope: .client, options: OverviewOptions(date: date)), mode: .dividends, gross: true)
  try require(clientPayments.entries.map(\.transactionId) == [id] && payments.entries.isEmpty
    && options.accountId == dividend.ownerId && options.from == "2024-12-31",
    "Client scope includes the dividend, while a cash-only report retains its opening and excludes it as income")
  booking.transactions[index].exDate = importedTime
  var imported = try parsePortfolioXML(exportPortfolioXML(booking))
  guard let importedIndex = imported.transactions.firstIndex(where: { $0.id == id }) else {
    throw CheckFailure(description: "Dividend transaction is missing after the XML round trip")
  }
  let importedDraft = DividendExDateDraft(imported.transactions[importedIndex].exDate)
  imported.transactions[importedIndex].exDate = draft.value
  let cleared = try parsePortfolioXML(exportPortfolioXML(imported))
  try require(
    importedDraft.value == importedTime
      && cleared.transactions.first(where: { $0.id == id })?.exDate == nil,
    "PP XML preserves the imported ex-date time and accepts its later removal")
}

struct CheckDividendPresentationScenario: ViewCheckSuite {
  static let name = "payments.dividendpresentation"
  static func run() throws { try checkDividendPresentation() }
}
