import Foundation
import PortfolioCore
import PortfolioIO

func runWirBankChecks() throws -> Int {
  struct Report: Decodable {
    let cases: [Sample]
    let existingSecurityCases: [ExistingSecurityCase]
  }
  struct ExistingSecurityCase: Decodable {
    let existingISIN: String
    let existingCurrency: String
    let result: Sample
  }
  struct Sample: Decodable {
    let file: String
    let errors: [String]
    let transactions: [Booking]
    let skippedItems: [Skip]
  }
  struct Skip: Decodable {
    let reason: String
    let date: String
    let amount: String
    let currency: String
    let shares: String
  }
  struct Booking: Decodable {
    let type: String
    let date: String
    let currency: String
    let amount: String
    let shares: String
    let note: String?
    let exDate: String?
    let isin: String?
    let wkn: String?
    let ticker: String?
    let securityName: String?
    let securityCurrency: String?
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
    ProcessInfo.processInfo.environment["WIRBANK_REFERENCE_ROOT"]
    .map { URL(fileURLWithPath: $0) }
    ?? CheckPaths.repository.appendingPathComponent("reference/wirbank")
  let report = try JSONDecoder().decode(
    Report.self,
    from: Data(contentsOf: root.appendingPathComponent("wirbank.pp-0.90.0.json")))
  func fixture(_ name: String) throws -> String {
    String(
      decoding: try Data(contentsOf: root.appendingPathComponent("fixtures/" + name)), as: UTF8.self
    )
  }
  func scaled(_ amount: String, by factor: Decimal) -> String? {
    Decimal(string: amount, locale: Locale(identifier: "en_US_POSIX"))
      .map { NSDecimalNumber(decimal: $0 * factor).stringValue }
  }
  func date(_ date: String?) -> String? {
    date.map { $0.count == 16 ? $0 + ":00" : $0 }
  }

  var checks = 0
  var failures: [String] = []
  let originalCases: [(Sample, Security?)] = report.cases.map { ($0, nil) }
  let existingCases: [(Sample, Security?)] = report.existingSecurityCases.map {
    (
      $0.result,
      Security(
        id: "existing", name: "Existing reference security",
        currency: $0.existingCurrency, isin: $0.existingISIN)
    )
  }
  for (sample, existing) in originalCases + existingCases {
    do {
      let currency = sample.transactions.first?.currency ?? "EUR"
      let existingSecurities = [existing].compactMap { $0 }
      let context = ImportContext(
        accountId: "a", portfolioId: "p",
        existingSecurities: existingSecurities, accountCurrency: currency)
      let raw = try fixture(sample.file)
      let preview = parsePDFText(raw, context: context)
      if sample.file == "DividendeStorno01.txt" {
        try require(
          preview.source == "WIR Bank Genossenschaft"
            && preview.errors.contains(where: { $0.contains("Storno") })
            && preview.transactions.isEmpty && preview.securities.isEmpty,
          "Storno atomar ablehnen")
        checks += 1
        continue
      }
      if sample.file == "Gebuehren03_English.txt" {
        let skipped = preview.skippedItems ?? []
        try require(
          preview.errors.isEmpty && preview.transactions.isEmpty && preview.securities.isEmpty
            && skipped.count == 1 && sample.skippedItems.count == 1
            && zip(skipped, sample.skippedItems).allSatisfy {
              $0.reason == $1.reason && $0.date == date($1.date) && $0.currency == $1.currency
                && scaled($0.amount, by: 100) == $1.amount
                && scaled($0.shares, by: 100_000_000) == $1.shares
            },
          "Nullgebühr wie im Original überspringen")
        checks += 1
        continue
      }
      if existing != nil {
        try require(preview.securities.isEmpty, "Vorhandenes CHF-Wertpapier wiederverwenden")
        checks += 1
      }
      let securities = existingSecurities + preview.securities
      let bookings = preview.transactions.filter {
        $0.ownerType == "portfolio" || $0.crossEntryId == nil
      }
      try require(
        preview.source == "WIR Bank Genossenschaft" && preview.errors.isEmpty
          && sample.errors.isEmpty
          && bookings.count == sample.transactions.count,
        "Originalbuchungsanzahl: \(preview.errors)")
      checks += 1
      for (actual, expected) in zip(bookings, sample.transactions) {
        let security = securities.first { $0.id == actual.securityId }
        let financial =
          actual.type == expected.type && actual.currency == expected.currency
          && scaled(actual.amount, by: 100) == expected.amount
          && scaled(actual.shares, by: 100_000_000) == expected.shares
        try require(
          financial,
          "Typ, Betrag oder Stückzahl: \(actual.type), \(actual.amount), \(actual.shares)")
        try require(
          actual.date == date(expected.date) && actual.exDate == date(expected.exDate)
            && actual.note == expected.note,
          "Datum oder Notiz: \(actual.date), \(actual.exDate ?? "") \(actual.note ?? "")")
        try require(
          security?.isin == expected.isin && security?.wkn == expected.wkn
            && security?.name == expected.securityName
            && security?.currency == expected.securityCurrency
            && security?.ticker == expected.ticker,
          "Wertpapier: \(security?.name ?? ""), \(security?.currency ?? "") \(security?.ticker ?? "")"
        )
        try require(
          actual.units.count == expected.units.count
            && zip(actual.units, expected.units).allSatisfy {
              $0.type == $1.type && $0.currency == $1.currency
                && scaled($0.amount, by: 100) == $1.amount
                && $0.forexCurrency == $1.forexCurrency
                && $0.forexAmount.flatMap { scaled($0, by: 100) } == $1.forexAmount
                && $0.exchangeRate.flatMap { scaled($0, by: 1) }
                  == $1.exchangeRate.flatMap { scaled($0, by: 1) }
            },
          "Original-Units: \(actual.units)")
        checks += 4
        if actual.type == "BUY" || actual.type == "SELL" {
          let cash = preview.transactions.filter {
            $0.crossEntryId == actual.crossEntryId && $0.ownerType == "account"
          }
          try require(
            actual.crossEntryId != nil && cash.count == 1 && cash[0].amount == actual.amount
              && cash[0].currency == actual.currency && cash[0].shares == "0"
              && cash[0].units.isEmpty,
            "Gegenbuchung")
          checks += 1
        }
      }
      let document = PortfolioDocument(
        securities: securities,
        accounts: [Account(id: "a", name: "Konto", currency: currency)],
        portfolios: [Portfolio(id: "p", name: "Depot", referenceAccountId: "a")],
        transactions: preview.transactions)
      let restored = try parsePortfolioXML(exportPortfolioXML(document))
      try require(
        restored.transactions.count == document.transactions.count
          && restored.securities.map(\.wkn) == document.securities.map(\.wkn)
          && zip(
            restored.transactions.sorted { $0.id < $1.id },
            document.transactions.sorted { $0.id < $1.id }
          ).allSatisfy { $0.amount == $1.amount && $0.units == $1.units && $0.exDate == $1.exDate },
        "XML-Rundlauf")
      checks += 1
    } catch {
      failures.append(
        sample.file + ": " + error.localizedDescription + " " + String(describing: error))
    }
  }
  try require(failures.isEmpty, failures.joined(separator: "\n"))

  let trade = try fixture("Kauf01.txt")
  let dividend = try fixture("Dividende04.txt")
  let deposit = try fixture("CreditNote01.txt")
  let fee = try fixture("Gebuehren01.txt")
  let invalid = [
    trade.replacingOccurrences(of: "CHF 360.43", with: "CHF 360.63"),
    trade.replacingOccurrences(of: "Order: Kauf", with: "Order: Verkauf"),
    dividend.replacingOccurrences(of: "CHF/USD", with: "EUR/USD"),
    deposit.replacingOccurrences(of: "Betrag CHF 2'150.00", with: "Betrag CHF 2'151.00"),
    fee.replacingOccurrences(of: "Valuta 31.01.2019 CHF -1.11", with: "Valuta 31.01.2019 CHF 1.11"),
  ]
  for raw in invalid {
    let preview = parsePDFText(
      raw, context: ImportContext(accountId: "a", portfolioId: "p", accountCurrency: nil))
    try require(
      preview.source == "WIR Bank Genossenschaft" && !preview.errors.isEmpty
        && preview.transactions.isEmpty && preview.securities.isEmpty,
      "WirBank: widersprüchlichen Beleg atomar ablehnen")
    checks += 1
  }
  return checks
}

struct WirBankCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.wirbank"
  static func run() async throws -> Int { try runWirBankChecks() }
}
