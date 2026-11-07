import Foundation
import PortfolioCore
import PortfolioIO

func runAlpacCapitalChecks() throws -> Int {
  struct OriginalReport: Decodable {
    let cases: [OriginalCase]
  }
  struct OriginalCase: Decodable {
    let file: String
    let transactions: [OriginalTrade]
    let errors: [String]
  }
  struct OriginalTrade: Decodable {
    let type: String
    let date: String
    let currency: String
    let amount: String
    let shares: String
    let fees: String
    let taxes: String
    let wkn: String
    let ticker: String
    let securityName: String?
    let securityCurrency: String
    let isin: String?
    let note: String?
    let exDate: String?
    let failure: String?
  }

  let root =
    ProcessInfo.processInfo.environment["ALPACCAPITAL_REFERENCE_ROOT"]
    .map { URL(fileURLWithPath: $0) }
    ?? CheckPaths.repository.appendingPathComponent("reference/alpaccapital")
  let original = try JSONDecoder().decode(
    OriginalReport.self,
    from: Data(contentsOf: root.appendingPathComponent("alpaccapital.pp-0.90.0.json")))
  func input(_ file: String) throws -> String {
    String(
      decoding: try Data(contentsOf: root.appendingPathComponent("fixtures/" + file)), as: UTF8.self
    )
  }
  func scaled(_ value: String, by factor: Decimal) -> String {
    guard let parsed = Decimal(string: value, locale: Locale(identifier: "en_US_POSIX")) else {
      return "ungültig"
    }
    return NSDecimalNumber(decimal: parsed * factor).stringValue
  }

  let context = ImportContext(accountId: "a", portfolioId: "p", accountCurrency: "USD")
  var checks = 0
  for originalCase in original.cases {
    let preview = try parsePDFText(input(originalCase.file), context: context)
    let trades = preview.transactions.filter { $0.ownerType == "portfolio" }
    try require(
      preview.source == "Alpac Capital" && preview.errors.isEmpty && originalCase.errors.isEmpty
        && trades.count == originalCase.transactions.count
        && preview.transactions.count == trades.count * 2
        && preview.securities.count == Set(originalCase.transactions.map(\.wkn)).count,
      "Alpac: Dokument, Buchungspaare und Stammdaten \(originalCase.file)")
    checks += 1
    for (trade, reference) in zip(trades, originalCase.transactions) {
      try require(
        reference.failure == nil && trade.type == reference.type && trade.date == reference.date
          && trade.currency == reference.currency
          && scaled(trade.amount, by: 100) == reference.amount
          && scaled(trade.shares, by: 100_000_000) == reference.shares
          && trade.note == reference.note
          && trade.exDate == reference.exDate,
        "Alpac: Originalbuchung \(originalCase.file) \(reference.date)")
      let security = preview.securities.first { $0.id == trade.securityId }
      try require(
        security?.wkn == reference.wkn && security?.ticker == reference.ticker
          && security?.currency == reference.securityCurrency && security?.isin == reference.isin
          && security?.name == (reference.securityName ?? reference.ticker),
        "Alpac: Wertpapier inklusive CUSIP \(originalCase.file) \(reference.ticker)")
      let units = trade.units
      try require(
        reference.taxes == "0"
          && (reference.fees == "0"
            ? units.isEmpty
            : units.count == 1 && units[0].type == "FEE" && units[0].currency == reference.currency
              && scaled(units[0].amount, by: 100) == reference.fees && units[0].forexAmount == nil
              && units[0].forexCurrency == nil && units[0].exchangeRate == nil),
        "Alpac: Originalgebühr \(originalCase.file) \(reference.date)")
      let paired = preview.transactions.filter {
        $0.crossEntryId == trade.crossEntryId && $0.ownerType == "account"
      }
      try require(
        trade.crossEntryId != nil && paired.count == 1 && paired[0].ownerId == "a"
          && paired[0].amount == trade.amount && paired[0].currency == trade.currency
          && paired[0].date == trade.date && paired[0].shares == "0" && paired[0].units.isEmpty,
        "Alpac: Gegenbuchung \(originalCase.file) \(reference.date)")
      checks += 4
    }

    var document = PortfolioDocument()
    document.accounts = [Account(id: "a", name: "USD", currency: "USD")]
    document.portfolios = [Portfolio(id: "p", name: "Depot", referenceAccountId: "a")]
    document.securities = preview.securities
    document.transactions = preview.transactions
    let restored = try parsePortfolioXML(exportPortfolioXML(document))
    try require(
      restored.securities.map(\.wkn) == preview.securities.map(\.wkn)
        && restored.securities.map(\.ticker) == preview.securities.map(\.ticker)
        && restored.transactions.count == preview.transactions.count
        && restored.transactions.filter { $0.ownerType == "portfolio" }.map(\.amount)
          == trades.map(\.amount),
      "Alpac: XML-Rundlauf mit neunstelligen CUSIPs \(originalCase.file)")
    checks += 1
  }

  let single = try input("Buy01.txt")
  let multiple = try input("Buy02.txt")
  let malformed: [(String, String)] = [
    (single.replacingOccurrences(of: "Alpaca Securities LLC", with: "Other broker"), "Absender"),
    (multiple.replacingOccurrences(of: "-513.94", with: "-514.94"), "Netto"),
    (multiple.replacingOccurrences(of: "USD 100.522000", with: "EUR 100.522000"), "Währung"),
    (multiple.replacingOccurrences(of: "100.526800", with: "200.526800"), "Kurs"),
    (
      multiple.replacingOccurrences(
        of: "Buy/Sell", with: "Abwicklung",
        options: .caseInsensitive), "Tabellenüberschrift"
    ),
    (
      multiple.replacingOccurrences(
        of: "executed agency 922908363", with: "cancelled agency 922908363"),
      "Storno"
    ),
    (
      multiple.replacingOccurrences(
        of: "executed principal 46436E718", with: "executed principal 922908363"),
      "CUSIP-Konflikt"
    ),
    (
      multiple.replacingOccurrences(
        of: "No Fees found.", with: "Fee USD -1.00 Adjustment executed"),
      "separate Gebühr"
    ),
    (multiple.replacingOccurrences(of: "03:45:51 PM", with: "13:45:51 PM"), "Uhrzeit"),
  ]
  for (text, label) in malformed {
    let preview = parsePDFText(text, context: context)
    try require(
      !preview.errors.isEmpty && preview.transactions.isEmpty && preview.securities.isEmpty,
      "Alpac: atomare Ablehnung für \(label)")
    checks += 1
  }
  let wrongAccount = parsePDFText(
    single, context: ImportContext(accountId: "a", portfolioId: "p", accountCurrency: "EUR"))
  try require(
    !wrongAccount.errors.isEmpty && wrongAccount.transactions.isEmpty
      && wrongAccount.securities.isEmpty,
    "Alpac: USD-Buchung braucht USD-Konto")
  checks += 1

  let known = Security(
    id: "known", name: "Angezeigter Name", currency: "USD", wkn: "46436E718", ticker: "SGOV")
  let reused = parsePDFText(
    single,
    context: ImportContext(
      accountId: "a", portfolioId: "p", existingSecurities: [known], accountCurrency: "USD"))
  try require(
    reused.errors.isEmpty && reused.securities.isEmpty && reused.transactions.count == 2
      && reused.transactions.allSatisfy { $0.securityId == known.id },
    "Alpac: Stammdaten anhand der passenden CUSIP wiederverwenden")
  checks += 1
  return checks
}

struct AlpacCapitalCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.alpaccapital"
  static func run() async throws -> Int { try runAlpacCapitalChecks() }
}
