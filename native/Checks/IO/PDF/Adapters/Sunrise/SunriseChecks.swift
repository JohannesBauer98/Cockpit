import Foundation
import PortfolioCore
import PortfolioIO

func runSunriseChecks() throws -> Int {
  struct Report: Decodable {
    let cases: [Sample]
    let derivedCases: [Sample]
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
    let isin: String?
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
    ProcessInfo.processInfo.environment["SUNRISE_REFERENCE_ROOT"]
    .map { URL(fileURLWithPath: $0) }
    ?? CheckPaths.repository.appendingPathComponent("reference/sunrise")
  let report = try JSONDecoder().decode(
    Report.self,
    from: Data(contentsOf: root.appendingPathComponent("sunrise.pp-0.90.0.json")))
  func fixture(_ name: String) throws -> String {
    let folder = name == "AusschuettungMitAuszahlung.txt" ? "variants/" : "fixtures/"
    return String(
      decoding: try Data(contentsOf: root.appendingPathComponent(folder + name)), as: UTF8.self)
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
  for sample in report.cases + report.derivedCases {
    do {
      let currency = sample.transactions.first?.currency ?? "EUR"
      let context = ImportContext(accountId: "a", portfolioId: "p", accountCurrency: currency)
      let raw = try fixture(sample.file)
      let preview = parsePDFText(raw, context: context)
      let skipped = preview.skippedItems ?? []
      try require(
        skipped.count == sample.skippedItems.count
          && zip(skipped, sample.skippedItems).allSatisfy {
            $0.reason == $1.reason && $0.date == date($1.date) && $0.currency == $1.currency
              && $0.isin == $1.isin && scaled($0.amount, by: 100) == $1.amount
              && scaled($0.shares, by: 100_000_000) == $1.shares
          },
        "Übersprungener Steuerblock")
      checks += 1
      let bookings = preview.transactions.filter {
        $0.ownerType == "portfolio" || $0.crossEntryId == nil
      }
      try require(
        preview.source == "Sunrise Securities GmbH" && preview.errors.isEmpty
          && sample.errors.isEmpty
          && bookings.count == sample.transactions.count,
        "Originalbuchungsanzahl: \(preview.errors)")
      checks += 1
      for (actual, expected) in zip(bookings, sample.transactions) {
        let security = preview.securities.first { $0.id == actual.securityId }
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
        securities: preview.securities,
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

  let buy = try fixture("Kauf01.txt")
  let modern = try fixture("Kauf06.txt")
  let dividend = try fixture("Dividende01.txt")
  let invalid = [
    buy.replacingOccurrences(of: "30.12 € 140.07 €", with: "30.12 USD 140.07 USD"),
    buy.replacingOccurrences(
      of: "Auftrags-Nummer:", with: "Auftrags-Nummer: 123\nAuftrags-Nummer:"),
    modern.replacingOccurrences(of: "  100.24 €", with: "  100.25 €"),
    dividend.replacingOccurrences(
      of: "ertragsteuer (KESt) gesamt: 10.29", with: "ertragsteuer (KESt) gesamt: 10.28"),
    dividend.replacingOccurrences(
      of: "Ausschüttung je Anteil: 0.49", with: "Ausschüttung je Anteil: 0.00"),
  ]
  for raw in invalid {
    let preview = parsePDFText(
      raw, context: ImportContext(accountId: "a", portfolioId: "p", accountCurrency: nil))
    try require(
      preview.source == "Sunrise Securities GmbH" && !preview.errors.isEmpty
        && preview.transactions.isEmpty && preview.securities.isEmpty,
      "Sunrise: widersprüchlichen Beleg atomar ablehnen")
    checks += 1
  }
  return checks
}

struct SunriseCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.sunrise"
  static func run() async throws -> Int { try runSunriseChecks() }
}
