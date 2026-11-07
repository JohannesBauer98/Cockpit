import Foundation
import PortfolioCore
import PortfolioIO

private struct EbaseOriginal: Decodable {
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
      let units: [Unit]
      let failure: String?
    }
    struct Skipped: Decodable {
      let type: String
      let date: String
      let currency: String
      let amount: String
      let shares: String
      let isin: String?
    }
    let file: String
    let errors: [String]
    let transactions: [Entry]
    let skippedItems: [Skipped]
  }
  let cases: [Sample]
}

private struct EbaseCheckError: Error, CustomStringConvertible {
  let description: String
}

func runEbaseChecks() throws -> Int {
  let directory = CheckPaths.repository
    .appendingPathComponent("reference/ebase")
  func input(_ file: String) throws -> String {
    String(decoding: try Data(contentsOf: directory.appendingPathComponent(file)), as: UTF8.self)
  }
  let oracle = try JSONDecoder().decode(EbaseOriginal.self,
    from: Data(contentsOf: directory.appendingPathComponent("original.pp-0.90.0.json")))
  let context = ImportContext(accountId: "cash", portfolioId: "depot", accountCurrency: "EUR",
    currencyAccountIds: ["GBP": "cash-gbp", "USD": "cash-usd"])
  let locale = Locale(identifier: "en_US_POSIX")
  let source = "ebase / FNZ Bank"
  var assertions = 0
  var errors: [String] = []
  func number(_ value: String?, scale: Decimal = 1) -> Decimal? {
    value.flatMap { Decimal(string: $0, locale: locale) }.map { $0 * scale }
  }
  func check(_ condition: @autoclosure () -> Bool, _ message: @autoclosure () -> String) {
    if condition() { assertions += 1 } else { errors.append(message()) }
  }

  let files = (1...4).map { "DepotStatement0\($0).txt" } + ["Dividende01.txt"]
    + (1...35).map { String(format: "Umsatzabrechnung%02d.txt", $0) }
  check(oracle.cases.map(\.file) == files, "Vollständiger öffentlicher Originalkorpus")
  let protected = [
    "Umsatzabrechnung30.txt": "Devisenkurs der Ausführung",
    "Umsatzabrechnung32.txt": "Ausgang mit Anteilverkauf und Entgelten",
  ]
  for sample in oracle.cases {
    let preview = try parsePDFText(input(sample.file), context: context)
    if let reason = protected[sample.file] {
      check(sample.errors.isEmpty && !sample.transactions.isEmpty
              && preview.source == source && preview.errors.count == 1 && preview.errors[0].contains(reason)
              && preview.transactions.isEmpty && preview.securities.isEmpty && (preview.skippedItems ?? []).isEmpty,
            "Atomare Sperre \(sample.file) · \(preview.errors)")
      continue
    }
    let rows = preview.transactions.filter { $0.ownerType == "portfolio" || $0.crossEntryId == nil }
    check(sample.errors.isEmpty && preview.errors.isEmpty && preview.source == source
            && rows.count == sample.transactions.count,
          "Originalanzahl \(sample.file), \(rows.count)/\(sample.transactions.count) · \(preview.source) · \(preview.errors)")
    for (actual, expected) in zip(rows, sample.transactions) {
      let security = preview.securities.first { $0.id == actual.securityId }
      check(expected.failure == nil && actual.type == expected.type && actual.date == expected.date + ":00"
              && actual.currency == expected.currency && number(actual.amount, scale: 100) == number(expected.amount)
              && number(actual.shares, scale: 100_000_000) == number(expected.shares) && actual.note == expected.note
              && security?.isin == expected.isin && security?.wkn == expected.wkn
              && security?.currency == expected.securityCurrency && security?.name == expected.securityName,
            "Originalwerte \(sample.file) \(actual.type) \(actual.date) \(actual.currency) \(actual.amount) \(actual.note ?? "") \(security?.name ?? "") · PP \(expected.type) \(expected.date) \(expected.currency) \(expected.amount) \(expected.note ?? "") \(expected.securityName ?? "")")
      check(actual.units.count == expected.units.count && zip(actual.units, expected.units).allSatisfy { native, pp in
        native.type == pp.type && native.currency == pp.currency && number(native.amount, scale: 100) == number(pp.amount)
          && native.forexCurrency == pp.forexCurrency && number(native.forexAmount, scale: 100) == number(pp.forexAmount)
          && number(native.exchangeRate) == number(pp.exchangeRate)
      }, "Geordnete Einheiten \(sample.file) \(actual.type) \(actual.date) · nativ \(actual.units) · PP \(expected.units)")
    }
    for actual in rows {
      let account = actual.currency == "EUR" ? "cash" : "cash-" + actual.currency.lowercased()
      if let cross = actual.crossEntryId {
        let cash = preview.transactions.filter { $0.crossEntryId == cross && $0.ownerType == "account" }
        check(actual.ownerId == "depot" && cash.count == 1 && cash[0].ownerId == account
          && cash[0].currency == actual.currency && cash[0].amount == actual.amount && cash[0].units.isEmpty,
          "Passendes Verrechnungskonto und Gegenbuchung \(sample.file)")
      } else {
        check(actual.ownerId == (actual.type == "DELIVERY_INBOUND" ? "depot" : account),
          "Passendes Buchungsziel \(sample.file)")
      }
    }
    let skipped = preview.skippedItems ?? []
    if !skipped.isEmpty {
      check(preview.warnings.contains(where: { $0.contains("Bereits als Dividende") }),
            "Sichtbarer Hinweis zu doppelten Fondserträgen \(sample.file)")
    }
    check(skipped.count == sample.skippedItems.count && zip(skipped, sample.skippedItems).allSatisfy { actual, expected in
      expected.type == "Kauf" && actual.date == expected.date + ":00" && actual.currency == expected.currency
        && number(actual.amount, scale: 100) == number(expected.amount)
        && number(actual.shares, scale: 100_000_000) == number(expected.shares) && actual.isin == expected.isin
    }, "Doppelte Fondserträge \(sample.file)")
  }
  let cash = try input("DepotStatement04.txt")
  let cashPreview = parsePDFText(cash, context: context)
  check(cashPreview.warnings.contains(where: { $0.contains("Wertpapierabrechnung") }),
        "Wertpapierumsätze im Kontoauszug werden als separat zu importieren angezeigt")
  let purchase = try input("Umsatzabrechnung23.txt")
  let foreign = try input("Umsatzabrechnung17.txt")
  let standalone = try input("Dividende01.txt")
  let uncertain: [(String, ImportContext, String)] = [
    (cash.replacingOccurrences(of: "Entgeltbuchung -2,50", with: "Entgeltbuchung 2,50"),
     context, "unerwartetes Vorzeichen"),
    (purchase.replacingOccurrences(of: "2,276295 113,855400", with: "-2,276295 113,855400"),
     context, "Vorzeichen der Stückzahl"),
    (purchase.replacingOccurrences(of: "Kauf 100,00", with: "Unbekannte Buchung 100,00"),
     context, "Referenz"),
    (standalone.replacingOccurrences(of: "Fremde Spesen 3,05", with: "Fremde Spesen 4,05"),
     context, "ausgewiesenen Abzügen"),
    (foreign, ImportContext(accountId: "cash", portfolioId: "depot", accountCurrency: "EUR"),
     "Zielkonto für GBP fehlt"),
    (purchase, ImportContext(accountId: "cash", accountCurrency: "EUR"), "Depotbuchung"),
  ]
  for (raw, target, reason) in uncertain {
    let preview = parsePDFText(raw, context: target)
    check(preview.source == source && preview.errors.count == 1 && preview.errors[0].contains(reason)
            && preview.transactions.isEmpty && preview.securities.isEmpty && (preview.skippedItems ?? []).isEmpty,
          "Atomare Ablehnung · \(reason) · \(preview.errors)")
  }
  let missingIssuer = purchase.replacingOccurrences(of: "European Bank for Financial Services GmbH", with: "Andere Bank")
  check(parsePDFText(missingIssuer, context: context).source != source, "Der Dokumentkopf allein identifiziert die Bank nicht.")
  guard errors.isEmpty else { throw EbaseCheckError(description: errors.joined(separator: "\n")) }
  return assertions
}

struct EbaseCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.ebase"
  static func run() async throws -> Int { try runEbaseChecks() }
}
