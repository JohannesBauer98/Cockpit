import Foundation
import PortfolioCore
import PortfolioIO

func runSaxoBankChecks() throws -> Int {
  struct Report: Decodable {
    let cases: [Sample]
    let derivedCases: [Sample]
  }
  struct Sample: Decodable {
    let file: String
    let errors: [String]
    let transactions: [Booking]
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
    ProcessInfo.processInfo.environment["SAXOBANK_REFERENCE_ROOT"]
    .map { URL(fileURLWithPath: $0) }
    ?? URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().appendingPathComponent("reference/saxobank")
  let report = try JSONDecoder().decode(
    Report.self,
    from: Data(contentsOf: root.appendingPathComponent("saxobank.pp-0.90.0.json")))
  func fixture(_ name: String) throws -> String {
    let folder = name == "VerkaufOhneErstattung.txt" ? "variants/" : "fixtures/"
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

  let wrappedNames = [
    "CH0016999846": "iShares Swiss Domestic Government Bnd 3-7 (CH) ETF",
    "DE0005933956": "iShares Core Euro STOXX 50 (DE) UCITS ETF",
    "IE00B4K48X80": "iShares Core MSCI Europe EUR (Acc) UCITS ETF",
  ]
  var checks = 0
  var failures: [String] = []
  for sample in report.cases + report.derivedCases {
    do {
      let currency = sample.transactions.first?.currency ?? "EUR"
      let context = ImportContext(accountId: "a", portfolioId: "p", accountCurrency: currency)
      let raw = try fixture(sample.file)
      let preview = parsePDFText(raw, context: context)
      if sample.file == "Verkauf01.txt" {
        try require(
          preview.source == "Saxo Bank"
            && preview.errors.contains(where: { $0.contains("Provisionsgutschrift") })
            && preview.transactions.isEmpty && preview.securities.isEmpty,
          "Verkauf mit Provisionsgutschrift: \(preview.source) \(preview.errors)")
        checks += 1
        continue
      }
      let bookings = preview.transactions.filter {
        $0.ownerType == "portfolio" || $0.crossEntryId == nil
      }
      try require(
        preview.source == "Saxo Bank" && preview.errors.isEmpty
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
        let name = expected.securityName ?? expected.isin.flatMap { wrappedNames[$0] }
        try require(
          security?.isin == expected.isin && security?.wkn == expected.wkn
            && security?.name == name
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
  let dividend = try fixture("Dividende01.txt")
  let statement = try fixture("Kontoauszug01.txt")
  let transfer = try fixture("CashTransfer03.txt")
  let invalid = [
    buy.replacingOccurrences(of: "-4.869,43", with: "-4.869,44"),
    buy.replacingOccurrences(of: "0,887182", with: "0,897182"),
    dividend.replacingOccurrences(of: "47,69", with: "48,69"),
    statement.replacingOccurrences(of: "DEPOSIT", with: "UNKNOWN"),
    transfer.replacingOccurrences(of: "4,260382", with: "4,160382"),
  ]
  for raw in invalid {
    let preview = parsePDFText(
      raw, context: ImportContext(accountId: "a", portfolioId: "p", accountCurrency: nil))
    try require(
      !preview.errors.isEmpty && preview.transactions.isEmpty && preview.securities.isEmpty,
      "SaxoBank: widersprüchlichen Beleg atomar ablehnen")
    checks += 1
  }
  return checks
}
