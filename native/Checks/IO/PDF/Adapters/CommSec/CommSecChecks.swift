import Foundation
import PortfolioCore
import PortfolioIO

func runCommSecChecks() throws -> Int {
  struct Report: Decodable { let cases: [Sample] }
  struct Sample: Decodable {
    let file: String
    let errors: [String]
    let transactions: [Trade]
  }
  struct Trade: Decodable {
    let type: String
    let date: String
    let currency: String
    let amount: String
    let shares: String
    let note: String?
    let failure: String?
    let isin: String?
    let wkn: String?
    let ticker: String
    let securityName: String
    let securityCurrency: String
    let units: [Unit]
  }
  struct Unit: Decodable {
    let type: String
    let currency: String
    let amount: String
  }

  let root =
    ProcessInfo.processInfo.environment["COMMSEC_REFERENCE_ROOT"]
    .map { URL(fileURLWithPath: $0) }
    ?? CheckPaths.repository.appendingPathComponent("reference/commsec")
  let oracle = try JSONDecoder().decode(
    Report.self, from: Data(contentsOf: root.appendingPathComponent("commsec.pp-0.90.0.json")))
  func fixture(_ name: String) throws -> String {
    String(
      decoding: try Data(contentsOf: root.appendingPathComponent("fixtures/" + name)), as: UTF8.self
    )
  }
  func scaled(_ amount: String, by factor: Decimal) -> String? {
    Decimal(string: amount, locale: Locale(identifier: "en_US_POSIX"))
      .map { NSDecimalNumber(decimal: $0 * factor).stringValue }
  }

  let context = ImportContext(accountId: "a", portfolioId: "p", accountCurrency: "AUD")
  var checks = 0
  for sample in oracle.cases {
    let preview = try parsePDFText(fixture(sample.file), context: context)
    try require(
      sample.errors.isEmpty && sample.transactions.count == 1 && preview.errors.isEmpty
        && preview.source == "Commonwealth Securities Limited" && preview.transactions.count == 2
        && preview.securities.count == 1,
      "CommSec: ein Originalpaar \(sample.file): \(preview.errors)")
    let expected = sample.transactions[0]
    let trade = preview.transactions[0]
    let security = preview.securities[0]
    let cash = preview.transactions[1]
    let date = expected.date.count == 16 ? expected.date + ":00" : expected.date
    try require(
      expected.failure == nil && trade.ownerType == "portfolio" && trade.ownerId == "p"
        && trade.type == expected.type && trade.date == date && trade.currency == expected.currency
        && scaled(trade.amount, by: 100) == expected.amount
        && scaled(trade.shares, by: 100_000_000) == expected.shares && trade.note == expected.note
        && trade.units.count == expected.units.count
        && zip(trade.units, expected.units).allSatisfy {
          $0.type == $1.type && $0.currency == $1.currency
            && scaled($0.amount, by: 100) == $1.amount
            && $0.forexCurrency == nil && $0.forexAmount == nil && $0.exchangeRate == nil
        },
      "CommSec: Originalbetrag, Stückzahl und geordnete GST-/Gebühren-Units \(sample.file)")
    try require(
      security.name == expected.securityName && security.isin == expected.isin
        && security.wkn == expected.wkn && security.ticker == expected.ticker
        && security.currency == expected.securityCurrency && trade.securityId == security.id,
      "CommSec: Originalidentität mit ASX-Symbol \(sample.file)")
    try require(
      cash.ownerType == "account" && cash.ownerId == "a" && cash.date == trade.date
        && cash.amount == trade.amount && cash.currency == trade.currency && cash.shares == "0"
        && cash.units.isEmpty && cash.crossEntryId != nil
        && cash.crossEntryId == trade.crossEntryId,
      "CommSec: passende Gegenbuchung \(sample.file)")
    try require(
      preview.warnings.contains { $0.contains("GST zusätzlich") && $0.contains("Bruttowert") },
      "CommSec: Erklärung zur PP-Behandlung der enthaltenen GST")

    let document = PortfolioDocument(
      securities: preview.securities, accounts: [Account(id: "a", name: "Konto", currency: "AUD")],
      portfolios: [Portfolio(id: "p", name: "Depot", referenceAccountId: "a")],
      transactions: preview.transactions)
    let reread = try parsePortfolioXML(exportPortfolioXML(document))
    let restored = reread.transactions.first { $0.ownerType == "portfolio" }
    try require(
      reread.securities.first?.ticker == expected.ticker && reread.transactions.count == 2
        && restored?.amount == trade.amount && restored?.date == trade.date
        && restored?.units == trade.units,
      "CommSec: XML-Rundlauf \(sample.file)")
    checks += 6
  }

  let buy = try fixture("Kauf01.txt")
  let sell = try fixture("Verkauf01.txt")
  let rejected: [(String, String)] = [
    (buy.replacingOccurrences(of: "1,029.92", with: "1,032.64"), "GST im Netto doppelt berechnet"),
    (
      buy.replacingOccurrences(of: "TOTAL UNITS: 277", with: "TOTAL UNITS: 278"),
      "widersprüchliche Gesamtmenge"
    ),
    (
      buy.replacingOccurrences(of: "TOTAL GST: $2.72", with: "TOTAL GST: $32.72"),
      "GST über Gesamtgebühr"
    ),
    (
      buy.replacingOccurrences(of: "APPLICATION MONEY: $0.00", with: "APPLICATION MONEY: $1.00"),
      "nicht belegte Vorauszahlung"
    ),
    (
      sell.replacingOccurrences(of: "CONSIDERATION (AUD)", with: "CONSIDERATION (USD)"),
      "Fremdwährung"
    ),
    (sell.replacingOccurrences(of: "11/09/2020", with: "08/09/2020"), "Valuta vor dem Handelstag"),
    (
      sell.replacingOccurrences(of: "Commonwealth Securities Limited.", with: "Andere Bank."),
      "fremder Absender"
    ),
  ]
  for (raw, label) in rejected {
    let result = parsePDFText(raw, context: context)
    try require(
      !result.errors.isEmpty && result.transactions.isEmpty && result.securities.isEmpty,
      "CommSec: atomare Ablehnung \(label)")
    checks += 1
  }

  let wrongAccount = parsePDFText(
    buy, context: ImportContext(accountId: "a", portfolioId: "p", accountCurrency: "EUR"))
  try require(
    !wrongAccount.errors.isEmpty && wrongAccount.transactions.isEmpty
      && wrongAccount.securities.isEmpty,
    "CommSec: AUD-Handel braucht ein AUD-Konto")
  return checks + 1
}

struct CommSecCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.commsec"
  static func run() async throws -> Int { try runCommSecChecks() }
}
