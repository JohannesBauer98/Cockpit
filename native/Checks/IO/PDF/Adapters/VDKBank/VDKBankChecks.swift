import Foundation
import PortfolioCore
import PortfolioIO

private struct VDKOriginal: Decodable {
  struct Sample: Decodable {
    struct Entry: Decodable {
      struct Unit: Decodable {
        let type: String
        let amount: String
        let currency: String
        let forexCurrency: String?
        let forexAmount: String?
        let exchangeRate: String?
      }
      let type: String
      let date: String
      let currency: String
      let amount: String
      let shares: String
      let note: String?
      let isin: String?
      let wkn: String?
      let securityCurrency: String?
      let securityName: String?
      let exDate: String?
      let units: [Unit]
      let failure: String?
    }
    let file: String
    let errors: [String]
    let transactions: [Entry]
  }
  let cases: [Sample]
}

private struct VDKCheckError: Error, CustomStringConvertible {
  let description: String
}

func runVDKBankChecks() throws -> Int {
  let directory = CheckPaths.repository
    .appendingPathComponent("reference/vdkbanknv")
  func input(_ file: String) throws -> String {
    String(decoding: try Data(contentsOf: directory.appendingPathComponent(file)), as: UTF8.self)
  }
  func oracle(_ name: String) throws -> VDKOriginal {
    try JSONDecoder().decode(VDKOriginal.self, from: Data(contentsOf: directory.appendingPathComponent(name)))
  }
  let original = try oracle("original.pp-0.90.0.json")
  let synthetic = try oracle("synthetic.pp-0.90.0.json")
  let context = ImportContext(accountId: "cash", portfolioId: "depot", accountCurrency: "EUR")
  let locale = Locale(identifier: "en_US_POSIX")
  let source = "VDK Bank"
  var assertions = 0
  var failures: [String] = []
  func number(_ value: String?, scale: Decimal = 1) -> Decimal? {
    value.flatMap { Decimal(string: $0, locale: locale) }.map { $0 * scale }
  }
  func fullDate(_ value: String?) -> String? {
    value.map { $0.count == 16 ? $0 + ":00" : $0 }
  }
  func check(_ condition: @autoclosure () -> Bool, _ message: @autoclosure () -> String) {
    if condition() { assertions += 1 } else { failures.append(message()) }
  }

  let names = ["Aankoop01.txt", "Dividend01.txt", "Verkoop01.txt", "Verkoop02.txt"]
  check(original.cases.map(\.file) == names, "Vollständiger öffentlicher Originalkorpus")
  check(synthetic.cases.map(\.file) == ["synthetic-dividend-fx.txt"],
        "Synthetische Ausschüttung mit Währungsumrechnung")
  for sample in original.cases + synthetic.cases {
    let preview = try parsePDFText(input(sample.file), context: context)
    let rows = preview.transactions.filter { $0.ownerType == "portfolio" || $0.crossEntryId == nil }
    check(preview.source == source && sample.errors.isEmpty && preview.errors.isEmpty
            && rows.count == sample.transactions.count && (preview.skippedItems ?? []).isEmpty,
          "\(sample.file) Originalanzahl \(rows.count)/\(sample.transactions.count) · \(preview.source) · \(preview.errors)")
    for (actual, expected) in zip(rows, sample.transactions) {
      let security = preview.securities.first { $0.id == actual.securityId }
      check(expected.failure == nil && actual.type == expected.type && actual.date == fullDate(expected.date)
        && actual.exDate == fullDate(expected.exDate) && actual.note == expected.note
        && actual.currency == expected.currency && number(actual.amount, scale: 100) == number(expected.amount)
        && number(actual.shares, scale: 100_000_000) == number(expected.shares)
        && security?.isin == expected.isin && security?.wkn == expected.wkn
        && security?.currency == expected.securityCurrency && security?.name == expected.securityName,
        "\(sample.file) Originalbuchung \(actual.type) \(actual.amount) \(actual.date) \(actual.note ?? "") \(security?.name ?? "") · PP \(expected.type) \(expected.amount) \(expected.date) \(expected.note ?? "") \(expected.securityName ?? "")")
      check(actual.units.count == expected.units.count && zip(actual.units, expected.units).allSatisfy { unit, pp in
        unit.type == pp.type && unit.currency == pp.currency
          && number(unit.amount, scale: 100) == number(pp.amount)
          && unit.forexCurrency == pp.forexCurrency && number(unit.forexAmount, scale: 100) == number(pp.forexAmount)
          && number(unit.exchangeRate) == number(pp.exchangeRate)
      }, "\(sample.file) Geordnete Gebühren, Steuern und Devisen · \(actual.units) · PP \(expected.units)")
      if let cross = actual.crossEntryId {
        let counterpart = preview.transactions.filter { $0.crossEntryId == cross && $0.ownerType == "account" }
        check(counterpart.count == 1 && counterpart[0].ownerId == "cash" && counterpart[0].amount == actual.amount
              && counterpart[0].units.isEmpty && counterpart[0].note == actual.note && actual.ownerId == "depot",
              "\(sample.file) Gegenbuchung auf dem passenden Verrechnungskonto")
      }
    }
    if sample.file == "Verkoop02.txt" {
      check(rows.first?.shares == "800" && rows.first?.units.last?.amount == "6493.67",
            "Anleihe mit Prozentnotierung und Stückzinsen im Original-Bruttowert")
    }
  }
  let buy = try input("Aankoop01.txt")
  let bond = try input("Verkoop02.txt")
  let dividend = try input("Dividend01.txt")
  let formatted = "  " + buy.replacingOccurrences(of: "\r\n", with: "\n")
    .replacingOccurrences(of: "\n", with: "\r\n  ")
  let formattedPreview = parsePDFText(formatted, context: context)
  check(formattedPreview.source == source && formattedPreview.errors.isEmpty
          && formattedPreview.transactions.count == 2, "Eingerückter Text und CRLF · \(formattedPreview.errors)")
  let malformed: [(String, ImportContext, String)] = [
    (buy.replacingOccurrences(of: "1,146626", with: "1,946626"), context, "Devisenkurs"),
    (buy.replacingOccurrences(of: "door afhaling", with: "door storting"), context, "Buchungsrichtung"),
    (bond.replacingOccurrences(of: "602,19 NOK", with: "602,19 EUR"), context, "Stückzinsen"),
    (bond.replacingOccurrences(of: "602,19 NOK", with: "600,19 NOK"), context, "Brutto, Stückzinsen"),
    (dividend.replacingOccurrences(of: "Netto bedrag: 113,40", with: "Netto bedrag: 115,40"),
      context, "Abzüge und Netto"),
    (dividend, ImportContext(accountId: "cash", portfolioId: "depot", accountCurrency: "USD"), "Zielkonto für EUR"),
  ]
  for (raw, target, reason) in malformed {
    let preview = parsePDFText(raw, context: target)
    check(preview.source == source && preview.errors.count == 1 && preview.errors[0].contains(reason)
            && preview.transactions.isEmpty && preview.securities.isEmpty,
          "Atomare Sperre · \(reason) · \(preview.errors)")
  }
  guard failures.isEmpty else { throw VDKCheckError(description: failures.joined(separator: "\n")) }
  return assertions
}

struct VDKBankCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.vdkbank"
  static func run() async throws -> Int { try runVDKBankChecks() }
}
