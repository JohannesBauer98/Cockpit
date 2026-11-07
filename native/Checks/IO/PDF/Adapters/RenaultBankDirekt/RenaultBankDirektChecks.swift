import Foundation
import PortfolioCore
import PortfolioIO

func runRenaultBankDirektChecks() throws -> Int {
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
    let failure: String?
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
    ProcessInfo.processInfo.environment["RENAULTBANKDIREKT_REFERENCE_ROOT"]
    .map { URL(fileURLWithPath: $0) }
    ?? CheckPaths.repository.appendingPathComponent("reference/renaultbankdirekt")
  let report = try JSONDecoder().decode(
    Report.self,
    from: Data(contentsOf: root.appendingPathComponent("renaultbankdirekt.pp-0.90.0.json")))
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

  let protected = [
    "Kontoauszug06.txt": "Fortlaufender Saldo",
    "Kontoauszug10.txt": "Storno benötigt",
    "Kontoauszug13.txt": "doppelt abgezogen",
  ]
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
      if let error = protected[sample.file] {
        try require(
          sample.errors.isEmpty && preview.source == "Renault Bank direkt"
            && preview.errors.contains { $0.contains(error) }
            && preview.transactions.isEmpty && preview.securities.isEmpty,
          "Kontoauszug vollständig sperren")
        if sample.file == "Kontoauszug10.txt" {
          try require(
            sample.transactions.filter { $0.failure != nil }.count == 1
              && sample.transactions.contains { $0.type == "REMOVAL" && $0.amount == "359" },
            "Original markiert das doppelt erfasste Storno als fehlgeschlagen")
          checks += 1
        }
        if sample.file == "Kontoauszug13.txt" {
          try require(
            sample.transactions.filter { $0.type == "REMOVAL" }.map(\.amount) == ["4", "68"]
              && sample.transactions.last?.amount == "400"
              && sample.transactions.last?.units.map(\.amount) == ["68", "4"],
            "Original zieht die Steuer doppelt ab")
          checks += 1
        }
        checks += 1
        continue
      }
      let bookings = preview.transactions
      try require(
        preview.source == "Renault Bank direkt" && preview.errors.isEmpty
          && sample.errors.isEmpty
          && sample.transactions.allSatisfy { $0.failure == nil }
          && bookings.count == sample.transactions.count,
        "Originalbuchungsanzahl: \(preview.errors)")
      checks += 1
      for (actual, expected) in zip(bookings, sample.transactions) {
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
          actual.ownerType == "account" && actual.ownerId == "a" && actual.securityId == nil
            && expected.isin == nil && expected.wkn == nil && expected.securityCurrency == nil
            && expected.securityName == nil && preview.securities.isEmpty,
          "Kontobuchung mit unveränderter Wertpapierzuordnung")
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

  let legacy = try fixture("Kontoauszug01.txt")
  let short = try fixture("Kontoauszug05.txt")
  let full = try fixture("Kontoauszug12.txt")
  let invalid = [
    legacy.replacingOccurrences(of: "4.480,00+", with: "4.480,01+"),
    short.replacingOccurrences(of: "19.04. 19.04. Umbuchung", with: "19.04. 19.04. Unbekannt"),
    short.replacingOccurrences(of: "8.702,21 H", with: "8.702,22 H"),
    full.replacingOccurrences(of: "Seite 2 von 3", with: "Seite 2 von 4"),
    full.replacingOccurrences(
      of: "Kapitalertragsteuer A2601JABQ", with: "Kapitalertragsteuer A0000"),
    full.replacingOccurrences(of: "2.372,33", with: "2.372,34"),
  ]
  for raw in invalid {
    let preview = parsePDFText(raw, context: ImportContext(accountId: "a", accountCurrency: "EUR"))
    try require(
      preview.source == "Renault Bank direkt" && !preview.errors.isEmpty
        && preview.transactions.isEmpty && preview.securities.isEmpty,
      "Renault Bank direkt: widersprüchlichen Beleg atomar ablehnen")
    checks += 1
  }
  let wrongCurrency = parsePDFText(
    full, context: ImportContext(accountId: "a", accountCurrency: "CHF"))
  try require(
    wrongCurrency.source == "Renault Bank direkt" && !wrongCurrency.errors.isEmpty
      && wrongCurrency.transactions.isEmpty && wrongCurrency.securities.isEmpty,
    "Fremdes Zielkonto vollständig sperren")
  return checks + 1
}

struct RenaultBankDirektCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.renaultbankdirekt"
  static func run() async throws -> Int { try runRenaultBankDirektChecks() }
}
