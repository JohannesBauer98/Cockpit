import Foundation
import PortfolioCore
import PortfolioIO

private struct VanguardOriginal: Decodable {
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

private struct VanguardCheckError: Error, CustomStringConvertible {
  let description: String
}

func runVanguardGroupEuropeChecks() throws -> Int {
  let directory = CheckPaths.repository
    .appendingPathComponent("reference/vanguardgroupeurope")
  func input(_ file: String) throws -> String {
    String(decoding: try Data(contentsOf: directory.appendingPathComponent(file)), as: UTF8.self)
  }
  func oracle(_ name: String) throws -> VanguardOriginal {
    try JSONDecoder().decode(VanguardOriginal.self, from: Data(contentsOf: directory.appendingPathComponent(name)))
  }
  let original = try oracle("original.pp-0.90.0.json")
  let context = ImportContext(accountId: "cash", portfolioId: "depot", accountCurrency: "EUR")
  let locale = Locale(identifier: "en_US_POSIX")
  let source = "Vanguard Group Europe"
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

  let names = ["Dividende01.txt", "Dividende02.txt", "Kauf01.txt", "Kauf02.txt", "Kauf03.txt", "Verkauf01.txt"]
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
  }
  let buy = try input("Kauf01.txt")
  let sale = try input("Verkauf01.txt")
  let dividend = try input("Dividende02.txt")
  let formatted = "  " + buy.replacingOccurrences(of: "\r\n", with: "\n")
    .replacingOccurrences(of: "\n", with: "\r\n  ")
  let formattedPreview = parsePDFText(formatted, context: context)
  check(formattedPreview.source == source && formattedPreview.errors.isEmpty
          && formattedPreview.transactions.count == 2, "Eingerückter Text und CRLF · \(formattedPreview.errors)")
  let originalDividend = parsePDFText(dividend, context: context)
  if let annex = dividend.range(of: "Steuerliche Informationen - Bardividende") {
    let altered = String(dividend[..<annex.lowerBound])
      + dividend[annex.lowerBound...].replacingOccurrences(of: "Kirchensteuer EUR 0,00", with: "Kirchensteuer EUR 1,00")
    let draft = parsePDFText(altered, context: context)
    check(draft.errors.isEmpty && draft.transactions.count == 1
            && draft.transactions.first?.units == originalDividend.transactions.first?.units,
          "Steuerbeilage der Ausschüttung wird nicht nochmals als Buchung erfasst")
  } else {
    check(false, "Original-Steuerbeilage der Ausschüttung fehlt")
  }
  let malformed: [(String, ImportContext, String)] = [
    (dividend.replacingOccurrences(of: "Wechselkurs 1,066199", with: "Wechselkurs 1,966199"),
      context, "Wechselkurs und Bruttoausschüttung"),
    (sale.replacingOccurrences(of: "Kapitalertragsteuer EUR -0,28", with: "Kapitalertragsteuer EUR -0,48"),
      context, "verschiedene Steuerbeträge"),
    (sale.replacingOccurrences(of: "EUR 12,31", with: "EUR 12,32"), context, "Kurswert"),
    (dividend.replacingOccurrences(of: "(IE00B3XXRP09)", with: "(IE00BMVB5Q68)"), context, "Widersprüchliche ISIN"),
    (buy, ImportContext(accountId: "cash", portfolioId: "depot", accountCurrency: "USD"), "Zielkonto für EUR"),
  ]
  for (raw, target, reason) in malformed {
    let preview = parsePDFText(raw, context: target)
    check(preview.source == source && preview.errors.count == 1 && preview.errors[0].contains(reason)
            && preview.transactions.isEmpty && preview.securities.isEmpty,
          "Atomare Sperre · \(reason) · \(preview.errors)")
  }
  guard failures.isEmpty else { throw VanguardCheckError(description: failures.joined(separator: "\n")) }
  return assertions
}

struct VanguardGroupEuropeCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.vanguardgroupeurope"
  static func run() async throws -> Int { try runVanguardGroupEuropeChecks() }
}
