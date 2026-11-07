import Foundation
import PortfolioCore
import PortfolioIO

private struct FreiburgerOriginal: Decodable {
  struct Sample: Decodable {
    struct Entry: Decodable {
      struct Unit: Decodable {}
      let type: String
      let date: String
      let currency: String
      let amount: String
      let shares: String
      let note: String?
      let isin: String
      let wkn: String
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

private struct FreiburgerCheckError: Error, CustomStringConvertible {
  let description: String
}

func runFreiburgerKantonalbankChecks() throws -> Int {
  let directory = CheckPaths.repository
    .appendingPathComponent("reference/freiburgerkantonalbank")
  let oracle = try JSONDecoder().decode(
    FreiburgerOriginal.self, from: Data(contentsOf: directory.appendingPathComponent("original.pp-0.90.0.json")))
  let context = ImportContext(accountId: "cash", portfolioId: "depot", accountCurrency: "CHF")
  let locale = Locale(identifier: "en_US_POSIX")
  var assertions = 0
  func check(_ condition: @autoclosure () -> Bool, _ message: String) throws {
    guard condition() else { throw FreiburgerCheckError(description: "Freiburger Kantonalbank: " + message) }
    assertions += 1
  }

  try check(oracle.cases.map(\.file) == ["Kauf01.txt"], "Öffentlicher Originalbeleg")
  let fixture = String(decoding: try Data(contentsOf: directory.appendingPathComponent("Kauf01.txt")), as: UTF8.self)
  let preview = parsePDFText(fixture, context: context)
  let original = oracle.cases[0]
  try check(original.errors.isEmpty && preview.errors.isEmpty
            && preview.source == "Freiburger Kantonalbank" && preview.securities.count == 1
            && original.transactions.count == 1 && preview.transactions.count == 2,
            "Originalanzahl und Adapterzuordnung · \(preview.errors)")
  let security = preview.securities[0], trade = preview.transactions[0], cash = preview.transactions[1]
  let reference = original.transactions[0]
  let amount = Decimal(string: trade.amount, locale: locale).map { $0 * 100 }
  let shares = Decimal(string: trade.shares, locale: locale).map { $0 * 100_000_000 }
  try check(reference.failure == nil && trade.type == reference.type && trade.date == reference.date + ":00"
            && trade.currency == reference.currency && amount == Decimal(string: reference.amount, locale: locale)
            && shares == Decimal(string: reference.shares, locale: locale)
            && trade.note == reference.note && trade.units.isEmpty && reference.units.isEmpty,
            "Zeichnungsdatum, Ausführungszeit, Stückzahl, Betrag und Auftragsnummer")
  try check(security.isin == reference.isin && security.wkn == reference.wkn
            && security.name == reference.securityName && security.currency == reference.securityCurrency,
            "Originalstammdaten einschließlich Valor")
  try check(trade.ownerType == "portfolio" && trade.ownerId == "depot"
            && cash.ownerType == "account" && cash.ownerId == "cash"
            && cash.type == trade.type && cash.date == trade.date && cash.amount == trade.amount
            && cash.currency == trade.currency && cash.note == trade.note
            && cash.shares == "0" && cash.units.isEmpty
            && trade.securityId == security.id && cash.securityId == security.id
            && trade.crossEntryId != nil && cash.crossEntryId == trade.crossEntryId,
            "Gekoppelte Konto-/Depotbuchung")

  let document = PortfolioDocument(
    securities: preview.securities, accounts: [Account(id: "cash", name: "Konto", currency: "CHF")],
    portfolios: [Portfolio(id: "depot", name: "Depot", referenceAccountId: "cash")],
    transactions: preview.transactions)
  let restored = try parsePortfolioXML(exportPortfolioXML(document))
  let restoredByID = Dictionary(uniqueKeysWithValues: restored.transactions.map { ($0.id, $0) })
  try check(restored.securities.first?.wkn == security.wkn && restored.transactions.count == 2
            && restoredByID[trade.id]?.amount == trade.amount
            && restoredByID[trade.id]?.note == trade.note
            && restoredByID[trade.id]?.shares == trade.shares
            && restoredByID[trade.id]?.crossEntryId != nil
            && restoredByID[trade.id]?.crossEntryId == restoredByID[cash.id]?.crossEntryId,
            "XML-Rundlauf erhält Valor und Buchungspaar")

  let invalid: [(String, ImportContext, String)] = [
    (fixture.replacingOccurrences(of: "Netto CHF -10'142.00", with: "Netto CHF -10'143.00"),
     context, "widersprechen sich"),
    (fixture.replacingOccurrences(of: "100 Anteile", with: "99 Anteile"),
     context, "widersprechen sich"),
    (fixture.replacingOccurrences(of: "101.42 CHF", with: "101.41 CHF"),
     context, "widersprechen sich"),
    (fixture.replacingOccurrences(of: "Netto CHF", with: "Netto EUR"),
     context, "müssen CHF sein"),
    (fixture.replacingOccurrences(of: "101.42 CHF -10'142.00", with: "101.42 CHF -101'42.00"),
     context, "Ausführungsmenge"),
    (fixture + "\n" + fixture, context, "mehrdeutig"),
    (fixture, ImportContext(accountId: "cash", portfolioId: "depot", accountCurrency: "EUR"), "Kontowährung"),
    (fixture, ImportContext(accountId: "cash", accountCurrency: "CHF"), "Depotbuchung"),
    (fixture, ImportContext(accountId: "cash", portfolioId: "depot",
                            existingSecurities: [Security(id: "wrong", name: "Konflikt", currency: "EUR",
                                                          isin: reference.isin)], accountCurrency: "CHF"),
     "vorhandenen Wertpapiere widersprechen"),
  ]
  for (raw, target, reason) in invalid {
    let result = parsePDFText(raw, context: target)
    try check(result.source == "Freiburger Kantonalbank" && result.errors.count == 1
              && result.errors[0].contains(reason) && result.transactions.isEmpty && result.securities.isEmpty,
              "Atomare Ablehnung · \(reason) · \(result.errors)")
  }
  let existing = Security(id: "existing", name: "Bestandstitel", currency: "CHF", wkn: reference.wkn)
  let reused = parsePDFText(fixture, context: ImportContext(
    accountId: "cash", portfolioId: "depot", existingSecurities: [existing], accountCurrency: "CHF"))
  try check(reused.errors.isEmpty && reused.securities.isEmpty && reused.transactions.count == 2
            && reused.transactions.allSatisfy { $0.securityId == existing.id },
            "Vorhandenes CHF-Wertpapier anhand von Valor wiederverwendet")
  let unrelated = fixture.replacingOccurrences(of: "\nFreiburger Kantonalbank\n", with: "\nAndere Bank\n")
    + "\nEmpfänger: Freiburger Kantonalbank"
  let wrongSource = parsePDFText(unrelated, context: context)
  try check(wrongSource.source != "Freiburger Kantonalbank" && wrongSource.transactions.isEmpty,
            "Empfänger statt Absender reicht nicht aus")
  let crlf = parsePDFText(fixture.replacingOccurrences(of: "\n", with: "\r\n"), context: context)
  try check(crlf.errors.isEmpty && crlf.transactions.count == 2, "Zeilenumbrüche CRLF")
  let batch = parsePDFBatch([
    PDFImportInput(id: "valid", filename: "Emission.pdf", text: fixture),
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

struct FreiburgerKantonalbankCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.freiburgerkantonalbank"
  static func run() async throws -> Int { try runFreiburgerKantonalbankChecks() }
}
