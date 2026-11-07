import Foundation
import PortfolioCore
import PortfolioIO

private struct AudiBankOriginal: Decodable {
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

private struct AudiBankCheckError: Error, CustomStringConvertible {
  let description: String
}

func runAudiBankChecks() throws -> Int {
  let fixtures = CheckPaths.repository
    .appendingPathComponent("reference/audibank")
  func input(_ filename: String) throws -> String {
    String(decoding: try Data(contentsOf: fixtures.appendingPathComponent(filename)), as: UTF8.self)
  }
  let oracle = try JSONDecoder().decode(
    AudiBankOriginal.self,
    from: Data(contentsOf: fixtures.appendingPathComponent("original.pp-0.90.0.json")))
  let context = ImportContext(accountId: "cash", accountCurrency: "EUR")
  let locale = Locale(identifier: "en_US_POSIX")
  var assertions = 0
  func check(_ condition: @autoclosure () -> Bool, _ message: String) throws {
    guard condition() else { throw AudiBankCheckError(description: "Audi Bank: " + message) }
    assertions += 1
  }

  try check(oracle.cases.map(\.file) == [
    "Kontoauszug01.txt", "Kontoauszug02.txt", "Kontoauszug03.txt", "Synthetisch-Echtzeit.txt",
  ], "Drei öffentliche Belege und synthetischer Echtzeit-Zugang")
  for sample in oracle.cases {
    let preview = try parsePDFText(input(sample.file), context: context)
    try check(sample.errors.isEmpty && preview.errors.isEmpty && preview.source == "Audi Bank"
              && preview.securities.isEmpty && (preview.skippedItems ?? []).isEmpty
              && preview.transactions.count == sample.transactions.count,
              "Originalanzahl und Adapterzuordnung \(sample.file) · \(preview.errors)")
    for (actual, original) in zip(preview.transactions, sample.transactions) {
      let amount = Decimal(string: actual.amount, locale: locale).map { $0 * 100 }
      try check(original.failure == nil && actual.type == original.type
                && actual.date == original.date + ":00" && actual.currency == original.currency
                && amount == Decimal(string: original.amount, locale: locale)
                && actual.note == original.note && actual.shares == original.shares
                && actual.ownerId == "cash" && actual.ownerType == "account"
                && actual.crossEntryId == nil && actual.securityId == nil,
                "Originalwerte und Valuta \(sample.file) · \(actual.type)")
      try check(actual.units.count == original.units.count && zip(actual.units, original.units).allSatisfy { native, pp in
        native.type == pp.type && native.currency == pp.currency
          && Decimal(string: native.amount, locale: locale).map { $0 * 100 } == Decimal(string: pp.amount, locale: locale)
          && native.forexAmount == nil && native.forexCurrency == nil && native.exchangeRate == nil
      }, "Geordnete Steuereinheiten einschließlich expliziter Nullsteuer \(sample.file)")
    }

    let document = PortfolioDocument(
      accounts: [Account(id: "cash", name: "Konto", currency: "EUR")],
      transactions: preview.transactions)
    let restored = try parsePortfolioXML(exportPortfolioXML(document))
    let byID = Dictionary(uniqueKeysWithValues: restored.transactions.map { ($0.id, $0) })
    try check(restored.transactions.count == preview.transactions.count
              && preview.transactions.allSatisfy { actual in
                guard let saved = byID[actual.id] else { return false }
                return saved.type == actual.type && saved.date == actual.date
                  && saved.currency == actual.currency && saved.amount == actual.amount
                  && saved.units == actual.units
              }, "XML-Rundlauf \(sample.file)")
  }

  let fixture = try input("Kontoauszug02.txt")
  let invalid: [(String, ImportContext, String)] = [
    (fixture.replacingOccurrences(of: "Neuer Kontostand in EUR: 2,74", with: "Neuer Kontostand in EUR: 2,75"),
     context, "Endsaldo"),
    (fixture.replacingOccurrences(of: "2 21.08.2023", with: "5 21.08.2023"),
     context, "laufende Nummer"),
    (fixture.replacingOccurrences(of: "Kirchensteuer 25.08.2023", with: "Kirchensteuer 26.08.2023"),
     context, "nicht eindeutig zugeordnet"),
    (fixture.replacingOccurrences(of: "Kirchensteuer 25.08.2023 -0,00", with: "Kirchensteuer 25.08.2023 0,00"),
     context, "nicht eindeutig zugeordnet"),
    (fixture + "\n" + fixture, context, "müssen eindeutig sein"),
    (fixture, ImportContext(accountId: "cash", accountCurrency: "USD"), "Kontowährung"),
  ]
  for (raw, target, reason) in invalid {
    let preview = parsePDFText(raw, context: target)
    try check(preview.source == "Audi Bank" && preview.errors.count == 1
              && preview.errors[0].contains(reason) && preview.transactions.isEmpty,
              "Atomare Ablehnung · \(reason) · \(preview.errors)")
  }
  let unrelated = fixture.replacingOccurrences(of: "Audi Bank  ·", with: "Andere Bank  ·")
    + "\nEmpfänger: Audi Bank · 38093 Braunschweig"
  let wrongSource = parsePDFText(unrelated, context: context)
  try check(wrongSource.source != "Audi Bank" && wrongSource.transactions.isEmpty,
            "Empfänger statt Absender reicht nicht aus")
  let crlf = parsePDFText(fixture.replacingOccurrences(of: "\n", with: "\r\n"), context: context)
  try check(crlf.errors.isEmpty && crlf.transactions.count == 4, "Zeilenumbrüche CRLF")
  let batch = parsePDFBatch([
    PDFImportInput(id: "valid", filename: "Auszug.pdf", text: fixture),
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

struct AudiBankCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.audibank"
  static func run() async throws -> Int { try runAudiBankChecks() }
}
