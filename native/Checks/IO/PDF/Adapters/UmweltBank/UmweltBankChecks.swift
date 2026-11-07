import Foundation
import PortfolioCore
import PortfolioIO

func runUmweltBankChecks() throws -> Int {
  struct Report: Decodable {
    let cases: [Sample]
    let derivedCases: [Sample]
  }
  struct Sample: Decodable {
    let file: String
    let errors: [String]
    let transactions: [Booking]
    let skippedItems: [String]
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
    ProcessInfo.processInfo.environment["UMWELTBANK_REFERENCE_ROOT"]
    .map { URL(fileURLWithPath: $0) }
    ?? CheckPaths.repository.appendingPathComponent("reference/umweltbankag")
  let report = try JSONDecoder().decode(
    Report.self,
    from: Data(contentsOf: root.appendingPathComponent("umweltbankag.pp-0.90.0.json")))
  func fixture(_ name: String) throws -> String {
    let folder = report.derivedCases.contains { $0.file == name } ? "variants/" : "fixtures/"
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
      try require(
        sample.skippedItems.isEmpty && (preview.skippedItems ?? []).isEmpty,
        "Unerwartete übersprungene Buchung")
      checks += 1
      if sample.file == "Kauf02.txt" {
        try require(
          sample.errors.isEmpty && sample.transactions.count == 1
            && sample.transactions[0].amount == "1265945"
            && raw.contains("Ausmachender Betrag 12.907,21- EUR")
            && preview.source == "UmweltBank AG"
            && preview.errors.contains { $0.contains("gedruckte Zahlbetrag weicht") }
            && preview.transactions.isEmpty && preview.securities.isEmpty,
          "Festpreiskauf mit vom Beleg abweichendem Originalbetrag vollständig sperren")
        checks += 1
        continue
      }
      let bookings = preview.transactions.filter {
        $0.ownerType == "portfolio" || $0.crossEntryId == nil
      }
      try require(
        preview.source == "UmweltBank AG" && preview.errors.isEmpty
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
            && security?.currency == expected.securityCurrency,
          "Wertpapier: \(security?.name ?? ""), \(security?.currency ?? "")"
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
  let account = try fixture("Kontoauszug01.txt")
  let invalid = [
    buy.replacingOccurrences(of: "57,32- EUR", with: "57,32- USD"),
    buy.replacingOccurrences(of: "5.268,32- EUR", with: "5.268,33- EUR"),
    buy.replacingOccurrences(
      of: "Schlusstag/-Zeit 12.06.2025 09:04:17", with: "Schlusstag/-Zeit 12.06.2025"),
    account.replacingOccurrences(of: "17.04. Effekten", with: "17.04. Überweisung"),
    account.replacingOccurrences(of: "30.04.2026 5.268,24 H", with: "30.04.2026 5.268,25 H"),
    account.replacingOccurrences(of: "Blatt  1 von 1", with: "Blatt  1 von 2"),
    account.replacingOccurrences(of: "KAUF WKN A41CHM", with: "VERKAUF WKN A41CHM"),
  ]
  for raw in invalid {
    let preview = parsePDFText(
      raw, context: ImportContext(accountId: "a", portfolioId: "p", accountCurrency: "EUR"))
    try require(
      preview.source == "UmweltBank AG" && !preview.errors.isEmpty
        && preview.transactions.isEmpty && preview.securities.isEmpty,
      "UmweltBank: widersprüchlichen Beleg atomar ablehnen")
    checks += 1
  }
  let noPortfolio = parsePDFText(account, context: ImportContext(accountId: "a"))
  try require(
    noPortfolio.source == "UmweltBank AG" && !noPortfolio.errors.isEmpty
      && noPortfolio.transactions.isEmpty && noPortfolio.securities.isEmpty,
    "Ohne Zieldepot den gesamten Kontoauszug sperren")
  return checks + 1
}

struct UmweltBankCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.umweltbank"
  static func run() async throws -> Int { try runUmweltBankChecks() }
}
