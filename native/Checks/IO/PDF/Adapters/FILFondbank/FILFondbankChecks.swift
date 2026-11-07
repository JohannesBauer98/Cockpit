import Foundation
import PortfolioCore
import PortfolioIO

private struct FILOriginal: Decodable {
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

private struct FILCheckError: Error, CustomStringConvertible {
  let description: String
}

func runFILFondbankChecks() throws -> Int {
  let directory = CheckPaths.repository
    .appendingPathComponent("reference/filfondbank")
  func input(_ file: String) throws -> String {
    String(decoding: try Data(contentsOf: directory.appendingPathComponent(file)), as: UTF8.self)
  }
  func oracle(_ name: String) throws -> FILOriginal {
    try JSONDecoder().decode(FILOriginal.self, from: Data(contentsOf: directory.appendingPathComponent(name)))
  }
  let original = try oracle("original.pp-0.90.0.json")
  let synthetic = try oracle("synthetic.pp-0.90.0.json")
  let context = ImportContext(accountId: "cash", portfolioId: "depot", accountCurrency: "EUR",
                              currencyAccountIds: ["USD": "cash-usd"])
  let locale = Locale(identifier: "en_US_POSIX")
  let source = "FIL Fondsbank"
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

  let names = (1...3).map { "Dividende0\($0).txt" } + (1...13).map { String(format: "Fondabrechnung%02d.txt", $0) }
    + (1...3).map { "Kauf0\($0).txt" } + ["Verkauf01.txt"]
  check(original.cases.map(\.file) == names, "Vollständiger öffentlicher Originalkorpus")
  check(synthetic.cases.map(\.file) == ["synthetic-fee-balanced.txt"], "Saldierte synthetische Entgeltabrechnung")
  for sample in original.cases + synthetic.cases {
    let preview = try parsePDFText(input(sample.file), context: context)
    if sample.file == "Fondabrechnung02.txt" {
      check(sample.errors.isEmpty && sample.transactions.count == 6 && sample.transactions.allSatisfy { $0.failure == nil }
              && preview.source == source && preview.errors.count == 1 && preview.errors[0].contains("Auszahlungssaldo")
              && preview.transactions.isEmpty && preview.securities.isEmpty,
            "Ungeklärter Auszahlungssaldo sperrt den Originalbeleg atomar · \(preview.errors)")
      continue
    }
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
        let account = actual.currency == "USD" ? "cash-usd" : "cash"
        check(counterpart.count == 1 && counterpart[0].ownerId == account && counterpart[0].amount == actual.amount
              && counterpart[0].units.isEmpty && counterpart[0].note == actual.note && actual.ownerId == "depot",
              "\(sample.file) Gegenbuchung auf dem passenden Verrechnungskonto")
      }
    }
    if sample.file == "synthetic-fee-balanced.txt" {
      let cash = preview.transactions.filter { $0.ownerType == "account" }
      check(cash.map(\.type) == ["SELL", "FEES"] && cash[0].amount == "1" && cash[1].amount == "1",
            "Saldierte USD-Entgeltabrechnung belastet den Kontostand nicht doppelt")
    }
  }
  let buy = try input("Kauf03.txt")
  let dividend = try input("Dividende03.txt")
  let reinvestment = try input("Fondabrechnung05.txt")
  let formatted = "  " + buy.replacingOccurrences(of: "\n", with: "\r\n  ")
  let formattedPreview = parsePDFText(formatted, context: context)
  check(formattedPreview.source == source && formattedPreview.errors.isEmpty
          && formattedPreview.transactions.count == 6, "Eingerückter Text und CRLF")
  let malformed: [(String, ImportContext, String)] = [
    (buy.replacingOccurrences(of: "1,153073 USD", with: "9,153073 USD"), context, "Währungsbetrag"),
    (buy.replacingOccurrences(of: "7,711", with: "-7,711"), context, "Vorzeichen"),
    (buy.replacingOccurrences(of: "Kauf Avaron", with: "Unbekannt Avaron"), context, "unvollständig"),
    (dividend.replacingOccurrences(of: "15,46 EUR", with: "16,46 EUR"), context, "Ausschüttung, Abzüge"),
    (reinvestment, ImportContext(accountId: "cash", portfolioId: "depot", accountCurrency: "EUR"), "Zielkonto für USD fehlt"),
  ]
  for (raw, target, reason) in malformed {
    let preview = parsePDFText(raw, context: target)
    check(preview.source == source && preview.errors.count == 1 && preview.errors[0].contains(reason)
            && preview.transactions.isEmpty && preview.securities.isEmpty,
          "Atomare Sperre · \(reason) · \(preview.errors)")
  }
  guard failures.isEmpty else { throw FILCheckError(description: failures.joined(separator: "\n")) }
  return assertions
}

struct FILFondbankCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.filfondbank"
  static func run() async throws -> Int { try runFILFondbankChecks() }
}
