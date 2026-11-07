import Foundation
import PortfolioCore
import PortfolioIO

private struct BarclaysOriginal: Decodable {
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
      let units: [Unit]
      let failure: String?
    }
    let file: String
    let errors: [String]
    let transactions: [Entry]
  }
  let cases: [Sample]
}

private struct BarclaysCheckError: Error, CustomStringConvertible {
  let description: String
}

func runBarclaysBankIrelandChecks() throws -> Int {
  let directory = CheckPaths.repository
    .appendingPathComponent("reference/barclaysbankirelandplc")
  func input(_ file: String) throws -> String {
    String(decoding: try Data(contentsOf: directory.appendingPathComponent(file)), as: UTF8.self)
  }
  let oracle = try JSONDecoder().decode(
    BarclaysOriginal.self, from: Data(contentsOf: directory.appendingPathComponent("original.pp-0.90.0.json")))
  let context = ImportContext(accountId: "cash", accountCurrency: "EUR")
  let locale = Locale(identifier: "en_US_POSIX")
  let source = "Barclays Bank Ireland PLC"
  var assertions = 0
  func check(_ condition: @autoclosure () -> Bool, _ message: String) throws {
    guard condition() else { throw BarclaysCheckError(description: "Barclays: " + message) }
    assertions += 1
  }

  try check(oracle.cases.map(\.file) == (1...6).map { "KreditKontoauszug0\($0).txt" },
            "Vollständiger öffentlicher Originalkorpus")
  let balancesThatMatch: Set<String> = ["KreditKontoauszug03.txt", "KreditKontoauszug04.txt"]
  for sample in oracle.cases {
    let preview = try parsePDFText(input(sample.file), context: context)
    try check(sample.errors.isEmpty && preview.errors.isEmpty && preview.source == source
              && preview.securities.isEmpty && (preview.skippedItems ?? []).isEmpty
              && preview.transactions.count == sample.transactions.count,
              "Originalanzahl und Adapterzuordnung \(sample.file) · \(preview.errors)")
    try check(balancesThatMatch.contains(sample.file)
              ? preview.warnings.isEmpty
              : preview.warnings.count == 1 && preview.warnings[0].contains("Endsaldo"),
              "Abweichender Endsaldo wird angezeigt \(sample.file)")
    for (actual, pp) in zip(preview.transactions, sample.transactions) {
      let amount = Decimal(string: actual.amount, locale: locale).map { $0 * 100 }
      try check(pp.failure == nil && actual.type == pp.type && actual.date == pp.date + ":00"
                && actual.currency == pp.currency && amount == Decimal(string: pp.amount, locale: locale)
                && actual.shares == pp.shares && actual.note == pp.note
                && actual.ownerType == "account" && actual.ownerId == "cash"
                && actual.crossEntryId == nil && actual.securityId == nil,
                "Originalwerte und Notiz \(sample.file) · \(actual.note ?? "")")
      try check(actual.units.count == pp.units.count && zip(actual.units, pp.units).allSatisfy { native, original in
        native.type == original.type && native.currency == original.currency
          && Decimal(string: native.amount, locale: locale).map { $0 * 100 } == Decimal(string: original.amount, locale: locale)
          && native.forexAmount == nil && native.forexCurrency == nil && native.exchangeRate == nil
      }, "Geordnete Original-Steuereinheiten \(sample.file)")
    }
    let document = PortfolioDocument(
      accounts: [Account(id: "cash", name: "Konto", currency: "EUR")], transactions: preview.transactions)
    let restored = try parsePortfolioXML(exportPortfolioXML(document))
    let byID = Dictionary(uniqueKeysWithValues: restored.transactions.map { ($0.id, $0) })
    try check(restored.transactions.count == preview.transactions.count
              && preview.transactions.allSatisfy { actual in
                guard let saved = byID[actual.id] else { return false }
                return saved.type == actual.type && saved.date == actual.date
                  && saved.currency == actual.currency && saved.amount == actual.amount
                  && saved.units == actual.units && saved.note == actual.note
              }, "XML-Rundlauf \(sample.file)")
  }

  let card = try input("KreditKontoauszug04.txt")
  let interest = try input("KreditKontoauszug03.txt")
  let invalid: [(String, ImportContext, String)] = [
    (card.replacingOccurrences(of: "89,94-", with: "89,94"), context, "Vorzeichen"),
    (interest.replacingOccurrences(of: "Abgeltungsteuer -1,20", with: "Abgeltungsteuer 1,20"),
     context, "Steuerabzug"),
    (interest.replacingOccurrences(of: "31.12.2023 31.12.2023 Solidaritätszuschlag -0,06",
                                  with: "31.12.2023 30.12.2023 Solidaritätszuschlag -0,06"),
     context, "Steuerabzug"),
    (card + "\n" + interest, context, "müssen eindeutig sein"),
    (card, ImportContext(accountId: "cash", accountCurrency: "USD"), "Kontowährung"),
    (card.replacingOccurrences(of: "Karte Betrag (EUR)", with: "Karte Betrag (USD)"),
     context, "EUR-Auszüge"),
  ]
  for (raw, target, reason) in invalid {
    let preview = parsePDFText(raw, context: target)
    try check(preview.source == source && preview.errors.count == 1
              && preview.errors[0].contains(reason) && preview.transactions.isEmpty,
              "Atomare Ablehnung · \(reason) · \(preview.errors)")
  }
  let unrelated = card.replacingOccurrences(of: "Barclays Bank Ireland PLC", with: "Andere Bank")
    + "\nEmpfänger: Barclays Bank Ireland PLC"
  let wrongSource = parsePDFText(unrelated, context: context)
  try check(wrongSource.source != source && wrongSource.transactions.isEmpty,
            "Empfänger statt Absender reicht nicht aus")
  let crlf = parsePDFText(interest.replacingOccurrences(of: "\n", with: "\r\n"), context: context)
  try check(crlf.errors.isEmpty && crlf.transactions.count == 4, "Zeilenumbrüche CRLF")
  let batch = parsePDFBatch([
    PDFImportInput(id: "valid", filename: "Auszug.pdf", text: interest),
    PDFImportInput(id: "invalid", filename: "Fehler.pdf", text: invalid[0].0),
  ], context: context)
  let valid = assembleImportBatch(batch, including: ["valid"])
  let all = assembleImportBatch(batch, including: ["valid", "invalid"])
  try check(valid.preview.errors.isEmpty && valid.preview.transactions.count == 4
            && Set(valid.transactionFileIds.values) == ["valid"]
            && all.preview.errors.count == 1 && all.preview.errors[0].hasPrefix("Fehler.pdf:"),
            "Stapelimport erhält Dateiherkunft und markiert einen fehlerhaften Beleg")
  return assertions
}

struct BarclaysBankIrelandCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.barclaysbankireland"
  static func run() async throws -> Int { try runBarclaysBankIrelandChecks() }
}
