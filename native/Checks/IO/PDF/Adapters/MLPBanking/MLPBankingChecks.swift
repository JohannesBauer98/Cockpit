import Foundation
import PortfolioCore
import PortfolioIO

private struct MLPOriginal: Decodable {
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

private struct MLPCheckError: Error, CustomStringConvertible {
  let description: String
}

func runMLPBankingChecks() throws -> Int {
  let directory = CheckPaths.repository
    .appendingPathComponent("reference/mlpbank")
  func input(_ file: String) throws -> String {
    String(decoding: try Data(contentsOf: directory.appendingPathComponent(file)), as: UTF8.self)
  }
  func oracle(_ name: String) throws -> MLPOriginal {
    try JSONDecoder().decode(MLPOriginal.self, from: Data(contentsOf: directory.appendingPathComponent(name)))
  }
  let original = try oracle("original.pp-0.90.0.json")
  let context = ImportContext(accountId: "cash", portfolioId: "depot", accountCurrency: "EUR")
  let locale = Locale(identifier: "en_US_POSIX")
  let source = "MLP Banking"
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

  let names = (1...4).map { "Depotauszug0\($0).txt" } + (1...2).map { "Dividende0\($0).txt" }
    + (1...4).map { "Kauf0\($0).txt" } + (1...2).map { "Verkauf0\($0).txt" }
  check(original.cases.map(\.file) == names, "Vollständiger öffentlicher Originalkorpus")
  for sample in original.cases {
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
    if sample.file.hasPrefix("Depotauszug") {
      check(preview.warnings.contains { $0.contains("Wertpapierabrechnung") },
            "\(sample.file) Wertpapierumsätze werden als separat zu buchen angezeigt")
    }
    if sample.file == "Depotauszug03.txt" {
      check(preview.warnings.contains { $0.contains("Gebührenbeleg") },
            "Nicht zuordenbares Altentgelt bleibt sichtbar")
    }
  }
  let buy = try input("Kauf03.txt")
  let sale = try input("Verkauf01.txt")
  let dividend = try input("Dividende01.txt")
  let cash = try input("Depotauszug04.txt")
  let formatted = "  " + cash.replacingOccurrences(of: "\r\n", with: "\n")
    .replacingOccurrences(of: "\n", with: "\r\n  ")
  let formattedPreview = parsePDFText(formatted, context: context)
  check(formattedPreview.source == source && formattedPreview.errors.isEmpty
          && formattedPreview.transactions.count == 5, "Mehrseitiger eingerückter Text und CRLF · \(formattedPreview.errors)")
  let malformed: [(String, ImportContext, String)] = [
    (buy.replacingOccurrences(of: "(EUR/USD)", with: "(EUR/GBP)"), context, "Devisenkurs"),
    (buy.replacingOccurrences(of: "1,0918", with: "9,0918"), context, "Devisenkurs passt nicht"),
    (buy.replacingOccurrences(of: "Ausmachender Betrag 50,00-", with: "Ausmachender Betrag 50,00+"),
      context, "Vorzeichen"),
    (sale.replacingOccurrences(of: "Ausmachender Betrag 0,79", with: "Ausmachender Betrag 1,79"),
      context, "Erstattungsbetrag"),
    (dividend.replacingOccurrences(of: "Ausmachender Betrag 7,55+", with: "Ausmachender Betrag 8,55+"),
      context, "Abzüge"),
    (cash.replacingOccurrences(of: "LASTSCHRIFTEINR. PN:2042", with: "UNBEKANNT PN:2042"),
      context, "Unbekannter Kontoumsatz"),
    (cash, ImportContext(accountId: "cash", portfolioId: "depot", accountCurrency: "USD"),
      "Zielkonto für EUR"),
  ]
  for (raw, target, reason) in malformed {
    let preview = parsePDFText(raw, context: target)
    check(preview.source == source && preview.errors.count == 1 && preview.errors[0].contains(reason)
            && preview.transactions.isEmpty && preview.securities.isEmpty,
          "Atomare Sperre · \(reason) · \(preview.errors)")
  }
  guard failures.isEmpty else { throw MLPCheckError(description: failures.joined(separator: "\n")) }
  return assertions
}

struct MLPBankingCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.mlpbanking"
  static func run() async throws -> Int { try runMLPBankingChecks() }
}
