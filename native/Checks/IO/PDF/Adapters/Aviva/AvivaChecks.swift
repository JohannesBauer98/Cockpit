import Foundation
import PortfolioCore
import PortfolioIO

func runAvivaChecks() throws -> Int {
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
    let ticker: String?
    let securityName: String
    let securityCurrency: String
    let fees: String
    let taxes: String
  }

  let root =
    ProcessInfo.processInfo.environment["AVIVA_REFERENCE_ROOT"]
    .map { URL(fileURLWithPath: $0) }
    ?? CheckPaths.repository.appendingPathComponent("reference/avivaplc")
  let oracle = try JSONDecoder().decode(
    Report.self, from: Data(contentsOf: root.appendingPathComponent("avivaplc.pp-0.90.0.json")))
  func fixture(_ name: String) throws -> String {
    String(
      decoding: try Data(contentsOf: root.appendingPathComponent("fixtures/" + name)), as: UTF8.self
    )
  }
  func scaled(_ amount: String, by factor: Decimal) -> String? {
    Decimal(string: amount, locale: Locale(identifier: "en_US_POSIX"))
      .map { NSDecimalNumber(decimal: $0 * factor).stringValue }
  }

  let context = ImportContext(accountId: "a", portfolioId: "p", accountCurrency: "GBP")
  var checks = 0
  for sample in oracle.cases {
    let preview = try parsePDFText(fixture(sample.file), context: context)
    let trades = preview.transactions.filter { $0.ownerType == "portfolio" }
    try require(
      sample.errors.isEmpty && preview.errors.isEmpty
        && preview.source == "Aviva Pension Trustees UK Limited"
        && trades.count == sample.transactions.count
        && preview.transactions.count == trades.count * 2
        && preview.securities.count == Set(sample.transactions.map(\.securityName)).count,
      "Aviva: Originalpaare und Wertpapiere \(sample.file): \(preview.errors)")
    checks += 1
    for (trade, expected) in zip(trades, sample.transactions) {
      let date = expected.date.count == 16 ? expected.date + ":00" : expected.date
      try require(
        expected.failure == nil && trade.type == expected.type && trade.date == date
          && trade.currency == expected.currency && scaled(trade.amount, by: 100) == expected.amount
          && scaled(trade.shares, by: 100_000_000) == expected.shares && trade.note == expected.note
          && expected.fees == "0" && expected.taxes == "0" && trade.units.isEmpty,
        "Aviva: Originalbetrag, Stückzahl und Referenz \(sample.file) \(expected.securityName)")
      let security = preview.securities.first { $0.id == trade.securityId }
      try require(
        security?.name == expected.securityName && security?.isin == expected.isin
          && security?.wkn == expected.wkn && security?.ticker == expected.ticker
          && security?.currency == expected.securityCurrency,
        "Aviva: Originalidentität mit SEDOL \(sample.file) \(expected.securityName)")
      let cash = preview.transactions.filter {
        $0.crossEntryId == trade.crossEntryId && $0.ownerType == "account"
      }
      try require(
        trade.crossEntryId != nil && cash.count == 1 && cash[0].ownerId == "a"
          && cash[0].currency == trade.currency && cash[0].amount == trade.amount
          && cash[0].date == trade.date && cash[0].shares == "0" && cash[0].units.isEmpty,
        "Aviva: passende Gegenbuchung \(sample.file) \(expected.securityName)")
      checks += 3
    }

    let document = PortfolioDocument(
      securities: preview.securities, accounts: [Account(id: "a", name: "Konto", currency: "GBP")],
      portfolios: [Portfolio(id: "p", name: "Depot", referenceAccountId: "a")],
      transactions: preview.transactions)
    let reread = try parsePortfolioXML(exportPortfolioXML(document))
    let restoredTrades = reread.transactions.filter { $0.ownerType == "portfolio" }
    try require(
      reread.securities.map(\.wkn) == preview.securities.map(\.wkn)
        && reread.securities.map(\.ticker) == preview.securities.map(\.ticker)
        && reread.transactions.count == preview.transactions.count
        && zip(restoredTrades, trades).allSatisfy {
          $0.amount == $1.amount && $0.note == $1.note && $0.date == $1.date
        }, "Aviva: XML-Rundlauf \(sample.file)")
    checks += 1
  }

  let mixed = try fixture("Verkauf02.txt")
  let single = try fixture("Kauf01.txt")
  let rejected: [(String, String)] = [
    (
      mixed.replacingOccurrences(of: "Consideration £5.06", with: "Consideration $5.06"),
      "abweichende Währung"
    ),
    (
      mixed.replacingOccurrences(of: "SEDOL: B5B71Q7", with: "SEDOL: BMJJJF9"),
      "widersprüchliche SEDOL"
    ),
    (
      mixed.replacingOccurrences(
        of: "Consideration £5.06", with: "Consideration £5.06\nFee: £0.01"), "unbekannte Gebühr"
    ),
    (single.replacingOccurrences(of: "06/11/2023", with: "01/11/2023"), "Valuta vor Handelstag"),
    (
      single.replacingOccurrences(of: "Citicode: FPD4.LN", with: "anderes Format"),
      "unvollständige Kennung"
    ),
    (
      single.replacingOccurrences(of: "Aviva Pension Trustees UK Limited", with: "Andere Bank"),
      "fremder Absender"
    ),
  ]
  for (raw, label) in rejected {
    let result = parsePDFText(raw, context: context)
    try require(
      !result.errors.isEmpty && result.transactions.isEmpty && result.securities.isEmpty,
      "Aviva: atomare Ablehnung \(label)")
    checks += 1
  }
  let known = Security(id: "known", name: "Eigener Name", currency: "GBP", isin: "GB00B5B74S01")
  let reuse = parsePDFText(
    single,
    context: ImportContext(
      accountId: "a", portfolioId: "p", existingSecurities: [known], accountCurrency: "GBP"))
  try require(
    reuse.errors.isEmpty && reuse.securities.isEmpty && reuse.transactions.count == 2
      && reuse.transactions.allSatisfy { $0.securityId == known.id },
    "Aviva: vorhandene ISIN wiederverwenden")
  return checks + 1
}

struct AvivaCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.aviva"
  static func run() async throws -> Int { try runAvivaChecks() }
}
