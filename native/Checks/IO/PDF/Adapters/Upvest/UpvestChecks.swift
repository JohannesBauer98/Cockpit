import Foundation
import PortfolioCore
import PortfolioIO

func runUpvestChecks() throws -> Int {
  struct Report: Decodable {
    let cases: [Sample]
  }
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
    let note: String
    let failure: String?
    let isin: String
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
    ProcessInfo.processInfo.environment["UPVEST_REFERENCE_ROOT"]
    .map { URL(fileURLWithPath: $0) }
    ?? CheckPaths.repository.appendingPathComponent("reference/upvest")
  let oracle = try JSONDecoder().decode(
    Report.self, from: Data(contentsOf: root.appendingPathComponent("upvest.pp-0.90.0.json")))
  func fixture(_ name: String) throws -> String {
    String(
      decoding: try Data(contentsOf: root.appendingPathComponent("fixtures/" + name)), as: UTF8.self
    )
  }
  func scale(_ amount: String, by factor: Decimal) -> String? {
    Decimal(string: amount, locale: Locale(identifier: "en_US_POSIX"))
      .map { NSDecimalNumber(decimal: $0 * factor).stringValue }
  }

  let context = ImportContext(accountId: "a", portfolioId: "p", accountCurrency: "EUR")
  var checks = 0
  for sample in oracle.cases {
    let result = try parsePDFText(fixture(sample.file), context: context)
    try require(
      sample.errors.isEmpty && sample.transactions.count == 1
        && result.errors.isEmpty && result.source == "Upvest Securities GmbH"
        && result.transactions.count == 2 && result.securities.count == 1,
      "Upvest: ein Originalpaar \(sample.file): \(result.errors)")
    let expected = sample.transactions[0]
    let security = result.securities[0]
    let trade = result.transactions[0]
    let cash = result.transactions[1]
    try require(
      expected.failure == nil && trade.type == expected.type && trade.date == expected.date
        && trade.currency == expected.currency && scale(trade.amount, by: 100) == expected.amount
        && scale(trade.shares, by: 100_000_000) == expected.shares && trade.note == expected.note
        && trade.ownerType == "portfolio" && trade.ownerId == "p" && trade.securityId == security.id
        && trade.units.count == expected.units.count
        && zip(trade.units, expected.units).allSatisfy {
          $0.type == $1.type && $0.currency == $1.currency && scale($0.amount, by: 100) == $1.amount
            && $0.forexCurrency == nil && $0.forexAmount == nil && $0.exchangeRate == nil
        },
      "Upvest: Originalwerte und geordnete Steuer-Units \(sample.file)")
    try require(
      security.name == expected.securityName && security.isin == expected.isin
        && security.currency == expected.securityCurrency,
      "Upvest: Original-Wertpapier \(sample.file)")
    try require(
      cash.ownerType == "account" && cash.ownerId == "a" && cash.amount == trade.amount
        && cash.currency == trade.currency && cash.date == trade.date && cash.shares == "0"
        && cash.units.isEmpty && cash.securityId == security.id && cash.crossEntryId != nil
        && cash.crossEntryId == trade.crossEntryId,
      "Upvest: passende Gegenbuchung \(sample.file)")
    let document = PortfolioDocument(
      securities: result.securities, accounts: [Account(id: "a", name: "Konto", currency: "EUR")],
      portfolios: [Portfolio(id: "p", name: "Depot", referenceAccountId: "a")],
      transactions: result.transactions)
    let reread = try parsePortfolioXML(exportPortfolioXML(document))
    let rereadTrade = reread.transactions.first { $0.ownerType == "portfolio" }
    try require(
      reread.securities.first?.isin == expected.isin && reread.transactions.count == 2
        && rereadTrade?.units == trade.units && rereadTrade?.note == trade.note
        && rereadTrade?.amount == trade.amount,
      "Upvest: XML-Rundlauf einschließlich Nullsteuern \(sample.file)")
    checks += 5
  }

  let buy = try fixture("Kauf01.txt")
  let sell = try fixture("Verkauf01.txt")
  let rejected: [(String, String)] = [
    (
      buy.replacingOccurrences(of: "Wir haben für Sie gekauft", with: "Wir haben für Sie verkauft"),
      "widersprüchliche Handelsrichtung"
    ),
    (sell.replacingOccurrences(of: "386,04 EUR", with: "386,03 EUR"), "falscher Nettobetrag"),
    (sell.replacingOccurrences(of: "0,01 EUR", with: "0,01 USD"), "Fremdwährungsteuer"),
    (
      sell.replacingOccurrences(
        of: "Kirchensteuer: 0,00 EUR",
        with: "Kirchensteuer: 0,00 EUR\nServicegebühr: 0,00 EUR"), "unbekannte Kostenzeile"
    ),
    (sell.replacingOccurrences(of: "15:05:46", with: "25:05:46"), "ungültige Handelszeit"),
    (
      sell.replacingOccurrences(of: "04.02.2026 386,04 EUR", with: "01.02.2026 386,04 EUR"),
      "Valuta vor Handelstag"
    ),
    (
      buy.replacingOccurrences(of: "Upvest Securities GmbH", with: "Andere Bank GmbH"),
      "fremder Aussteller"
    ),
  ]
  for (raw, label) in rejected {
    let result = parsePDFText(raw, context: context)
    try require(
      !result.errors.isEmpty && result.transactions.isEmpty && result.securities.isEmpty,
      "Upvest: atomare Ablehnung \(label)")
    checks += 1
  }

  let known = Security(id: "known", name: "Eigener Name", currency: "EUR", isin: "LU0290358497")
  let reuse = parsePDFText(
    buy,
    context: ImportContext(
      accountId: "a", portfolioId: "p", existingSecurities: [known], accountCurrency: "EUR"))
  try require(
    reuse.errors.isEmpty && reuse.securities.isEmpty && reuse.transactions.count == 2
      && reuse.transactions.allSatisfy { $0.securityId == known.id },
    "Upvest: vorhandene ISIN wiederverwenden")
  return checks + 1
}

struct UpvestCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.upvest"
  static func run() async throws -> Int { try runUpvestChecks() }
}
