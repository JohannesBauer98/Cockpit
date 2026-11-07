import ReferenceCases
@testable import VermoegenApp
import Foundation
import PortfolioCore
import PortfolioIO

@MainActor func runPDFImportDetailChecks() throws -> Int {
  var count = 0
  func expect(_ condition: @autoclosure () -> Bool, _ message: String) throws {
    guard condition() else { throw CheckFailure(description: message) }
    count += 1
  }

  func readFixture(_ name: String) throws -> String {
    try String(
      contentsOf: ReferenceCase.resolve("reference/importers/traderepublic-" + name + ".txt"), encoding: .utf8)
  }
  let sale = try readFixture("Verkauf01")
  let dividend = try readFixture("Dividende02")
  let batch = parsePDFBatch(
    [
      .init(id: "sale", filename: "Verkauf.pdf", text: sale),
      .init(id: "sale-copy", filename: "Verkauf-Kopie.pdf", text: sale),
      .init(id: "dividend", filename: "Dividende.pdf", text: dividend),
    ],
    context: ImportContext(accountId: "same-id", portfolioId: "same-id", accountCurrency: "EUR"))
  var review = PDFImportReview(
    batch, including: ["sale", "sale-copy", "dividend"]
  ) { _ in Set(batch.files[1].preview.transactions.map(\.id)) }
  let rows = review.selection.preview.transactions
  try expect(
    review.canImport && rows.count == 5 && review.count == 3,
    "The original sale and dividend statements yield five rows, with two duplicates deselected."
  )

  guard
    let account = batch.files[0].preview.transactions.first(where: { $0.ownerType == "account" }),
    let cash = review.bookingDetail(for: account.id), let trade = cash.trade,
    let depot = review.bookingDetail(for: trade.id),
    let income = review.bookingDetail(for: rows.first(where: { $0.type == "DIVIDENDS" })?.id)
  else {
    throw CheckFailure(description: "The verified PDF preview is missing transaction details.")
  }

  try expect(
    cash.transaction == account && cash.counterparts == [trade] && depot.counterparts == [account]
      && depot.trade == nil && account.amount == "1792.29" && trade.shares == "80",
    "Both sale legs show the original values. The account leg takes its quantity from the portfolio leg.")
  try expect(
    depot.transaction.units == trade.units && account.units.isEmpty
      && trade.units.filter { $0.type == "TAX" }.map(\.amount).sorted() == ["1.68", "30.63"]
      && trade.units.filter { $0.type == "FEE" }.map(\.amount) == ["1"]
      && trade.units.count == 3,
    "Details preserve separate original units and use the recorded gross amount.")
  let labels = BookingImportLabels(
    PortfolioDocument(
      accounts: [Account(id: account.ownerId, name: "Verrechnung", currency: "EUR")],
      portfolios: [Portfolio(id: trade.ownerId, name: "Anlagen")]),
    newSecurities: review.selection.preview.securities)
  try expect(
    labels.owner(cash.transaction) == "Konto · Verrechnung · EUR"
      && labels.owner(trade) == "Depot · Anlagen"
      && review.sourceFilenames(for: trade.id, files: batch.files) == ["Verkauf.pdf"],
    "Targets and the source file remain distinguishable when different types share an ID.")

  let gross = income.transaction.units.first(where: { $0.type == "GROSS_VALUE" })
  try expect(
    income.counterparts.isEmpty && income.transaction.shares == "10"
      && gross?.amount == "4.16" && gross?.forexAmount == "4.6" && gross?.forexCurrency == "USD"
      && gross.flatMap(PDFImportBookingDetail.exchangeRateLabel) == "1 USD = 0,904159132 EUR",
    "Foreign gross and exchange rate direction come from the original dividend statement.")
  try expect(
    income.transaction.units.filter { $0.type == "TAX" }.map(\.amount) == ["0.62", "0.42", "0.02"]
      && income.transaction.units.filter { $0.type == "TAX" }.first?.forexAmount == "0.69",
    "Withholding tax remains separate and shows its original foreign amount.")

  review.setDuplicate(account.id, included: true)
  try expect(
    review.count == 3 && review.bookingDetail(for: account.id)?.trade == trade,
    "Inspecting a transaction or attempting an invalid duplicate edit leaves the batch unchanged.")
  let reduced = PDFImportReview(batch, including: ["sale-copy", "dividend"]) { _ in [] }
  try expect(
    reduced.bookingDetail(for: account.id) == nil
      && reduced.bookingDetail(for: income.transaction.id)?.transaction == income.transaction,
    "Excluding a file restricts details to the current preview.")

  let preciseRate = TransactionUnit(
    type: "GROSS_VALUE", amount: "9.12", currency: "EUR",
    forexAmount: "10", forexCurrency: "USD", exchangeRate: "0.912345678901")
  try expect(
    PDFImportBookingDetail.exchangeRateLabel(preciseRate) == "1 USD = 0,912345678901 EUR"
      && PDFImportBookingDetail.exchangeRateLabel(
        TransactionUnit(
          type: "FEE", amount: "1", currency: "EUR")) == nil,
    "The display preserves twelve documented decimal places and leaves a missing rate blank.")
  return count
}

struct PDFImportDetailChecksScenario: ViewCheckSuite {
  static let name = "session.pdfimportdetailchecks"
  static func run() throws { count += try runPDFImportDetailChecks() }
}
