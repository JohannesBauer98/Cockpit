import Foundation
import PortfolioCore
import PortfolioIO

private struct UnicreditOriginal: Decodable {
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
    struct Skipped: Decodable {
      let date: String
      let amount: String
      let currency: String
      let shares: String
      let isin: String?
    }
    let transactions: [Entry]
    let skippedItems: [Skipped]
  }
  let cases: [Sample]
}

private struct UnicreditCheckError: Error, CustomStringConvertible {
  let description: String
}

func runUnicreditChecks() throws -> Int {
  let directory = CheckPaths.repository
    .appendingPathComponent("reference/unicredit")
  func input(_ file: String) throws -> String {
    String(decoding: try Data(contentsOf: directory.appendingPathComponent(file)), as: UTF8.self)
  }
  func oracle(_ name: String) throws -> UnicreditOriginal {
    try JSONDecoder().decode(UnicreditOriginal.self, from: Data(contentsOf: directory.appendingPathComponent(name)))
  }
  let original = try oracle("original.pp-0.90.0.json")
  let synthetic = try oracle("synthetic.pp-0.90.0.json")
  let context = ImportContext(accountId: "cash", portfolioId: "depot", accountCurrency: "EUR",
                              currencyAccountIds: ["USD": "cash-usd"])
  let locale = Locale(identifier: "en_US_POSIX")
  let source = "UniCredit"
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

  let names = ["Dividende01.txt", "Dividende02.txt"] + (1...4).map { "Kauf0\($0).txt" }
    + ["Verkauf01.txt", "Verkauf02.txt", "Vorabpauschale01.txt"]
  check(original.cases.map(\.file) == names, "Vollständiger öffentlicher Originalkorpus")
  check(synthetic.cases.map(\.file) == ["synthetic-advance-tax-refund.txt", "synthetic-advance-tax-zero.txt"],
        "Synthetische Vorabpauschale als Erstattung und Nullbetrag")
  for sample in original.cases + synthetic.cases {
    let preview = try parsePDFText(input(sample.file), context: context)
    let rows = preview.transactions.filter { $0.ownerType == "portfolio" || $0.crossEntryId == nil }
    check(preview.source == source && sample.errors.isEmpty && preview.errors.isEmpty
            && rows.count == sample.transactions.count && (preview.skippedItems ?? []).count == sample.skippedItems.count,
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
    if let expected = sample.skippedItems.first {
      let actual = preview.skippedItems?.first
      check(actual?.isin == expected.isin && actual?.date == fullDate(expected.date)
            && actual?.currency == expected.currency && actual?.amount == expected.amount
            && number(actual?.shares, scale: 100_000_000) == number(expected.shares)
            && preview.securities.isEmpty && preview.warnings.contains { $0.contains("keinen Zahlbetrag") },
            "Nullbetrag der Vorabpauschale bleibt sichtbar und ohne Buchung")
    }
    if sample.file == "Dividende02.txt" {
      check(preview.transactions.first?.ownerId == "cash-usd", "Österreichischer USD-Kupon nutzt das USD-Verrechnungskonto")
    }
  }
  let buy = try input("Kauf03.txt")
  let sale = try input("Verkauf02.txt")
  let income = try input("Dividende02.txt")
  let tax = try input("Vorabpauschale01.txt")
  let formatted = "  " + buy.replacingOccurrences(of: "\r\n", with: "\n")
    .replacingOccurrences(of: "\n", with: "\r\n  ")
  let formattedPreview = parsePDFText(formatted, context: context)
  check(formattedPreview.source == source && formattedPreview.errors.isEmpty
          && formattedPreview.transactions.count == 2, "Eingerückter Text und CRLF · \(formattedPreview.errors)")
  let malformed: [(String, ImportContext, String)] = [
    (buy.replacingOccurrences(of: "Umrechnungskurs 1 EUR = 1,1 USD", with: "Umrechnungskurs 1 EUR = 1,9 USD"),
      context, "Umrechnung"),
    (sale.replacingOccurrences(of: "Gutschrift (vor Steuern)", with: "Belastung (vor Steuern)"),
      context, "Abrechnungsrichtung"),
    (income.replacingOccurrences(of: "Amount 893,04 USD", with: "Amount 999,04 USD"),
      context, "Elektronischer Umsatz"),
    (tax.replacingOccurrences(of: "216,83-", with: "216,84-"), context, "Steuerbestandteile"),
    (income, ImportContext(accountId: "cash", portfolioId: "depot", accountCurrency: "EUR"), "Zielkonto für USD fehlt"),
  ]
  for (raw, target, reason) in malformed {
    let preview = parsePDFText(raw, context: target)
    check(preview.source == source && preview.errors.count == 1 && preview.errors[0].contains(reason)
            && preview.transactions.isEmpty && preview.securities.isEmpty,
          "Atomare Sperre · \(reason) · \(preview.errors)")
  }
  let issuerMention = "Fremde Wertpapierabrechnung\nWertpapierbezeichnung UniCredit Bank AG"
  check(parsePDFText(issuerMention, context: context).source != source,
        "UniCredit als Wertpapieremittent übernimmt keine fremde Abrechnung")
  guard failures.isEmpty else { throw UnicreditCheckError(description: failures.joined(separator: "\n")) }
  return assertions
}

struct UnicreditCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.unicredit"
  static func run() async throws -> Int { try runUnicreditChecks() }
}
