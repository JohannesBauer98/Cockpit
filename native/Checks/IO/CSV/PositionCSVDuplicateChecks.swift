import Foundation
import PortfolioCore
import PortfolioIO

func runPositionCSVDuplicateChecks() throws -> Int {
  let account = Account(id: "account", name: "Konto", currency: "EUR")
  let portfolio = Portfolio(id: "depot", name: "Depot", referenceAccountId: account.id)
  let security = Security(id: "s", name: "Beispiel", currency: "EUR")
  let empty = PortfolioDocument(securities: [security], accounts: [account], portfolios: [portfolio])
  let header = "Datum;Uhrzeit;Wertpapiername;Wert;Stück;Notiz;Kursdatum;Kurs"
  func parse(_ rows: [String], in document: PortfolioDocument) -> PositionCSVPreview {
    parsePositionCSV(([header] + rows).joined(separator: "\n"), document: document,
      account: account, portfolio: portfolio, mapping: PositionCSVMapping(today: "2025-04-05"))
  }
  let originalRow = "2025-04-01;09:00;Beispiel;120;2;Order A;2025-04-01;60"
  let original = parse([originalRow], in: empty)
  let booked = try applyPositionCSV(original, to: empty)
  let changedQuote = "2025-04-01;09:00;Beispiel;120,00;2,000;Order A;2025-04-01;61"
  let otherTime = "2025-04-01;09:01;Beispiel;120;2;Order A;2025-04-02;62"
  let otherNote = "2025-04-01;09:00;Beispiel;120;2;Order B;;"
  let otherShares = "2025-04-01;09:00;Beispiel;120;3;Order A;;"
  let newSecurity = "2025-04-01;09:00;Neues Papier;80;4;;2025-04-01;20"
  let preview = parse([changedQuote, otherTime, otherNote, otherShares, newSecurity], in: booked)
  let purchases = preview.transactions.filter { $0.ownerType == "portfolio" }
  try require(preview.errors.isEmpty && preview.possibleDuplicatePurchaseIds == [purchases[0].id],
    "Only the matching prior pair is flagged; time, quantity, note and security can distinguish buys")
  let defaultSelection = preview.selection()
  try require(defaultSelection.transactions.count == 8 && defaultSelection.securities.count == 1,
    "Skipping one purchase retains four complete pairs and the new security")
  let defaultImport = try applyPositionCSV(preview, to: booked)
  try require(defaultImport.transactions.count == 10 && defaultImport.securities[0].prices == [
    Price(date: "2025-04-01", value: "60"), Price(date: "2025-04-02", value: "62")
  ], "A skipped pair neither changes its historical quote nor drops a chosen row's quote")
  let explicit = try applyPositionCSV(
    preview, to: booked, includingDuplicates: preview.possibleDuplicatePurchaseIds)
  try require(explicit.transactions.count == 12 && explicit.securities[0].prices.first?.value == "61",
    "Explicit selection restores both entries and the matching quote")
  let repeated = parse([originalRow], in: booked)
  try require(repeated.selection().transactions.isEmpty, "A file with only duplicates has no default selection")
  do {
    _ = try applyPositionCSV(repeated, to: booked)
    throw CheckFailure(description: "An all-duplicate import must not persist an empty change")
  } catch is PortfolioIOError {}
  do {
    _ = try applyPositionCSV(preview, to: booked, includingDuplicates: [purchases[1].id])
    throw CheckFailure(description: "Only flagged IDs may be explicitly selected")
  } catch is PortfolioIOError {}

  let firstNewRow = "2025-04-01;09:00;Neues Papier;80;4;;;"
  let repeatedNew = parse([firstNewRow, newSecurity], in: empty)
  try require(repeatedNew.possibleDuplicatePurchaseIds.count == 1
    && repeatedNew.selection().transactions.count == 2
    && repeatedNew.selection().securities.first?.prices.isEmpty == true,
    "Repeated rows in an initial file are flagged and an excluded row cannot add its new quote")
  let optedNew = repeatedNew.selection(includingDuplicates: repeatedNew.possibleDuplicatePurchaseIds)
  try require(optedNew.transactions.count == 4 && optedNew.securities.first?.prices.count == 1,
    "Explicit selection of repeated rows can record both legitimate purchases")

  let missingNote = "2025-04-01;09:00;Beispiel;120;2;;;"
  let ambiguous = parse([missingNote, originalRow], in: booked)
  try require(ambiguous.possibleDuplicatePurchaseIds == [ambiguous.transactions[2].id],
    "An exact note match takes priority over an earlier unlabelled row")
  var unlinked = booked
  unlinked.transactions.removeAll { $0.ownerType == "account" }
  unlinked.transactions[0].crossEntryId = nil
  try require(parse([originalRow], in: unlinked).possibleDuplicatePurchaseIds.isEmpty,
    "An unlinked legacy depot entry cannot prove the purchase account")
  var otherAccount = booked
  otherAccount.accounts.append(Account(id: "other", name: "Anderes Konto", currency: "EUR"))
  otherAccount.transactions[1].ownerId = "other"
  try require(parse([originalRow], in: otherAccount).possibleDuplicatePurchaseIds.isEmpty,
    "A linked debit in another account is distinct")
  let undated = parse([";;Beispiel;120;2;;;"], in: empty)
  try require(undated.warnings.contains { $0.contains("Importtag") },
    "Rows with an assumed date warn about re-import on another day")
  return 13
}

struct PositionCSVDuplicateCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.csv.positioncsvduplicate"
  static func run() async throws -> Int { try runPositionCSVDuplicateChecks() }
}
