import ReferenceCases
@testable import VermoegenApp
import CoreGraphics
import CoreText
import Foundation
import PortfolioCore
import PortfolioIO
import PortfolioMarketData
import PortfolioPersistence

@MainActor func checkBookingCopyDraft() throws {
  let xml = try String(contentsOf: ReferenceCase.resolve("reference/synthetic.xml"), encoding: .utf8)
  let document = try parsePortfolioXML(
    xml.replacingOccurrences(
      of: "<date>2025-01-01T00:00</date>",
      with: "<date>2025-01-01T09:43:27.123456789</date><note>Original &amp; geprüft</note>"))
  guard let original = document.transactions.first(where: { $0.type == "DEPOSIT" }) else {
    throw CheckFailure(description: "Original transaction is missing")
  }
  let stamp = DocumentStamp(identity: UUID(), revision: 42)
  guard let draft = BookingCopyDraft(sourceId: original.id, document: document, stamp: stamp),
    let date = WorkbenchFormat.day(original.date)
  else { throw CheckFailure(description: "Duplicate transaction draft is missing") }
  try require(
    draft.source == original && document.transactions.contains(original)
      && original.sourcePath != nil && original.note == "Original & geprüft",
    "Opening and discarding the draft preserves the imported source transaction")

  let copy = try draft.transaction(
    ownerId: original.ownerId, type: original.type, date: date,
    time: WorkbenchFormat.transactionTime(original.date), amount: original.amount,
    note: original.note ?? "", in: document, stamp: stamp)
  try require(
    copy.id != original.id && copy.ownerId == original.ownerId && copy.type == original.type
      && copy.date == "2025-01-01T09:43:27.123456789" && copy.amount == original.amount
      && copy.currency == original.currency && copy.note == original.note
      && copy.sourcePath == nil && copy.crossEntryId == nil,
    "The new transaction keeps date and nanoseconds, receives its own ID, and has no source path")

  let edited = try draft.transaction(
    ownerId: original.ownerId, type: "INTEREST", date: date, time: "11:12:13", amount: "7,50",
    note: " Geändert ", in: document, stamp: stamp)
  try require(
    edited.id != copy.id && edited.type == "INTEREST" && edited.date == "2025-01-01T11:12:13"
      && edited.amount == "7.5" && edited.note == "Geändert" && document.transactions.contains(original),
    "Draft fields can be edited independently of the original transaction")

  var stored = document
  try LedgerCommands.upsert(copy, in: &stored)
  let reloaded = try parsePortfolioXML(exportPortfolioXML(stored))
  let restored = reloaded.transactions.first { $0.id == copy.id }
  try require(
    reloaded.transactions.count == document.transactions.count + 1
      && reloaded.transactions.contains(original) && restored?.date == original.date
      && restored?.ownerId == original.ownerId && restored?.sourcePath != original.sourcePath,
    "Saving once preserves the original node and adds a separate PP XML node")

  func finish(_ document: PortfolioDocument, stamp: DocumentStamp) -> Transaction? {
    try? draft.transaction(
      ownerId: original.ownerId, type: original.type, date: date,
      time: WorkbenchFormat.transactionTime(original.date), amount: original.amount,
      note: original.note ?? "", in: document, stamp: stamp)
  }
  var removed = document
  removed.transactions.removeAll { $0.id == original.id }
  try require(
    finish(document, stamp: DocumentStamp(identity: UUID(), revision: 42)) == nil
      && finish(document, stamp: DocumentStamp(identity: stamp.identity, revision: 43)) == nil
      && finish(removed, stamp: stamp) == nil,
    "A stale project, stale revision, or deleted source blocks creating the transaction")

  var paired = original
  paired.crossEntryId = "pair"
  var withUnits = original
  withUnits.units = [TransactionUnit(type: "FEE", amount: "1", currency: original.currency)]
  var withSecurity = original
  withSecurity.securityId = document.securities.first?.id
  var planned = document
  planned.plans = [
    InvestmentPlan(
      id: "plan", name: "Plan", accountId: original.ownerId, start: "2025-01-01", amount: "25",
      type: "DEPOSIT", transactionIds: [original.id])
  ]
  var foreign = document
  foreign.accounts.append(Account(id: "usd", name: "USD", currency: "USD"))
  let wrongCurrency = try? draft.transaction(
    ownerId: "usd", type: original.type, date: date, time: "", amount: original.amount,
    note: "", in: foreign, stamp: stamp)
  try require(
    !BookingCopyDraft.supports(paired, in: document)
      && !BookingCopyDraft.supports(withUnits, in: document)
      && !BookingCopyDraft.supports(withSecurity, in: document)
      && BookingCopyDraft(sourceId: original.id, document: planned, stamp: stamp) == nil
      && wrongCurrency == nil,
    "Counterentries, units, securities, plan references, and FX details are excluded from the copy")
}

struct CheckBookingCopyDraftScenario: ViewCheckSuite {
  static let name = "bookings.bookingcopydraft"
  static func run() throws { try checkBookingCopyDraft() }
}
