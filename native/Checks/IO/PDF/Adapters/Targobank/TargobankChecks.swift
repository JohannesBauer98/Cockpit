import Foundation
import PortfolioCore
import PortfolioIO

private struct TargobankOriginal: Decodable {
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
    struct Skipped: Decodable {
      let type: String
      let date: String
      let amount: String
      let currency: String
      let shares: String
    }
    let file: String
    let files: [String]?
    let errors: [String]
    let transactions: [Entry]
    let skippedItems: [Skipped]
  }
  let cases: [Sample]
}

private struct TargobankCheckError: Error, CustomStringConvertible {
  let description: String
}

func runTargobankChecks() throws -> Int {
  let directory = CheckPaths.repository
    .appendingPathComponent("reference/targobank")
  func input(_ file: String) throws -> String {
    String(decoding: try Data(contentsOf: directory.appendingPathComponent(file)), as: UTF8.self)
  }
  func oracle(_ name: String) throws -> TargobankOriginal {
    try JSONDecoder().decode(TargobankOriginal.self,
      from: Data(contentsOf: directory.appendingPathComponent(name)))
  }
  let original = try oracle("original.pp-0.90.0.json")
  let paired = try oracle("original.paired.pp-0.90.0.json")
  let context = ImportContext(accountId: "cash", portfolioId: "depot", accountCurrency: "EUR")
  let locale = Locale(identifier: "en_US_POSIX")
  let source = "Targobank"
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

  func compare(_ preview: ImportPreview, sample: TargobankOriginal.Sample, label: String) {
    let originals = sample.transactions.filter { $0.failure == nil }
    let native = preview.transactions.filter { $0.ownerType == "portfolio" || $0.crossEntryId == nil }
    check(sample.errors.isEmpty && preview.errors.isEmpty && native.count == originals.count,
          "\(label) Originalanzahl \(native.count)/\(originals.count) · \(preview.errors)")
    for (actual, expected) in zip(native, originals) {
      let security = preview.securities.first { $0.id == actual.securityId }
      check(actual.type == expected.type && actual.date == fullDate(expected.date)
        && actual.exDate == fullDate(expected.exDate) && actual.note == expected.note
        && actual.currency == expected.currency && number(actual.amount, scale: 100) == number(expected.amount)
        && number(actual.shares, scale: 100_000_000) == number(expected.shares)
        && security?.isin == expected.isin && security?.wkn == expected.wkn
        && security?.currency == expected.securityCurrency && security?.name == expected.securityName,
        "\(label) Originalbuchung \(actual.type) \(actual.amount) \(actual.date) \(actual.note ?? "") · PP \(expected.type) \(expected.amount) \(expected.date) \(expected.note ?? "")")
      check(actual.units.count == expected.units.count && zip(actual.units, expected.units).allSatisfy { unit, pp in
        unit.type == pp.type && unit.currency == pp.currency
          && number(unit.amount, scale: 100) == number(pp.amount)
          && unit.forexCurrency == pp.forexCurrency && number(unit.forexAmount, scale: 100) == number(pp.forexAmount)
          && number(unit.exchangeRate) == number(pp.exchangeRate)
      }, "\(label) Geordnete Gebühren, Steuern und Devisen · \(actual.units)")
      if let cross = actual.crossEntryId {
        let counterpart = preview.transactions.filter { $0.crossEntryId == cross && $0.ownerType == "account" }
        check(counterpart.count == 1 && counterpart[0].ownerId == "cash" && counterpart[0].amount == actual.amount
              && counterpart[0].units.isEmpty && counterpart[0].note == actual.note,
              "\(label) Gleichlautende Verrechnungskontobuchung")
      }
    }
    let skipped = preview.skippedItems ?? []
    let rejectedZero = sample.transactions.filter { $0.failure != nil && $0.type == "TAXES" }
    check(skipped.count == sample.skippedItems.count + rejectedZero.count,
          "\(label) Anzahl übersprungener Buchungen \(skipped.count) · PP \(sample.skippedItems.count) und \(rejectedZero.count)")
    for row in sample.skippedItems {
      check(skipped.contains {
        $0.date == fullDate(row.date) && $0.currency == row.currency && number($0.amount, scale: 100) == number(row.amount)
      }, "\(label) Angezeigte Tagesgeldbuchung")
    }
    for row in rejectedZero {
      check(skipped.contains {
        $0.date == fullDate(row.date) && $0.isin == row.isin && $0.currency == row.currency
          && $0.amount == "0" && number($0.shares, scale: 100_000_000) == number(row.shares)
          && $0.reason.contains("ohne Zahlbetrag")
      }, "\(label) Nullsteuerbeilage ist nicht buchbar")
    }
  }

  check(original.cases.count == 28 && paired.cases.count == 11, "Vollständiger öffentlicher Korpus")
  for sample in original.cases {
    let preview = try parsePDFText(input(sample.file), context: context)
    check(preview.source == source, "\(sample.file) Eindeutige Adapterzuordnung")
    if sample.file == "Ausbuchung01.txt" {
      check(sample.transactions.count == 2 && sample.transactions.allSatisfy { $0.failure != nil }
            && preview.errors.count == 1 && preview.errors[0].contains("nicht importierbar")
            && preview.transactions.isEmpty && preview.securities.isEmpty, "Ausbuchung bleibt atomar gesperrt")
      continue
    }
    compare(preview, sample: sample, label: sample.file)
    if sample.file.hasPrefix("Dividende") || sample.file.hasPrefix("Kauf") || sample.file.hasPrefix("Verkauf") {
      check(preview.warnings.contains { $0.contains("Steuerbehandlung separat") }, "\(sample.file) Hinweis zur separaten Steuerbeilage")
    }
  }

  for sample in paired.cases {
    guard let names = sample.files, names.count == 2 else { throw TargobankCheckError(description: "Fehlendes Belegpaar") }
    let primary = try input(names[0]), attachment = try input(names[1])
    let files = [PDFImportInput(id: "main", filename: names[0], text: primary),
                 PDFImportInput(id: "tax", filename: names[1], text: attachment)]
    let expectedMerged = sample.transactions.contains { $0.note?.contains(" | Tr.-Nr.") == true }
    for ordering in [files, Array(files.reversed())] {
      let batch = parsePDFBatch(ordering, context: context)
      let selected = assembleImportBatch(batch, including: ["main", "tax"])
      compare(selected.preview, sample: sample, label: "\(names[0]) Stapel \(ordering[0].id) zuerst")
      check(selected.preview.warnings.contains { $0.contains("zusammengeführt") } == expectedMerged,
            "\(names[0]) Zuordnungshinweis")
      check(selected.preview.transactions.allSatisfy {
        selected.transactionSourceFileIds[$0.id] == (expectedMerged ? ["main", "tax"] : ["main"])
      }, "\(names[0]) Herkunft jeder Gegenbuchung")
      let mainOnly = assembleImportBatch(batch, including: ["main"])
      check(mainOnly.preview.errors.isEmpty && mainOnly.preview.warnings.contains { $0.contains("Steuerbehandlung separat") }
              && mainOnly.preview.transactions.allSatisfy { mainOnly.transactionSourceFileIds[$0.id] == ["main"] },
            "\(names[0]) Steuerbeilage abwählen")
      let taxOnly = assembleImportBatch(batch, including: ["tax"])
      check(taxOnly.preview.errors.isEmpty && taxOnly.preview.warnings.contains { $0.contains("Separate Targobank-Steuerbeilage") }
              && taxOnly.preview.transactions.allSatisfy { $0.type == "TAXES" && taxOnly.transactionSourceFileIds[$0.id] == ["tax"] },
            "\(names[0]) Beilage ohne Hauptbeleg auswählen")
    }
    let together = parsePDFText(primary + "\n" + attachment, context: context)
    compare(together, sample: sample, label: "\(names[0]) Kombinierter Beleg")
  }

  let trade = try input("Verkauf02.txt")
  let tax = try input("SteuerbehandlungVonVerkauf02.txt")
  let cash = try input("Kontoauszug01.txt")
  let malformed = [
    (trade.replacingOccurrences(of: "Provision 18,65 EUR", with: "Provision 8,65 EUR"), "Provision"),
    (tax.replacingOccurrences(of: "Gesamtsumme Steuern 823,76", with: "Gesamtsumme Steuern 800,00"), "Gesamtsumme"),
    (cash.replacingOccurrences(of: "Grundgebühr für September", with: "Unbekannte Buchung für September"), "Richtung"),
  ]
  for (raw, reason) in malformed {
    let result = parsePDFText(raw, context: context)
    check(result.source == source && result.errors.count == 1 && result.errors[0].contains(reason)
            && result.transactions.isEmpty && result.securities.isEmpty,
          "Ungültige Buchung atomar abgewiesen · \(reason) · \(result.errors)")
  }
  let dividend = try input("Dividende01.txt")
  let dividendTax = try input("SteuerbehandlungVonDividende01.txt")
  let existingSecurity = Security(id: "world", name: "Vanguard", currency: "USD", isin: "IE00BKX55T58", wkn: "A12CX1")
  let withSecurity = ImportContext(accountId: "cash", portfolioId: "depot", existingSecurities: [existingSecurity],
                                    accountCurrency: "EUR")
  let taxWithSecurity = parsePDFText(dividendTax, context: withSecurity)
  check(taxWithSecurity.errors.isEmpty && taxWithSecurity.securities.isEmpty
          && taxWithSecurity.transactions.first?.securityId == existingSecurity.id,
        "Eigenständige Steuerbeilage verwendet vorhandene Wertpapier-ID")
  let duplicate = parsePDFBatch([
    PDFImportInput(id: "main", filename: "Dividende.pdf", text: dividend),
    PDFImportInput(id: "tax1", filename: "Steuer1.pdf", text: dividendTax),
    PDFImportInput(id: "tax2", filename: "Steuer2.pdf", text: dividendTax),
  ], context: context)
  check(assembleImportBatch(duplicate, including: ["main", "tax1", "tax2"]).preview.errors
    .contains { $0.contains("Mehrere Abrechnungen oder Steuerbeilagen") }, "Doppelte Steuerbeilage blockiert Stapel")
  let distinctDay = dividendTax.replacingOccurrences(of: "zum 24. Juni 2020.", with: "zum 25. Juni 2020.")
  let differentDayInputs = [
    PDFImportInput(id: "tax", filename: "Steuer.pdf", text: distinctDay),
    PDFImportInput(id: "main", filename: "Dividende.pdf", text: dividend),
  ]
  for ordering in [differentDayInputs, Array(differentDayInputs.reversed())] {
    let selection = assembleImportBatch(parsePDFBatch(ordering, context: context), including: ["main", "tax"])
    let dividend = selection.preview.transactions.first { $0.type == "DIVIDENDS" }
    let taxes = selection.preview.transactions.first { $0.type == "TAXES" }
    let asset = selection.preview.securities.first
    check(selection.preview.errors.isEmpty && selection.preview.transactions.count == 2
          && selection.preview.securities.count == 1 && asset?.currency == "USD" && dividend?.securityId == asset?.id
          && taxes?.securityId == asset?.id && taxes?.amount == "5.59" && taxes?.date == "2020-06-25T00:00:00"
          && selection.transactionSourceFileIds.values.allSatisfy { $0.count == 1 },
          "Abweichender Buchungstag erhält beide Einzelbuchungen auf derselben Wertpapier-ID")
  }
  let anotherAccount = ImportContext(accountId: "other", portfolioId: "depot", accountCurrency: "EUR")
  let first = parsePDFText(dividend, context: context)
  let second = parsePDFText(dividendTax, context: anotherAccount)
  let crossAccount = ImportBatchPreview(
    files: [ImportBatchFile(id: "main", filename: "Dividende.pdf", preview: first),
            ImportBatchFile(id: "tax", filename: "Steuer.pdf", preview: second)],
    securities: first.securities + second.securities, existingSecurityIds: [])
  check(assembleImportBatch(crossAccount, including: ["main", "tax"]).preview.errors
    .contains { $0.contains("zum selben Verrechnungskonto") }, "Dateien mit verschiedenen Zielkonten werden nicht zusammengeführt")
  let foreignTax = parsePDFText(dividendTax.replacingOccurrences(of: " EUR", with: " USD"),
    context: ImportContext(accountId: "cash", portfolioId: "depot", accountCurrency: "USD"))
  let crossCurrency = ImportBatchPreview(
    files: [ImportBatchFile(id: "main", filename: "Dividende.pdf", preview: first),
            ImportBatchFile(id: "tax", filename: "Steuer.pdf", preview: foreignTax)],
    securities: first.securities + foreignTax.securities, existingSecurityIds: [])
  check(foreignTax.errors.isEmpty && assembleImportBatch(crossCurrency, including: ["main", "tax"]).preview.errors
    .contains { $0.contains("zur selben Währung") }, "Dateien mit abweichenden Abrechnungswährungen sperren die Zuordnung")
  let pairedInput = [
    PDFImportInput(id: "tax", filename: "Steuer.pdf", text: dividendTax),
    PDFImportInput(id: "main", filename: "Dividende.pdf", text: dividend),
  ]
  let staged = parsePDFBatch(pairedInput, context: context)
  let stored = try JSONDecoder().decode(ImportBatchPreview.self, from: JSONEncoder().encode(staged))
  let restored = assembleImportBatch(stored, including: ["main", "tax"])
  check(restored.preview.errors.isEmpty && restored.preview.transactions.first?.amount == "15.59"
        && restored.transactionSourceFileIds.values.first == ["main", "tax"],
        "Zuordnungsmetadaten und beide Herkunftsdateien überstehen den JSON-Rundlauf")
  guard failures.isEmpty else { throw TargobankCheckError(description: failures.joined(separator: "\n")) }
  return assertions
}

struct TargobankCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.targobank"
  static func run() async throws -> Int { try runTargobankChecks() }
}
