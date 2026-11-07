import Foundation
import PortfolioCore
import PortfolioIO

func runFirstradeChecks() throws -> Int {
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
    ProcessInfo.processInfo.environment["FIRSTRADE_REFERENCE_ROOT"]
    .map { URL(fileURLWithPath: $0) }
    ?? CheckPaths.repository.appendingPathComponent("reference/firstradesecuritiesinc")
  let oracle = try JSONDecoder().decode(
    Report.self,
    from: Data(contentsOf: root.appendingPathComponent("firstradesecuritiesinc.pp-0.90.0.json")))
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
    try require(
      sample.errors.isEmpty && sample.transactions.count == 1 && preview.errors.isEmpty
        && preview.source == "Firstrade Securities Inc." && preview.transactions.count == 2
        && preview.securities.count == 1,
      "Firstrade: ein Originalpaar \(sample.file): \(preview.errors)")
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
      "Firstrade: Originalbetrag, Valuta, Stückzahl und geordnete Gebühren \(sample.file)")
    try require(
      security.name == expected.securityName && security.isin == expected.isin
        && security.wkn == expected.wkn && security.ticker == expected.ticker
        && security.currency == expected.securityCurrency && trade.securityId == security.id,
      "Firstrade: Originalkennung und Symbol \(sample.file)")
    try require(
      cash.ownerType == "account" && cash.ownerId == "a" && cash.date == trade.date
        && cash.amount == trade.amount && cash.currency == trade.currency && cash.shares == "0"
        && cash.units.isEmpty && cash.crossEntryId != nil
        && cash.crossEntryId == trade.crossEntryId,
      "Firstrade: passende Gegenbuchung \(sample.file)")

    let document = PortfolioDocument(
      securities: preview.securities, accounts: [Account(id: "a", name: "Konto", currency: "USD")],
      portfolios: [Portfolio(id: "p", name: "Depot", referenceAccountId: "a")],
      transactions: preview.transactions)
    let reread = try parsePortfolioXML(exportPortfolioXML(document))
    let restored = reread.transactions.first { $0.ownerType == "portfolio" }
    try require(
      reread.securities.first?.wkn == expected.wkn
        && reread.securities.first?.ticker == expected.ticker
        && reread.transactions.count == 2 && restored?.amount == trade.amount
        && restored?.date == trade.date && restored?.units == trade.units,
      "Firstrade: XML-Rundlauf \(sample.file)")
    checks += 5
  }

  let buy = try fixture("Buy01.txt")
  let sale = try fixture("Sale01.txt")
  let option = try fixture("Sale02.txt")
  let rejected: [(String, String)] = [
    (sale.replacingOccurrences(of: "1,156.02", with: "1,156.01"), "widersprüchlicher Nettobetrag"),
    (
      sale.replacingOccurrences(of: "UNSOLICITED FEES $0.01", with: "UNKNOWN FEE $0.01"),
      "unbekannte Gebühr"
    ),
    (
      buy.replacingOccurrences(of: "5 $74.33000", with: "25 $74.33000"),
      "mehrstellige Menge außerhalb des belegten Layouts"
    ),
    (
      option.replacingOccurrences(of: "11/26/21", with: "11/20/21"), "Optionsverfall vor Handelstag"
    ),
    (sale.replacingOccurrences(of: "11/24/21", with: "11/21/21"), "Valuta vor Handelstag"),
    (sale.replacingOccurrences(of: "PRINCIPAL $", with: "PRINCIPAL €"), "Fremdwährungsbeleg"),
    (sale.replacingOccurrences(of: "FIRSTRADE HOUSE", with: "ANDERE BANK"), "fremder Absender"),
  ]
  for (raw, label) in rejected {
    let result = parsePDFText(raw, context: context)
    try require(
      !result.errors.isEmpty && result.transactions.isEmpty && result.securities.isEmpty,
      "Firstrade: atomare Ablehnung \(label)")
    checks += 1
  }

  let stock = Security(
    id: "stock", name: "PayPal-Aktie", currency: "USD", wkn: "70450Y103", ticker: "PYPL")
  let separated = parsePDFText(
    option,
    context: ImportContext(
      accountId: "a", portfolioId: "p", existingSecurities: [stock], accountCurrency: "USD"))
  try require(
    separated.errors.isEmpty && separated.securities.count == 1
      && separated.securities.first?.wkn == "8SFXJX7"
      && separated.transactions.allSatisfy { $0.securityId != stock.id },
    "Firstrade: Option wird anhand der Kontraktkennung von der Aktie getrennt")
  let wrongAccount = parsePDFText(
    buy, context: ImportContext(accountId: "a", portfolioId: "p", accountCurrency: "EUR"))
  try require(
    !wrongAccount.errors.isEmpty && wrongAccount.transactions.isEmpty
      && wrongAccount.securities.isEmpty,
    "Firstrade: USD-Handel braucht USD-Konto")
  return checks + 2
}

struct FirstradeCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.firstrade"
  static func run() async throws -> Int { try runFirstradeChecks() }
}
