import Foundation
import PortfolioCore
import PortfolioIO

private struct BawagOriginal: Decodable {
  struct Sample: Decodable {
    struct Entry: Decodable {
      struct Unit: Decodable {}
      let type: String
      let date: String
      let currency: String
      let amount: String
      let shares: String
      let note: String?
      let isin: String?
      let units: [Unit]
      let failure: String?
    }
    let file: String
    let errors: [String]
    let transactions: [Entry]
  }
  let cases: [Sample]
}

private struct BawagCheckError: Error, CustomStringConvertible {
  let description: String
}

func runBawagChecks() throws -> Int {
  let fixtures = CheckPaths.repository
    .appendingPathComponent("reference/bawagag")
  func input(_ filename: String) throws -> String {
    String(decoding: try Data(contentsOf: fixtures.appendingPathComponent(filename)), as: UTF8.self)
  }
  let oracle = try JSONDecoder().decode(
    BawagOriginal.self,
    from: Data(contentsOf: fixtures.appendingPathComponent("original.pp-0.90.0.json")))
  let defaultContext = ImportContext(accountId: "cash", accountCurrency: "EUR")
  let locale = Locale(identifier: "en_US_POSIX")
  var assertions = 0
  func check(_ condition: @autoclosure () -> Bool, _ message: String) throws {
    guard condition() else { throw BawagCheckError(description: "BAWAG: " + message) }
    assertions += 1
  }

  try check(oracle.cases.map(\.file) == ["KreditKontoauszug01.txt", "Synthetisch-Wertstellung.txt"],
            "Öffentlicher Originalbeleg und synthetisches Vergleichsformat")
  for sample in oracle.cases {
    let context = ImportContext(accountId: "cash", accountCurrency: sample.transactions.first?.currency)
    let preview = try parsePDFText(input(sample.file), context: context)
    try check(sample.errors.isEmpty && preview.errors.isEmpty && preview.source == "BAWAG AG"
              && preview.securities.isEmpty && (preview.skippedItems ?? []).isEmpty
              && sample.transactions.count == 2 && preview.transactions.count == 2,
              "Originalanzahl und Adapterzuordnung \(sample.file) · \(preview.errors)")
    for (actual, original) in zip(preview.transactions, sample.transactions) {
      let amount = Decimal(string: actual.amount, locale: locale).map { $0 * 100 }
      try check(original.failure == nil && actual.type == original.type
                && actual.date == original.date + ":00" && actual.currency == original.currency
                && amount == Decimal(string: original.amount, locale: locale)
                && actual.note == original.note && actual.shares == original.shares,
                "Originaldatum, Typ, Betrag, Währung und Notiz \(sample.file) · \(actual.note ?? "")")
      try check(actual.ownerId == "cash" && actual.ownerType == "account"
                && actual.crossEntryId == nil && actual.securityId == nil && original.isin == nil
                && actual.units.isEmpty && original.units.isEmpty,
                "Reine Kontobuchung \(sample.file)")
    }
    let document = PortfolioDocument(
      accounts: [Account(id: "cash", name: "Konto", currency: context.accountCurrency ?? "EUR")],
      transactions: preview.transactions)
    let restored = try parsePortfolioXML(exportPortfolioXML(document))
    let byID = Dictionary(uniqueKeysWithValues: restored.transactions.map { ($0.id, $0) })
    try check(restored.transactions.count == preview.transactions.count
              && preview.transactions.allSatisfy { actual in
                guard let saved = byID[actual.id] else { return false }
                return saved.type == actual.type && saved.date == actual.date
                  && saved.currency == actual.currency && saved.amount == actual.amount
                  && saved.note == actual.note
              }, "XML-Rundlauf \(sample.file)")
  }

  let fixture = try input("KreditKontoauszug01.txt")
  let settlement = "07.02.2025 07.02.2025 Per Lastschrift dankend erhalten             38,32+"
  try check(fixture.contains(settlement), "Mutationen greifen auf der Originalzeile")
  let invalid: [(String, ImportContext, String)] = [
    (fixture.replacingOccurrences(of: settlement, with: settlement.replacingOccurrences(of: "38,32+", with: "38,31+")),
     defaultContext, "Anfangs- und Endsaldo"),
    (fixture.replacingOccurrences(of: settlement, with: String(settlement.dropLast())),
     defaultContext, "Vorzeichen"),
    (fixture.replacingOccurrences(of: settlement, with: settlement + "\n07.02.2025 07.02.2025 Abgeltungsteuer 0,01-"),
     defaultContext, "Steuerabzüge"),
    (fixture.replacingOccurrences(of: settlement, with: settlement.replacingOccurrences(of: "07.02.2025 Per", with: "30.02.2025 Per")),
     defaultContext, "Ungültiges Datum"),
    (fixture + "\n" + fixture, defaultContext, "Genau ein Kreditkartenkontoauszug"),
    (fixture, ImportContext(accountId: "cash", accountCurrency: "USD"), "Kontowährung"),
  ]
  for (raw, target, reason) in invalid {
    let preview = parsePDFText(raw, context: target)
    try check(preview.source == "BAWAG AG" && preview.errors.count == 1
              && preview.errors[0].contains(reason) && preview.transactions.isEmpty,
              "Atomare Ablehnung · \(reason) · \(preview.errors)")
  }
  let unrelated = fixture.replacingOccurrences(of: "BAWAG AG Niederlassung Deutschland", with: "Andere Bank")
    + "\nEmpfänger: BAWAG AG Niederlassung Deutschland"
  let wrongSource = parsePDFText(unrelated, context: defaultContext)
  try check(wrongSource.source != "BAWAG AG" && wrongSource.transactions.isEmpty,
            "Gegenpartei ersetzt keine Absenderzeile")
  let crlf = parsePDFText(fixture.replacingOccurrences(of: "\n", with: "\r\n"), context: defaultContext)
  try check(crlf.errors.isEmpty && crlf.transactions.count == 2, "Zeilenumbrüche CRLF")
  let batch = parsePDFBatch([
    PDFImportInput(id: "valid", filename: "Kreditkarte.pdf", text: fixture),
    PDFImportInput(id: "invalid", filename: "Fehler.pdf", text: invalid[0].0),
  ], context: defaultContext)
  let valid = assembleImportBatch(batch, including: ["valid"])
  let all = assembleImportBatch(batch, including: ["valid", "invalid"])
  try check(valid.preview.errors.isEmpty && valid.preview.transactions.count == 2
            && Set(valid.transactionFileIds.values) == ["valid"]
            && all.preview.errors.count == 1 && all.preview.errors[0].hasPrefix("Fehler.pdf:"),
            "Stapelimport erhält Dateiherkunft und markiert einen fehlerhaften Beleg")
  return assertions
}

struct BawagCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.bawag"
  static func run() async throws -> Int { try runBawagChecks() }
}
