import Foundation
import PortfolioCore
import PortfolioIO

func runLiechtensteinischeLBChecks() throws -> Int {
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
    ProcessInfo.processInfo.environment["LIECHTENSTEINISCHELB_REFERENCE_ROOT"]
    .map { URL(fileURLWithPath: $0) }
    ?? CheckPaths.repository.appendingPathComponent("reference/liechtensteinischelb")
  let report = try JSONDecoder().decode(
    Report.self,
    from: Data(contentsOf: root.appendingPathComponent("liechtensteinischelb.pp-0.90.0.json")))
  func fixture(_ name: String) throws -> String {
    let folder = name == "DepotauszugGutschrift.txt" ? "variants/" : "fixtures/"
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

  let protectedCases = [
    "Depotauszug01.txt": "nicht zugeordnete Wertpapier",
    "Depoteingang01.txt": "Einlieferungswert",
    "VerkaufStorno01.txt": "Storno",
  ]
  var checks = 0
  var failures: [String] = []
  for sample in report.cases + report.derivedCases {
    do {
      let currency = sample.transactions.first?.currency ?? "EUR"
      let context = ImportContext(accountId: "a", portfolioId: "p", accountCurrency: currency)
      let raw = try fixture(sample.file)
      let preview = parsePDFText(raw, context: context)
      if let reason = protectedCases[sample.file] {
        try require(
          preview.source == "Liechtensteinische Landesbank AG"
            && preview.errors.contains(where: { $0.contains(reason) })
            && preview.transactions.isEmpty && preview.securities.isEmpty,
          "Atomarer Schutz: \(preview.source) \(preview.errors)")
        checks += 1
        continue
      }
      if sample.file == "Festgeld01.txt" {
        let skipped = preview.skippedItems ?? []
        try require(
          preview.errors.isEmpty && preview.transactions.isEmpty && preview.securities.isEmpty
            && skipped.count == 1 && sample.skippedItems.count == 1
            && zip(skipped, sample.skippedItems).allSatisfy {
              $0.reason == $1.reason && $0.date == date($1.date) && $0.currency == $1.currency
                && scaled($0.amount, by: 100) == $1.amount
                && scaled($0.shares, by: 100_000_000) == $1.shares
            },
          "Festgeldanlage wird wie im Original übersprungen")
        checks += 1
        continue
      }
      let bookings = preview.transactions.filter {
        $0.ownerType == "portfolio" || $0.crossEntryId == nil
      }
      try require(
        preview.source == "Liechtensteinische Landesbank AG" && preview.errors.isEmpty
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

  let buy = try fixture("Kauf04.txt")
  let existing = Security(
    id: "acciona", name: "Acciona", currency: "EUR", isin: "ES0125220311", wkn: "865629")
  let registered = parsePDFText(
    buy,
    context: ImportContext(
      accountId: "a", portfolioId: "p", existingSecurities: [existing], accountCurrency: "CHF"))
  try require(
    registered.errors.isEmpty && registered.securities.isEmpty && registered.transactions.count == 2
      && registered.transactions.allSatisfy { $0.securityId == existing.id },
    "Vorhandenes Wertpapier mit deutscher WKN über ISIN wiederverwenden")
  checks += 1

  let dividend = try fixture("Dividende04.txt")
  let statement = try fixture("Kontoauszug02.txt")
  let invalid = [
    buy.replacingOccurrences(of: "CHF 46.90", with: "CHF 46.91"),
    buy.replacingOccurrences(of: "EUR/CHF", with: "USD/CHF"),
    dividend.replacingOccurrences(of: "NOK 636.86", with: "NOK 635.86"),
    statement.replacingOccurrences(
      of: "Saldo per 30.06.2024 72.05", with: "Saldo per 30.06.2024 72.06"),
    statement.replacingOccurrences(of: "Zinszahlung Callgeld", with: "Unbekannte Buchung"),
  ]
  for raw in invalid {
    let preview = parsePDFText(
      raw, context: ImportContext(accountId: "a", portfolioId: "p", accountCurrency: nil))
    try require(
      !preview.errors.isEmpty && preview.transactions.isEmpty && preview.securities.isEmpty,
      "LiechtensteinischeLB: widersprüchlichen Beleg atomar ablehnen")
    checks += 1
  }
  return checks
}

struct LiechtensteinischeLBCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.liechtensteinischelb"
  static func run() async throws -> Int { try runLiechtensteinischeLBChecks() }
}
