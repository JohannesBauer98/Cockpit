import Foundation
import PortfolioCore
import PortfolioIO

private struct HargreavesOriginal: Decodable {
  struct Sample: Decodable {
    struct Entry: Decodable {
      struct Unit: Decodable {
        let type: String
        let currency: String
        let amount: String
      }
      let type: String
      let date: String
      let currency: String
      let amount: String
      let shares: String
      let note: String?
      let isin: String
      let ticker: String?
      let securityName: String
      let securityCurrency: String
      let units: [Unit]
      let failure: String?
    }
    let file: String
    let errors: [String]
    let transactions: [Entry]
  }
  let cases: [Sample]
}

private struct HargreavesCheckError: Error, CustomStringConvertible {
  let description: String
}

func runHargreavesLansdownChecks() throws -> Int {
  let directory = CheckPaths.repository
    .appendingPathComponent("reference/hargreaveslansdownplc")
  func input(_ file: String) throws -> String {
    String(decoding: try Data(contentsOf: directory.appendingPathComponent(file)), as: UTF8.self)
  }
  let oracle = try JSONDecoder().decode(
    HargreavesOriginal.self, from: Data(contentsOf: directory.appendingPathComponent("original.pp-0.90.0.json")))
  let context = ImportContext(accountId: "cash", portfolioId: "depot", accountCurrency: "GBP")
  let locale = Locale(identifier: "en_US_POSIX")
  let source = "Hargreaves Lansdown Asset Management Limited"
  var assertions = 0
  func check(_ condition: @autoclosure () -> Bool, _ message: String) throws {
    guard condition() else { throw HargreavesCheckError(description: "Hargreaves Lansdown: " + message) }
    assertions += 1
  }
  try check(oracle.cases.map(\.file) == ["Kauf01.txt", "Kauf02.txt", "Verkauf01.txt", "Verkauf02.txt"],
            "Vollständiger öffentlicher Originalkorpus")
  for sample in oracle.cases {
    let preview = try parsePDFText(input(sample.file), context: context)
    try check(sample.errors.isEmpty && preview.errors.isEmpty && preview.source == source
              && preview.securities.count == 1 && sample.transactions.count == 1
              && preview.transactions.count == 2,
              "Originalanzahl und Adapterzuordnung \(sample.file) · \(preview.errors)")
    let security = preview.securities[0], trade = preview.transactions[0], cash = preview.transactions[1]
    let original = sample.transactions[0]
    let amount = Decimal(string: trade.amount, locale: locale).map { $0 * 100 }
    let shares = Decimal(string: trade.shares, locale: locale).map { $0 * 100_000_000 }
    try check(original.failure == nil && trade.type == original.type && trade.date == original.date + ":00"
              && trade.currency == original.currency && amount == Decimal(string: original.amount, locale: locale)
              && shares == Decimal(string: original.shares, locale: locale) && trade.note == original.note,
              "Originalart, Handelszeit, Stückzahl, Nettobetrag und Referenz \(sample.file)")
    try check(trade.units.count == original.units.count && zip(trade.units, original.units).allSatisfy { native, pp in
      native.type == pp.type && native.currency == pp.currency
        && Decimal(string: native.amount, locale: locale).map { $0 * 100 } == Decimal(string: pp.amount, locale: locale)
        && native.forexAmount == nil && native.forexCurrency == nil && native.exchangeRate == nil
    }, "Provision wie im Original \(sample.file)")
    try check(security.name == original.securityName && security.isin == original.isin
              && security.ticker == original.ticker && security.currency == original.securityCurrency,
              "Stammdaten mit optionalem Stock Code \(sample.file)")
    try check(trade.ownerType == "portfolio" && trade.ownerId == "depot"
              && cash.ownerType == "account" && cash.ownerId == "cash"
              && trade.type == cash.type && trade.date == cash.date && trade.amount == cash.amount
              && trade.currency == cash.currency && cash.note == trade.note
              && cash.shares == "0" && cash.units.isEmpty
              && cash.securityId == security.id && trade.securityId == security.id
              && trade.crossEntryId != nil && trade.crossEntryId == cash.crossEntryId,
              "Kontobelastung/-gutschrift mit Depotbuchung verknüpft \(sample.file)")

    let document = PortfolioDocument(
      securities: preview.securities, accounts: [Account(id: "cash", name: "Konto", currency: "GBP")],
      portfolios: [Portfolio(id: "depot", name: "Depot", referenceAccountId: "cash")],
      transactions: preview.transactions)
    let restored = try parsePortfolioXML(exportPortfolioXML(document))
    let byID = Dictionary(uniqueKeysWithValues: restored.transactions.map { ($0.id, $0) })
    try check(restored.transactions.count == 2 && restored.securities.first?.ticker == security.ticker
              && byID[trade.id]?.amount == trade.amount && byID[trade.id]?.note == trade.note
              && byID[trade.id]?.units == trade.units && byID[trade.id]?.crossEntryId != nil
              && byID[trade.id]?.crossEntryId == byID[cash.id]?.crossEntryId,
              "XML-Rundlauf \(sample.file)")
  }

  let buy = try input("Kauf01.txt")
  let sell = try input("Verkauf02.txt")
  let invalid: [(String, ImportContext, String)] = [
    (buy.replacingOccurrences(of: "57,581.69", with: "57,581.68"), context, "widersprechen sich"),
    (buy.replacingOccurrences(of: "2267.4179", with: "2266.4179"), context, "widersprechen sich"),
    (buy.replacingOccurrences(of: "**BOUGHT**", with: "**PENDING**"), context, "nicht eindeutig"),
    (buy.replacingOccurrences(of: "Commission 11.95", with: "Commission 11.95\nCommission 1.00"),
     context, "Provision"),
    (buy.replacingOccurrences(of: "Settlement Date: 19/10/2021", with: "Settlement Date: 14/10/2021"),
     context, "Valuta liegt vor"),
    (buy + "\n" + sell, context, "mehrdeutig"),
    (buy, ImportContext(accountId: "cash", portfolioId: "depot", accountCurrency: "EUR"), "Kontowährung"),
    (buy, ImportContext(accountId: "cash", accountCurrency: "GBP"), "Depotbuchung"),
    (buy, ImportContext(accountId: "cash", portfolioId: "depot", existingSecurities: [
      Security(id: "wrong", name: "Konflikt", currency: "EUR", isin: "IE00B4X9L533"),
    ], accountCurrency: "GBP"), "vorhandenen Wertpapiers widerspricht"),
  ]
  for (raw, target, reason) in invalid {
    let preview = parsePDFText(raw, context: target)
    try check(preview.source == source && preview.errors.count == 1
              && preview.errors[0].contains(reason) && preview.transactions.isEmpty && preview.securities.isEmpty,
              "Atomare Ablehnung · \(reason) · \(preview.errors)")
  }
  let unrelated = buy.replacingOccurrences(of: source, with: "Andere Bank")
    + "\nEmpfänger: Hargreaves Lansdown Asset Management Limited"
  let wrongSource = parsePDFText(unrelated, context: context)
  try check(wrongSource.source != source && wrongSource.transactions.isEmpty,
            "Empfänger statt Absender reicht nicht aus")
  let crlf = parsePDFText(sell.replacingOccurrences(of: "\n", with: "\r\n"), context: context)
  try check(crlf.errors.isEmpty && crlf.transactions.count == 2, "Zeilenumbrüche CRLF")
  let batch = parsePDFBatch([
    PDFImportInput(id: "valid", filename: "Handel.pdf", text: buy),
    PDFImportInput(id: "invalid", filename: "Fehler.pdf", text: invalid[0].0),
  ], context: context)
  let valid = assembleImportBatch(batch, including: ["valid"])
  let all = assembleImportBatch(batch, including: ["valid", "invalid"])
  try check(valid.preview.errors.isEmpty && valid.preview.transactions.count == 2
            && Set(valid.transactionFileIds.values) == ["valid"]
            && all.preview.errors.count == 1 && all.preview.errors[0].hasPrefix("Fehler.pdf:"),
            "Stapelimport erhält Dateiherkunft und markiert einen fehlerhaften Beleg")
  return assertions
}

struct HargreavesLansdownCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.hargreaveslansdown"
  static func run() async throws -> Int { try runHargreavesLansdownChecks() }
}
