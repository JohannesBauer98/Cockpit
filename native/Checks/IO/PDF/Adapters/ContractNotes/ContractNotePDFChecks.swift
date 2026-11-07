import ReferenceCases
import Foundation
import PortfolioCore
import PortfolioIO

func runContractNotePDFChecks() throws -> Int {
  struct Bank: Decodable {
    let bank: String
    let cases: [Document]
    struct Document: Decodable {
      let file: String
      let transactions: [Row]
      let errors: [String]
    }
    struct Row: Decodable {
      let type, date, currency, amount, shares: String
      let isin, wkn, ticker, securityName, securityCurrency, note, exDate, failure: String?
      let units: [Unit]
    }
    struct Unit: Decodable {
      let type, currency, amount: String
      let forexCurrency, forexAmount, exchangeRate: String?
    }
  }

  let root = ReferenceCase(id: "pdf/contract-notes").directory
  let golden = try Data(contentsOf: root.appendingPathComponent("original.pp-0.90.0.json"))
  let banks = try JSONDecoder().decode([Bank].self, from: golden)
  let currencies = [
    "basellandschaftlichekantonalbank": "CHF", "stakeshopptyltd": "AUD",
    "selfwealth": "AUD", "ajbellsecuritieslimited": "GBP", "computershare": "USD",
    "vzvermoegenszentrumag": "CHF",
    "vbankag": "EUR",
    "sydbankas": "DKK",
    "neonswitzerlandag": "CHF",
  ]
  try require(
    Set(banks.map(\.bank)) == Set(currencies.keys), "Korpus der Handelsbestätigungen vollständig")
  func scaled(_ text: String, factor: Decimal) -> String? {
    Decimal(string: text, locale: Locale(identifier: "en_US_POSIX"))
      .map { NSDecimalNumber(decimal: $0 * factor).stringValue }
  }

  var checks = 1
  for bank in banks {
    guard let currency = currencies[bank.bank] else {
      throw CheckFailure(description: "Unbekannte Belegfamilie")
    }
    let account = Account(id: "a", name: "Testkonto", currency: currency)
    let portfolio = Portfolio(id: "p", name: "Testdepot", referenceAccountId: account.id)
    let context = ImportContext(
      accountId: account.id, portfolioId: portfolio.id, accountCurrency: currency)
    for sample in bank.cases {
      let label = "\(bank.bank)/\(sample.file)"
      let file = root.appendingPathComponent(label)
      let input = String(decoding: try Data(contentsOf: file), as: UTF8.self)
      let preview = parsePDFText(input, context: context)
      if label == "selfwealth/Sell02.txt" {
        try require(
          preview.errors.contains(where: { $0.contains("Brutto, Netto und Gebühren") })
            && preview.transactions.isEmpty && preview.securities.isEmpty,
          "\(label) positiver Gebührenzuschlag beim Verkauf atomar geschützt")
        checks += 1
        continue
      }
      let trades = preview.transactions.filter {
        $0.ownerType == "portfolio" || $0.crossEntryId == nil
      }
      let cashTrades = trades.filter { $0.type == "BUY" || $0.type == "SELL" }
      try require(
        sample.errors.isEmpty && !sample.transactions.isEmpty && preview.errors.isEmpty
          && trades.count == sample.transactions.count
          && preview.transactions.count == trades.count + cashTrades.count,
        "\(label): \(preview.errors)")
      checks += 1
      for (trade, original) in zip(trades, sample.transactions) {
        let security = preview.securities.first { $0.id == trade.securityId }
        let date = original.date.count == 16 ? original.date + ":00" : original.date
        let exDate = original.exDate.map { $0.count == 16 ? $0 + ":00" : $0 }
        let unitsMatch =
          trade.units.count == original.units.count
          && zip(trade.units, original.units).allSatisfy { unit, reference in
            unit.type == reference.type && unit.currency == reference.currency
              && scaled(unit.amount, factor: 100) == reference.amount
              && unit.forexCurrency == reference.forexCurrency
              && unit.forexAmount.flatMap { scaled($0, factor: 100) } == reference.forexAmount
              && unit.exchangeRate.flatMap { scaled($0, factor: 1) }
                == reference.exchangeRate.flatMap { scaled($0, factor: 1) }
          }
        try require(
          original.failure == nil && trade.type == original.type
            && trade.currency == original.currency
            && trade.date == date && trade.note == original.note && trade.exDate == exDate
            && unitsMatch
            && scaled(trade.amount, factor: 100) == original.amount
            && scaled(trade.shares, factor: 100_000_000) == original.shares
            && security?.isin == original.isin && security?.wkn == original.wkn
            && security?.ticker == original.ticker
            && security?.name == (original.securityName ?? original.ticker)
            && security?.currency == original.securityCurrency, "\(label) Originalbuchung")
        if trade.type == "BUY" || trade.type == "SELL" {
          let payment = preview.transactions.first {
            $0.ownerType == "account" && $0.crossEntryId == trade.crossEntryId
          }
          try require(
            trade.crossEntryId != nil && payment?.ownerId == account.id
              && payment?.amount == trade.amount && payment?.currency == trade.currency,
            "\(label) Gegenbuchung")
          checks += 1
        }
        checks += 1
      }

      var document = PortfolioDocument()
      document.accounts = [account]
      document.portfolios = [portfolio]
      document.securities = preview.securities
      document.transactions = preview.transactions
      let restored = try parsePortfolioXML(exportPortfolioXML(document))
      try require(
        restored.transactions.count == preview.transactions.count
          && restored.securities.map(\.wkn) == preview.securities.map(\.wkn),
        "\(label) PP-XML-Rundlauf")
      checks += 1
    }
  }

  let radicant = try String(
    contentsOf: root.appendingPathComponent("basellandschaftlichekantonalbank/Kauf01.txt"),
    encoding: .utf8)
  let context = ImportContext(accountId: "a", portfolioId: "p", accountCurrency: "CHF")
  let badNet = radicant.replacingOccurrences(of: "Netto CHF -105.51", with: "Netto CHF -105.52")
  let badInput = parsePDFText(badNet, context: context)
  try require(
    !badInput.errors.isEmpty && badInput.transactions.isEmpty && badInput.securities.isEmpty,
    "Abweichender Nettobetrag blockiert den Radicant-Import")
  var wrongAccount = context
  wrongAccount.accountCurrency = "EUR"
  let rejected = parsePDFText(radicant, context: wrongAccount)
  try require(
    !rejected.errors.isEmpty && rejected.transactions.isEmpty && rejected.securities.isEmpty,
    "Falsche Kontowährung blockiert die Handelsbestätigung")
  let vBank = try String(
    contentsOf: root.appendingPathComponent("vbankag/Kauf02.txt"), encoding: .utf8)
  let badFX = vBank.replacingOccurrences(of: "Devisenkurs EUR/USD", with: "Devisenkurs USD/EUR")
  let rejectedFX = parsePDFText(badFX, context: wrongAccount)
  try require(
    !rejectedFX.errors.isEmpty && rejectedFX.transactions.isEmpty && rejectedFX.securities.isEmpty,
    "Umgedrehter V-Bank-Kurs blockiert die Abrechnung atomar")
  let neon = try String(
    contentsOf: root.appendingPathComponent("neonswitzerlandag/Buy01.txt"), encoding: .utf8)
  let badCarry = neon.replacingOccurrences(
    of: "Carried forward  510.00", with: "Carried forward  511.00")
  let rejectedNeon = parsePDFText(badCarry, context: context)
  try require(
    rejectedNeon.errors.contains(where: { $0.contains("Seitenübertrag") })
      && rejectedNeon.transactions.isEmpty && rejectedNeon.securities.isEmpty,
    "Fehlerhafter Neon-Seitenübertrag blockiert den gesamten Tagesauszug")
  return checks + 4
}

struct ContractNotePDFCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.contractnotepdf"
  static func run() async throws -> Int { try runContractNotePDFChecks() }
}
