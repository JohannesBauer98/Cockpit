import ReferenceCases
import Foundation
import PortfolioCore
import PortfolioIO

func runImportBatchChecks() throws -> Int {
  var checks = 0
  func check(_ condition: @autoclosure () -> Bool, _ message: String) throws {
    try require(condition(), message)
    checks += 1
  }
  let security = Security(id: "shared", name: "Gemeinsam", currency: "EUR", isin: "DE000A0F5UH1")
  var first = ImportPreview(source: "Bank")
  first.securities = [security]
  first.transactions = [
    Transaction(
      id: "p", ownerType: "portfolio", ownerId: "depot", type: "BUY", date: "2025-01-02T12:00:00",
      amount: "100", currency: "EUR", shares: "1", securityId: "shared", crossEntryId: "pair"),
    Transaction(
      id: "a", ownerType: "account", ownerId: "konto", type: "BUY", date: "2025-01-02T12:00:00",
      amount: "100", currency: "EUR", shares: "0", securityId: "shared", crossEntryId: "pair"),
  ]
  var second = ImportPreview(source: "Bank")
  second.transactions = [
    Transaction(
      id: "d", ownerType: "account", ownerId: "konto", type: "DIVIDENDS",
      date: "2025-02-01T00:00:00", amount: "3", currency: "EUR", shares: "0", securityId: "shared")
  ]
  second.warnings = ["Dokument prüfen"]
  var failed = first
  failed.errors = ["Nicht vollständig aufgelöst"]
  let files = [
    ImportBatchFile(id: "one", filename: "gleich.pdf", preview: first),
    ImportBatchFile(id: "two", filename: "gleich.pdf", preview: second),
    ImportBatchFile(id: "bad", filename: "fehler.pdf", preview: failed),
  ]
  let batch = ImportBatchPreview(files: files, securities: [security], existingSecurityIds: [])
  let all = assembleImportBatch(batch, including: ["one", "two", "bad"])
  try check(
    all.preview.errors.count == 1 && all.preview.transactions.count == 3,
    "Invalid selected file blocks import without partial transactions")
  try check(
    all.preview.errors[0].contains("fehler.pdf") && all.preview.warnings[0].contains("gleich.pdf"),
    "Batch messages retain file attribution")
  let onlySecond = assembleImportBatch(batch, including: ["two"])
  try check(
    onlySecond.preview.errors.isEmpty && onlySecond.preview.securities == [security]
      && onlySecond.preview.transactions.map(\.id) == ["d"],
    "Excluded introducing file retains referenced security")
  try check(
    onlySecond.transactionFileIds == ["d": "two"] && onlySecond.selectedFileIds == ["two"],
    "File attribution uses stable IDs despite duplicate names")
  let onlyFirst = assembleImportBatch(batch, including: ["one"])
  try check(
    onlyFirst.preview.transactions.count == 2
      && Set(onlyFirst.preview.transactions.compactMap(\.crossEntryId)) == ["pair"],
    "Whole-file selection preserves buy/sell pair")
  let empty = assembleImportBatch(batch, including: [])
  try check(
    empty.preview.transactions.isEmpty && empty.preview.securities.isEmpty
      && empty.preview.errors.isEmpty, "Empty selection adds no orphan securities")
  try check(
    !assembleImportBatch(batch, including: ["missing"]).preview.errors.isEmpty,
    "Stale file selection rejected")
  var invalid = batch
  invalid.files.append(files[0])
  try check(
    !assembleImportBatch(invalid, including: ["one"]).preview.errors.isEmpty,
    "Duplicate file identities rejected")
  invalid = batch
  invalid.files[1].preview.transactions[0].id = "p"
  try check(
    !assembleImportBatch(invalid, including: ["one", "two"]).preview.errors.isEmpty,
    "Duplicate transaction identities cannot overwrite provenance")
  invalid = batch
  invalid.files[1].preview.transactions[0].crossEntryId = "pair"
  try check(
    !assembleImportBatch(invalid, including: ["one", "two"]).preview.errors.isEmpty,
    "Cross-document pair collision rejected")
  invalid = batch
  invalid.securities = []
  try check(
    !assembleImportBatch(invalid, including: ["two"]).preview.errors.isEmpty,
    "Missing shared security rejected")
  invalid.existingSecurityIds = ["shared"]
  let existing = assembleImportBatch(invalid, including: ["two"])
  try check(
    existing.preview.errors.isEmpty && existing.preview.securities.isEmpty,
    "Existing security remains a reference only")
  invalid = batch
  var conflict = security
  conflict.currency = "USD"
  invalid.securities.append(conflict)
  try check(
    !assembleImportBatch(invalid, including: ["two"]).preview.errors.isEmpty,
    "Conflicting security identities rejected")
  invalid = batch
  invalid.existingSecurityIds = ["shared"]
  try check(
    !assembleImportBatch(invalid, including: ["two"]).preview.errors.isEmpty,
    "New security cannot overwrite existing identity")
  let context = ImportContext(accountId: "konto", portfolioId: "depot", accountCurrency: "EUR")
  let failures = parsePDFBatch(
    [
      PDFImportInput(id: "locked", filename: "gesperrt.pdf", error: "Gesperrte Datei"),
      PDFImportInput(id: "empty", filename: "leer.pdf", text: " \n"),
    ], context: context)
  try check(
    failures.files.allSatisfy { !$0.preview.errors.isEmpty } && failures.securities.isEmpty,
    "Read failures and empty texts remain per-file failures")
  let root = CheckPaths.repository
  let text = try String(
    contentsOf: ReferenceCase(id: "pdf/traderepublic-complete").file("input/fixtures/Kauf23"),
    encoding: .utf8)
  let parsed = parsePDFBatch(
    [
      PDFImportInput(id: "b1", filename: "kauf.pdf", text: text),
      PDFImportInput(id: "b2", filename: "kopie.pdf", text: text),
    ], context: context)
  try check(
    parsed.files.count == 2 && parsed.files.allSatisfy { $0.preview.errors.isEmpty },
    "Two original PDF fixtures parse in a batch")
  try check(
    parsed.securities.count == 1
      && Set(parsed.files.flatMap { $0.preview.transactions.compactMap(\.securityId) }).count == 1,
    "Sequential PDF parser shares security identity")
  let parsedSecond = assembleImportBatch(parsed, including: ["b2"])
  try check(
    parsedSecond.preview.errors.isEmpty && parsedSecond.preview.securities.count == 1
      && !parsedSecond.preview.transactions.isEmpty,
    "Actual PDF retains shared security after first file exclusion")
  let parsedAll = assembleImportBatch(parsed, including: ["b1", "b2"])
  try check(
    parsedAll.preview.errors.isEmpty
      && parsedAll.preview.transactions.count
        == parsed.files.reduce(0) { $0 + $1.preview.transactions.count },
    "Financial duplicate review remains separate from batch assembly")
  let encoded = try JSONEncoder().encode(parsed)
  let decoded = try JSONDecoder().decode(ImportBatchPreview.self, from: encoded)
  try check(
    assembleImportBatch(decoded, including: ["b2"]).preview.transactions
      == parsedSecond.preview.transactions,
    "Batch serialization retains identities and transaction values")
  return checks
}

struct ImportBatchCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.importbatch"
  static func run() async throws -> Int { try runImportBatchChecks() }
}
