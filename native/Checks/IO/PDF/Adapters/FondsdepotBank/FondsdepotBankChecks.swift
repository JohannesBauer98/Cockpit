import Foundation
import PortfolioCore
import PortfolioIO

private struct FDBOriginal: Decodable {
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

private struct FDBCheckError: Error, CustomStringConvertible {
  let description: String
}

func runFondsdepotBankChecks() throws -> Int {
  let directory = CheckPaths.repository
    .appendingPathComponent("reference/fondsdepotbank")
  func input(_ file: String) throws -> String {
    String(decoding: try Data(contentsOf: directory.appendingPathComponent(file)), as: UTF8.self)
  }
  func oracle(_ name: String) throws -> FDBOriginal {
    try JSONDecoder().decode(FDBOriginal.self, from: Data(contentsOf: directory.appendingPathComponent(name)))
  }
  let original = try oracle("original.pp-0.90.0.json")
  let synthetic = try oracle("synthetic.pp-0.90.0.json")
  let context = ImportContext(accountId: "cash", portfolioId: "depot", accountCurrency: "EUR")
  let locale = Locale(identifier: "en_US_POSIX")
  let source = "Fondsdepot Bank"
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

  let names = ["Dividende01.txt"] + (1...5).map { "Kauf0\($0).txt" }
    + (1...3).map { "Verkauf0\($0).txt" } + ["Wiederanlage01.txt"]
  check(original.cases.map(\.file) == names, "Vollständiger öffentlicher Originalkorpus")
  check(synthetic.cases.map(\.file) == ["synthetic-dividend-refund.txt", "synthetic-sale-refund.txt"],
        "Steuererstattungsbelege für Verkauf und Ausschüttung")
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
    if sample.file.hasPrefix("synthetic-") {
      let cash = preview.transactions.filter { $0.ownerType == "account" }
      let expected = sample.file.contains("sale") ? "94.92" : "9.92"
      check(cash.count == 2 && cash.last?.type == "TAX_REFUND"
            && cash.reduce(Decimal.zero, { $0 + (number($1.amount) ?? .zero) }) == number(expected),
            "Steuererstattung wird vom Hauptbetrag getrennt, Auszahlung bleibt unverändert")
    }
  }
  let buy = try input("Kauf02.txt")
  let sale = try input("Verkauf03.txt")
  let dividend = try input("Dividende01.txt")
  let formatted = "  " + buy.replacingOccurrences(of: "\r\n", with: "\n")
    .replacingOccurrences(of: "\n", with: "\r\n  ")
  let formattedPreview = parsePDFText(formatted, context: context)
  check(formattedPreview.source == source && formattedPreview.errors.isEmpty
          && formattedPreview.transactions.count == 10, "Mehrseitiger eingerückter Text und CRLF · \(formattedPreview.errors)")
  let malformed: [(String, ImportContext, String)] = [
    (buy.replacingOccurrences(of: "1,035637 USD", with: "9,035637 USD"), context, "Währungsbetrag"),
    (buy.replacingOccurrences(of: "+0,050", with: "-0,050"), context, "Stückzahlvorzeichen"),
    (buy.replacingOccurrences(of: "Kauf 50,00 EUR 18.02.2025", with: "Unbekannt 50,00 EUR 18.02.2025"),
      context, "Transaktionszeile"),
    (sale.replacingOccurrences(of: "-45,83 EUR", with: "-55,83 EUR"), context, "Gutschrift"),
    (dividend.replacingOccurrences(of: "Wiederanlagebetrag 19,81", with: "Wiederanlagebetrag 29,81"),
      context, "Wiederanlagebetrag"),
    (buy, ImportContext(accountId: "cash", portfolioId: "depot", accountCurrency: "USD"), "Zielkonto für EUR"),
  ]
  for (raw, target, reason) in malformed {
    let preview = parsePDFText(raw, context: target)
    check(preview.source == source && preview.errors.count == 1 && preview.errors[0].contains(reason)
            && preview.transactions.isEmpty && preview.securities.isEmpty,
          "Atomare Sperre · \(reason) · \(preview.errors)")
  }
  guard failures.isEmpty else { throw FDBCheckError(description: failures.joined(separator: "\n")) }
  return assertions
}

struct FondsdepotBankCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.fondsdepotbank"
  static func run() async throws -> Int { try runFondsdepotBankChecks() }
}
