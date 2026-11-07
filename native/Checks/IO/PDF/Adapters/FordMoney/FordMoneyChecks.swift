import Foundation
import PortfolioCore
import PortfolioIO

func runFordMoneyChecks() throws -> Int {
  struct Report: Decodable {
    let cases: [Sample]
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
    let note: String
    let failure: String?
    let units: [Unit]
  }
  struct Unit: Decodable {
    let type: String
    let currency: String
    let amount: String
  }

  let root =
    ProcessInfo.processInfo.environment["FORDMONEY_REFERENCE_ROOT"]
    .map { URL(fileURLWithPath: $0) }
    ?? CheckPaths.repository.appendingPathComponent("reference/fordmoney")
  let reports = ["fordmoney.pp-0.90.0.json", "fordmoney-kirchensteuer.pp-0.90.0.json"]
  let context = ImportContext(accountId: "ford", accountCurrency: "EUR")
  func fixture(_ name: String) throws -> String {
    String(
      decoding: try Data(contentsOf: root.appendingPathComponent("fixtures/" + name)), as: UTF8.self
    )
  }
  func cents(_ amount: String) -> String? {
    Decimal(string: amount, locale: Locale(identifier: "en_US_POSIX"))
      .map { NSDecimalNumber(decimal: $0 * 100).stringValue }
  }

  var checks = 0
  for file in reports {
    let oracle = try JSONDecoder().decode(
      Report.self, from: Data(contentsOf: root.appendingPathComponent(file)))
    for sample in oracle.cases {
      let preview = try parsePDFText(fixture(sample.file), context: context)
      try require(
        preview.source == "Ford Bank GmbH / Ford Money" && preview.errors.isEmpty
          && preview.securities.isEmpty && sample.errors.isEmpty && preview.transactions.count == 3
          && preview.transactions.count == sample.transactions.count,
        "Ford Money: drei erwartete Kontozeilen \(sample.file): \(preview.errors)")
      checks += 1
      for (actual, expected) in zip(preview.transactions, sample.transactions) {
        let date = expected.date.count == 16 ? expected.date + ":00" : expected.date
        try require(
          expected.failure == nil && actual.type == expected.type && actual.date == date
            && actual.currency == expected.currency && cents(actual.amount) == expected.amount
            && actual.shares == expected.shares && actual.note == expected.note
            && actual.ownerType == "account" && actual.ownerId == context.accountId
            && actual.crossEntryId == nil && actual.units.count == expected.units.count
            && zip(actual.units, expected.units).allSatisfy {
              $0.type == $1.type && $0.currency == $1.currency && cents($0.amount) == $1.amount
                && $0.forexAmount == nil && $0.forexCurrency == nil && $0.exchangeRate == nil
            },
          "Ford Money: Originalwerte, Notiz und geordnete Steuern \(sample.file) \(expected.type)")
        checks += 1
      }
      let document = PortfolioDocument(
        accounts: [Account(id: context.accountId, name: "Ford", currency: "EUR")],
        transactions: preview.transactions)
      let restored = try parsePortfolioXML(exportPortfolioXML(document))
      try require(
        restored.transactions.count == preview.transactions.count
          && zip(restored.transactions, preview.transactions).allSatisfy {
            $0.type == $1.type && $0.date == $1.date && $0.amount == $1.amount && $0.note == $1.note
              && $0.units == $1.units
          },
        "Ford Money: XML-Rundlauf \(sample.file)")
      checks += 1
    }
  }

  let original = try fixture("Kontoauszug01.txt")
  let rejected = [
    (
      original.replacingOccurrences(
        of: "04.10.2024 04.10.2024 Gutschrift", with: "04.10.2024 Gutschrift"),
      "fehlende Valuta"
    ),
    (
      original.replacingOccurrences(of: "datum datum in EUR", with: "datum datum in USD"), "Währung"
    ),
    (
      original.replacingOccurrences(of: "Überweisung -2.000,00", with: "Geldbewegung -2.000,00"),
      "unbekannte Geldbewegung"
    ),
    (
      original.replacingOccurrences(of: "Abschluss 62,73", with: "Abschluss 62,74"),
      "abweichender Teilzins"
    ),
    (
      original.replacingOccurrences(of: "Summe -39,12", with: "Summe -39,13"),
      "abweichende Steuersumme"
    ),
    (
      original.replacingOccurrences(of: "Abschluss für Konto", with: "Zinsabrechnung für Konto"),
      "fehlender Zinsabschluss"
    ),
  ]
  for (raw, description) in rejected {
    let result = parsePDFText(raw, context: context)
    try require(
      !result.errors.isEmpty && result.transactions.isEmpty && result.securities.isEmpty,
      "Ford Money: atomare Ablehnung \(description)")
    checks += 1
  }
  let wrongAccount = parsePDFText(
    original, context: ImportContext(accountId: context.accountId, accountCurrency: "USD"))
  try require(
    !wrongAccount.errors.isEmpty && wrongAccount.transactions.isEmpty,
    "Ford Money: EUR-Auszug nicht auf USD-Konto buchen")
  return checks + 1
}

struct FordMoneyCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.fordmoney"
  static func run() async throws -> Int { try runFordMoneyChecks() }
}
