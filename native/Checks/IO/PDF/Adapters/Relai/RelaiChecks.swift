import Foundation
import PortfolioCore
import PortfolioIO

func runRelaiChecks() throws -> Int {
  struct Report: Decodable {
    let cases: [Sample]
  }
  struct Sample: Decodable {
    let file: String
    let errors: [String]
    let skippedItems: [String]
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
    let ticker: String
    let feed: String
    let coinID: String
    let isin: String?
    let wkn: String?
    let securityName: String
    let securityCurrency: String
    let units: [Unit]
  }
  struct Unit: Decodable {
    let type: String
    let currency: String
    let amount: String
    let forexCurrency: String?
    let forexAmount: String?
    let exchangeRate: String?
  }

  let root =
    ProcessInfo.processInfo.environment["RELAI_REFERENCE_ROOT"]
    .map { URL(fileURLWithPath: $0) }
    ?? CheckPaths.repository.appendingPathComponent("reference/relai")
  let oracle = try JSONDecoder().decode(
    Report.self, from: Data(contentsOf: root.appendingPathComponent("relai.pp-0.90.0.json")))
  func fixture(_ name: String) throws -> String {
    String(
      decoding: try Data(contentsOf: root.appendingPathComponent("fixtures/" + name)), as: UTF8.self
    )
  }
  func scaled(_ amount: String, by factor: Decimal) -> String? {
    Decimal(string: amount, locale: Locale(identifier: "en_US_POSIX"))
      .map { NSDecimalNumber(decimal: $0 * factor).stringValue }
  }

  var checks = 0
  for sample in oracle.cases {
    try require(
      sample.errors.isEmpty && sample.skippedItems.isEmpty && sample.transactions.count == 1,
      "Relai: ein erfolgreiches Originalpaar \(sample.file)")
    let expected = sample.transactions[0]
    let context = ImportContext(
      accountId: "a", portfolioId: "p", accountCurrency: expected.currency)
    let result = try parsePDFText(fixture(sample.file), context: context)
    try require(
      result.errors.isEmpty && result.source == "Relai AG" && result.transactions.count == 2
        && result.securities.count == 1, "Relai: ein Kaufpaar \(sample.file): \(result.errors)")
    let security = result.securities[0]
    let trade = result.transactions[0]
    let cash = result.transactions[1]
    try require(
      expected.failure == nil && trade.ownerType == "portfolio" && trade.ownerId == "p"
        && trade.type == expected.type && trade.date == expected.date
        && trade.currency == expected.currency
        && scaled(trade.amount, by: 100) == expected.amount
        && scaled(trade.shares, by: 100_000_000) == expected.shares && trade.note == expected.note
        && trade.units.count == expected.units.count
        && zip(trade.units, expected.units).allSatisfy {
          $0.type == $1.type && $0.currency == $1.currency
            && scaled($0.amount, by: 100) == $1.amount
            && $0.forexCurrency == $1.forexCurrency && $0.forexAmount == $1.forexAmount
            && $0.exchangeRate == $1.exchangeRate
        }, "Relai: Originalbetrag, Stückzahl und Gebühren \(sample.file)")
    try require(
      security.name == expected.securityName && security.ticker == expected.ticker
        && security.currency == expected.securityCurrency && security.isin == expected.isin
        && security.wkn == expected.wkn && security.feed == expected.feed
        && security.feedProperties?["COINGECKOCOINID"] == expected.coinID,
      "Relai: Originalmetadaten für Bitcoin \(sample.file)")
    try require(
      cash.ownerType == "account" && cash.ownerId == "a" && cash.amount == trade.amount
        && cash.currency == trade.currency && cash.date == trade.date && cash.shares == "0"
        && cash.units.isEmpty && cash.securityId == security.id && trade.securityId == security.id
        && cash.crossEntryId != nil && cash.crossEntryId == trade.crossEntryId,
      "Relai: vollständiges Buchungspaar \(sample.file)")
    let document = PortfolioDocument(
      securities: result.securities,
      accounts: [Account(id: "a", name: "Konto", currency: expected.currency)],
      portfolios: [Portfolio(id: "p", name: "Depot", referenceAccountId: "a")],
      transactions: result.transactions)
    let reread = try parsePortfolioXML(exportPortfolioXML(document))
    try require(
      reread.securities.first?.feedProperties == security.feedProperties
        && reread.transactions.count == 2
        && reread.transactions.first(where: { $0.ownerType == "portfolio" })?.units == trade.units,
      "Relai: XML-Rundlauf \(sample.file)")
    checks += 6
  }

  let input = try fixture("Buy01.txt")
  let context = ImportContext(accountId: "a", portfolioId: "p", accountCurrency: "CHF")
  let sellRow =
    "18.10.2025 20:09:05 Sell 0.00116054 85 374.42 CHF 99.10 CHF 0.90 CHF Relai Switzerland"
  let malformed: [(String, String)] = [
    (input.replacingOccurrences(of: "Page 1 of 1", with: sellRow), "gemischter Kauf und Verkauf"),
    (input.replacingOccurrences(of: "0.90 CHF", with: "0.90 USD"), "abweichende Gebührenwährung"),
    (
      input.replacingOccurrences(of: "0.00116054 85", with: "0.001160549 85"),
      "Stückzahl außerhalb PP-Auflösung"
    ),
    (input.replacingOccurrences(of: "20:09:05 Buy", with: "25:09:05 Buy"), "ungültige Uhrzeit"),
  ]
  for (raw, label) in malformed {
    let preview = parsePDFText(raw, context: context)
    try require(
      !preview.errors.isEmpty && preview.transactions.isEmpty && preview.securities.isEmpty,
      "Relai: atomare Ablehnung \(label)")
    checks += 1
  }
  let wrongAccount = parsePDFText(
    input, context: ImportContext(accountId: "a", portfolioId: "p", accountCurrency: "EUR"))
  try require(
    !wrongAccount.errors.isEmpty && wrongAccount.transactions.isEmpty
      && wrongAccount.securities.isEmpty,
    "Relai: CHF-Kauf braucht CHF-Konto")
  let known = Security(id: "known", name: "Bitcoin CHF", currency: "CHF", ticker: "BTC")
  let reused = parsePDFText(
    input,
    context: ImportContext(
      accountId: "a", portfolioId: "p", existingSecurities: [known], accountCurrency: "CHF"))
  try require(
    reused.errors.isEmpty && reused.securities.isEmpty && reused.transactions.count == 2
      && reused.transactions.allSatisfy { $0.securityId == known.id },
    "Relai: vorhandenes eindeutiges Bitcoin-Wertpapier wiederverwenden")
  return checks + 2
}

struct RelaiCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.relai"
  static func run() async throws -> Int { try runRelaiChecks() }
}
