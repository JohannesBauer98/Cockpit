import Foundation
import PortfolioCore
import PortfolioIO

func runFidelityInternationalChecks() throws -> Int {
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
    let note: String
    let failure: String?
    let isin: String?
    let wkn: String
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
    ProcessInfo.processInfo.environment["FIDELITYINTERNATIONAL_REFERENCE_ROOT"]
    .map { URL(fileURLWithPath: $0) }
    ?? CheckPaths.repository.appendingPathComponent("reference/fidelityinternational")
  let oracle = try JSONDecoder().decode(
    Report.self,
    from: Data(contentsOf: root.appendingPathComponent("fidelityinternational.pp-0.90.0.json")))
  func fixture(_ name: String) throws -> String {
    String(
      decoding: try Data(contentsOf: root.appendingPathComponent("fixtures/" + name)), as: UTF8.self
    )
  }
  func scaled(_ amount: String, by factor: Decimal) -> String? {
    Decimal(string: amount, locale: Locale(identifier: "en_US_POSIX"))
      .map { NSDecimalNumber(decimal: $0 * factor).stringValue }
  }

  let context = ImportContext(accountId: "a", portfolioId: "p", accountCurrency: "USD")
  var checks = 0
  for sample in oracle.cases {
    let preview = try parsePDFText(fixture(sample.file), context: context)
    let trades = preview.transactions.filter { $0.ownerType == "portfolio" }
    try require(
      sample.errors.isEmpty && preview.errors.isEmpty
        && preview.source == "Fidelity International Ltd."
        && trades.count == sample.transactions.count
        && preview.transactions.count == trades.count * 2
        && preview.securities.count == Set(sample.transactions.map(\.wkn)).count,
      "Fidelity: Originalpaare und eindeutige Wertpapiere \(sample.file): \(preview.errors)")
    checks += 1
    for (trade, expected) in zip(trades, sample.transactions) {
      let date = expected.date.count == 16 ? expected.date + ":00" : expected.date
      try require(
        expected.failure == nil && trade.type == expected.type && trade.date == date
          && trade.currency == expected.currency && scaled(trade.amount, by: 100) == expected.amount
          && scaled(trade.shares, by: 100_000_000) == expected.shares && trade.note == expected.note
          && trade.units.count == expected.units.count
          && zip(trade.units, expected.units).allSatisfy {
            $0.type == $1.type && $0.currency == $1.currency
              && scaled($0.amount, by: 100) == $1.amount
              && $0.forexCurrency == nil && $0.forexAmount == nil && $0.exchangeRate == nil
          },
        "Fidelity: Originalbetrag, Stückzahl, Notiz und Gebühren \(sample.file) \(expected.ticker)")
      let security = preview.securities.first { $0.id == trade.securityId }
      try require(
        security?.name == expected.securityName && security?.isin == expected.isin
          && security?.wkn == expected.wkn && security?.ticker == expected.ticker
          && security?.currency == expected.securityCurrency,
        "Fidelity: Originalidentität mit CUSIP \(sample.file) \(expected.ticker)")
      let cash = preview.transactions.filter {
        $0.crossEntryId == trade.crossEntryId && $0.ownerType == "account"
      }
      try require(
        trade.crossEntryId != nil && cash.count == 1 && cash[0].ownerId == "a"
          && cash[0].currency == trade.currency && cash[0].amount == trade.amount
          && cash[0].date == trade.date && cash[0].shares == "0" && cash[0].units.isEmpty,
        "Fidelity: passende Gegenbuchung \(sample.file) \(expected.ticker)")
      checks += 3
    }

    let document = PortfolioDocument(
      securities: preview.securities, accounts: [Account(id: "a", name: "Konto", currency: "USD")],
      portfolios: [Portfolio(id: "p", name: "Depot", referenceAccountId: "a")],
      transactions: preview.transactions)
    let reread = try parsePortfolioXML(exportPortfolioXML(document))
    let restoredTrades = reread.transactions.filter { $0.ownerType == "portfolio" }
    try require(
      reread.securities.map(\.wkn) == preview.securities.map(\.wkn)
        && reread.securities.map(\.ticker) == preview.securities.map(\.ticker)
        && reread.transactions.count == preview.transactions.count
        && restoredTrades.count == trades.count
        && zip(restoredTrades, trades).allSatisfy {
          $0.amount == $1.amount && $0.note == $1.note && $0.units == $1.units
        }, "Fidelity: XML-Rundlauf \(sample.file)")
    checks += 1
  }

  let sales = try fixture("TradeConfirmation02.txt")
  let plan = try fixture("SecuritySale01.txt")
  let rejected: [(String, String)] = [
    (sales.replacingOccurrences(of: "7,935.20", with: "7,935.19"), "widersprüchlicher Nettobetrag"),
    (
      sales.replacingOccurrences(of: "113004105 12345-I8ZZZ", with: "12345A789 12345-I8ZZZ"),
      "widersprüchliche CUSIP"
    ),
    (sales.replacingOccurrences(of: "NTR\n", with: "nicht-lesbar\n"), "fehlendes Wertpapiersymbol"),
    (
      plan.replacingOccurrences(of: "DEC/12/2023", with: "DEC/13/2023"),
      "widersprüchliches Handelsdatum"
    ),
    (
      plan.replacingOccurrences(of: "Sale Proceeds     $", with: "Sale Proceeds     €"),
      "Fremdwährungsbeleg"
    ),
    (
      sales.replacingOccurrences(of: "FIDELITY BROKERAGE SERVICES LLC", with: "ANDERE BANK"),
      "fremder Absender"
    ),
  ]
  for (raw, label) in rejected {
    let result = parsePDFText(raw, context: context)
    try require(
      !result.errors.isEmpty && result.transactions.isEmpty && result.securities.isEmpty,
      "Fidelity: atomare Ablehnung \(label)")
    checks += 1
  }

  let known = Security(
    id: "known", name: "Eigener Name", currency: "USD", wkn: "11135F101", ticker: "AAPL")
  let reuse = parsePDFText(
    plan,
    context: ImportContext(
      accountId: "a", portfolioId: "p", existingSecurities: [known], accountCurrency: "USD"))
  try require(
    reuse.errors.isEmpty && reuse.securities.isEmpty && reuse.transactions.count == 2
      && reuse.transactions.allSatisfy { $0.securityId == known.id },
    "Fidelity: vorhandene CUSIP wiederverwenden")
  return checks + 1
}

struct FidelityInternationalCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.fidelityinternational"
  static func run() async throws -> Int { try runFidelityInternationalChecks() }
}
