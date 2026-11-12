import ReferenceCases
import Foundation
import PortfolioCore
import PortfolioIO

func runCryptoStatementPDFChecks() throws -> Int {
  struct Report: Decodable {
    let bank: String
    let cases: [Sample]
  }
  struct Sample: Decodable {
    let file: String
    let transactions: [Row]
    let errors: [String]
  }
  struct Row: Decodable {
    let date, type, amount, currency, shares: String
    let note, failure, isin, ticker, securityName, securityCurrency: String?
    let units: [Unit]
  }
  struct Unit: Decodable {
    let type, currency, amount: String
  }
  func scaled(_ text: String, _ scale: Decimal) -> String? {
    Decimal(string: text, locale: Locale(identifier: "en_US_POSIX")).map {
      NSDecimalNumber(decimal: $0 * scale).stringValue
    }
  }

  let root = ReferenceCase(id: "pdf/crypto-statements").directory
  let accounts = [Account(id: "a", name: "Testkonto", currency: "EUR")]
  let portfolios = [Portfolio(id: "p", name: "Testdepot", referenceAccountId: "a")]
  let context = ImportContext(accountId: "a", portfolioId: "p", accountCurrency: "EUR")
  let data = try Data(contentsOf: root.appendingPathComponent("original.pp-0.90.0.json"))
  let reports = try JSONDecoder().decode([Report].self, from: data)
  try require(
    Dictionary(uniqueKeysWithValues: reports.map { ($0.bank, $0.cases.count) })
      == ["bison": 7, "bsdex": 5], "BISON und BSDEX Originalkorpus vollständig")
  var checks = 1
  for report in reports {
    for sample in report.cases {
      let label = "\(report.bank)/\(sample.file)"
      let raw = String(
        decoding: try Data(contentsOf: root.appendingPathComponent(label)), as: UTF8.self)
      let preview = parsePDFText(raw, context: context)
      let entries = preview.transactions.filter {
        $0.crossEntryId == nil || $0.ownerType == "portfolio"
      }
      try require(
        sample.errors.isEmpty && preview.errors.isEmpty && !entries.isEmpty
          && entries.count == sample.transactions.count, "\(label): \(preview.errors)")
      checks += 1
      for (entry, original) in zip(entries, sample.transactions) {
        let date = original.date.count == 16 ? original.date + ":00" : original.date
        let security = preview.securities.first { $0.id == entry.securityId }
        let units = zip(entry.units, original.units).allSatisfy { actual, expected in
          actual.type == expected.type && actual.currency == expected.currency
            && scaled(actual.amount, 100) == expected.amount
        }
        try require(
          original.failure == nil && entry.date == date && entry.type == original.type
            && entry.currency == original.currency && scaled(entry.amount, 100) == original.amount
            && scaled(entry.shares, 100_000_000) == original.shares && entry.note == original.note
            && security?.isin == original.isin && security?.ticker == original.ticker
            && security?.name == original.securityName
            && security?.currency == original.securityCurrency
            && entry.units.count == original.units.count && units,
          "\(label) \(entry.type) Originalbuchung")
        if let ticker = original.ticker {
          let identifiers = ["BTC": "bitcoin", "ETH": "ethereum", "XRP": "ripple"]
          try require(
            security?.feed == "COINGECKO"
              && security?.feedProperties?["COINGECKOCOINID"] == identifiers[ticker],
            "\(label) Krypto-Kursquelle")
          checks += 1
        }
        if let crossEntryId = entry.crossEntryId {
          let payment = preview.transactions.first {
            $0.crossEntryId == crossEntryId && $0.ownerType == "account"
          }
          try require(
            payment?.amount == entry.amount && payment?.ownerId == "a", "\(label) Gegenbuchung")
          checks += 1
        }
        checks += 1
      }
      var document = PortfolioDocument()
      document.accounts = accounts
      document.portfolios = portfolios
      document.transactions = preview.transactions
      document.securities = preview.securities
      let restored = try parsePortfolioXML(exportPortfolioXML(document))
      try require(
        restored.transactions.count == document.transactions.count, "\(label) XML-Rundlauf")
      checks += 1
    }
  }

  let bs = try String(
    contentsOf: root.appendingPathComponent("bsdex/Transaktionshistorie03.txt"), encoding: .utf8)
  let badID = bs.replacingOccurrences(of: "f04544597f50", with: "f04544597f5")
  let rejected = parsePDFText(badID, context: context)
  try require(
    !rejected.errors.isEmpty && rejected.transactions.isEmpty && rejected.securities.isEmpty,
    "BSDEX ohne vollständige Transaktionskennung atomar geschützt")
  let bison = try String(
    contentsOf: root.appendingPathComponent("bison/InfoReport03.txt"), encoding: .utf8)
  let badCurrency = bison.replacingOccurrences(
    of: "19:45 15.709,27 €/BTC", with: "19:45 15.709,27 €/ETH")
  let badTrade = parsePDFText(badCurrency, context: context)
  try require(
    !badTrade.errors.isEmpty && badTrade.transactions.isEmpty && badTrade.securities.isEmpty,
    "BISON mit widersprüchlicher Krypto-Kennung atomar geschützt")
  return checks + 2
}

struct CryptoStatementPDFCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.cryptostatementpdf"
  static func run() async throws -> Int { try runCryptoStatementPDFChecks() }
}
