import AppSession
import ReferenceCases
@testable import CockpitApp
import CoreGraphics
import CoreText
import Foundation
import PortfolioCore
import PortfolioIO
import PortfolioMarketData
import PortfolioPersistence

@MainActor func checkPDFImportReview() throws {
  let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
  defer { try? FileManager.default.removeItem(at: directory) }
  let first = directory.appendingPathComponent("Kauf.pdf")
  let invalid = directory.appendingPathComponent("Fehler.pdf")
  let repeated = directory.appendingPathComponent("Kopie.pdf")
  let text = try String(
    contentsOf: ReferenceCase(id: "pdf/baaderbank").file("input/baaderbank-Kauf01"), encoding: .utf8)
  try writeTextPDF(text, to: first)
  try "beschädigtes PDF".write(to: invalid, atomically: true, encoding: .utf8)
  try FileManager.default.copyItem(at: first, to: repeated)
  let context = ImportContext(accountId: "cash", portfolioId: "depot", accountCurrency: "EUR")
  let batch = try PDFImportLoader.load([first, invalid, repeated], context: context)
  try require(
    batch.files.map(\.filename) == ["Kauf.pdf", "Fehler.pdf", "Kopie.pdf"]
      && batch.files[0].preview.transactions.count == 2
      && batch.files[1].preview.errors.count == 1
      && batch.files[2].preview.transactions.count == 2,
    "PDFKit reads multi-page purchase statements and identifies individual invalid files")
  let firstID = batch.files[0].id
  let invalidID = batch.files[1].id
  let repeatedID = batch.files[2].id
  func duplicates(_ preview: ImportPreview) -> Set<String> {
    preview.transactions.count > 2 ? Set(preview.transactions.suffix(2).map(\.id)) : []
  }
  let initial = PDFImportReview(
    batch, including: [firstID, invalidID, repeatedID], findDuplicates: duplicates)
  try require(
    !initial.canImport && initial.count == 2,
    "An error in any selected PDF blocks the import")
  var review = PDFImportReview(batch, including: [firstID, repeatedID], findDuplicates: duplicates)
  try require(
    review.canImport && review.count == 2 && review.selection.preview.securities.count == 1
      && Set(review.selection.transactionFileIds.values) == [firstID, repeatedID],
    "Excluding a file preserves transaction pairs, source files, and the shared security ID")
  let duplicate = review.selection.preview.transactions[2]
  review.setDuplicate(duplicate.id, included: true)
  try require(
    review.count == 4 && review.includedDuplicates.count == 2,
    "Accepting a duplicate enables both sides of the PDF transaction pair")
  review.setDuplicate(duplicate.id, included: false)
  try require(
    review.count == 2 && review.includedDuplicates.isEmpty,
    "Deselecting a duplicate disables both sides of the PDF transaction pair")
  review = PDFImportReview(batch, including: [repeatedID], findDuplicates: duplicates)
  try require(
    review.canImport && review.count == 2 && review.duplicates.isEmpty
      && review.selection.preview.securities.first?.isin == "IE0032895942"
      && review.selection.preview.transactions.allSatisfy { $0.amount == "208.95" },
    "Changing file selection recalculates duplicates and preserves the purchase from the remaining file"
  )
  try require(
    !PDFImportReview(batch, including: [], findDuplicates: duplicates).canImport,
    "Applying an empty PDF selection is blocked")
  let oversized = Result {
    try PDFImportLoader.load(
      Array(repeating: first, count: PDFImportLoader.maxFiles + 1), context: context)
  }
  if case .failure = oversized {
    try require(true, "PDF-Dateilimit blockiert den Lesevorgang")
  } else {
    throw CheckFailure(description: "PDF file limit was ignored")
  }
  let cash = directory.appendingPathComponent("Flatex.pdf")
  try writeTextPDF(try String(contentsOf: ReferenceCase(id: "pdf/fintechgroupbank-cash").file("input/synthetic-cash"), encoding: .utf8), to: cash)
  let cashBatch = try PDFImportLoader.load([cash], context: context)
  let cashPreview = cashBatch.files[0].preview
  try require(cashPreview.errors.isEmpty && cashPreview.transactions.map(\.type) == ["DEPOSIT"]
    && cashPreview.transactions.map(\.amount) == ["100"], "PDFKit extracts the synthetic Flatex EUR cash statement: \(cashPreview.errors)")
}

struct CheckPDFImportReviewScenario: ViewCheckSuite {
  static let name = "imports.pdfimportreview"
  static func run() throws { try checkPDFImportReview() }
}
