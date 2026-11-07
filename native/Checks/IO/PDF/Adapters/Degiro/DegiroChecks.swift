import Foundation
import PortfolioCore
import PortfolioIO

private struct DegiroOriginal: Decodable {
  let cases: [Fixture]

  struct Fixture: Decodable {
    let file: String
    let transactions: [Booking]
    let errors: [String]
    let skippedItems: [Skip]
  }

  struct Skip: Decodable {}

  struct Booking: Decodable {
    let type: String
    let date: String
    let currency: String
    let amount: String
    let shares: String
    let note: String?
    let exDate: String?
    let isin: String?
    let wkn: String?
    let securityCurrency: String?
    let securityName: String?
    let units: [Unit]
    let failure: String?
  }

  struct Unit: Decodable {
    let type: String
    let amount: String
    let currency: String
    let forexAmount: String?
    let forexCurrency: String?
    let exchangeRate: String?
  }
}

func runDegiroChecks() throws -> Int {
  let root = CheckPaths.repository
    .appendingPathComponent("reference/degiro")
  let oracle = try JSONDecoder().decode(
    DegiroOriginal.self, from: Data(contentsOf: root.appendingPathComponent("original.pp-0.90.0.json")))
  let fixtureRoot = root.appendingPathComponent("fixtures")
  let fixtureFiles = try FileManager.default.contentsOfDirectory(atPath: fixtureRoot.path)
    .filter { $0.hasSuffix(".txt") }
  try require(
    oracle.cases.count == 79 && fixtureFiles.sorted() == oracle.cases.map(\.file).sorted(),
    "DEGIRO: Vollständiges öffentliches Testinventar")
  let protected: [String: String] = [
    "AccountStatement02.txt": "Kein belegter Wechselkurs für Dividende",
    "EstadoDeCuenta01.txt": "benötigt die ursprüngliche Buchung",
    "Kontoauszug07.txt": "Kein belegter Wechselkurs für Dividende",
    "Kontoauszug08.txt": "benötigt die ursprüngliche Buchung",
    "Kontoauszug11.txt": "benötigt die ursprüngliche Buchung",
    "Kontoauszug16.txt": "benötigt die ursprüngliche Buchung",
    "Kontoauszug17.txt": "benötigt die ursprüngliche Buchung",
    "Prehleductu01.txt": "mehrere Verrechnungskontowährungen",
    "Transactions_english02.txt": "Einlieferung ohne Anschaffungswert",
    "Transactions_french03.txt": "Einlieferung ohne Anschaffungswert",
    "Transakce01.txt": "Einlieferung ohne Anschaffungswert",
    "Transakcje02.txt": "Einlieferung ohne Anschaffungswert",
    "Transakcje03.txt": "Wertpapierwährung widerspricht der Abrechnung",
    "Transaktionsuebersicht08.txt": "Einlieferung ohne Anschaffungswert",
    "Transaktionsuebersicht23.txt": "Einlieferung ohne Anschaffungswert",
  ]
  let printedADRNames = [
    "Kontoauszug09.txt": "WEIBO CORPORATION - AM",
    "Kontoauszug14.txt": "GAZPROM PAO",
    "Kontoauszug15.txt": "JINKOSOLAR HOLDING COM",
  ]
  let context = ImportContext(accountId: "cash", portfolioId: "depot")

  func input(_ name: String) throws -> String {
    String(decoding: try Data(contentsOf: fixtureRoot.appendingPathComponent(name)), as: UTF8.self)
  }
  func number(_ value: String?) -> Decimal? {
    value.flatMap { Decimal(string: $0, locale: Locale(identifier: "en_US_POSIX")) }
  }
  func equals(_ value: String?, _ original: String?, scale: Decimal = 1) -> Bool {
    if value == nil || original == nil { return value == nil && original == nil }
    guard let value = number(value), let original = number(original) else { return false }
    return value * scale == original
  }
  func timestamp(_ value: String?) -> String? {
    value.map { $0.count == 16 ? $0 + ":00" : $0 }
  }
  func unitsMatch(_ native: [TransactionUnit], _ original: [DegiroOriginal.Unit]) -> Bool {
    native.count == original.count && zip(native, original).allSatisfy { lhs, rhs in
      lhs.type == rhs.type && lhs.currency == rhs.currency
        && equals(lhs.amount, rhs.amount, scale: 100)
        && lhs.forexCurrency == rhs.forexCurrency
        && equals(lhs.forexAmount, rhs.forexAmount, scale: 100)
        && equals(lhs.exchangeRate, rhs.exchangeRate)
    }
  }
  func orderedBookings(_ transactions: [Transaction]) -> [Transaction] {
    transactions.sorted { $0.id < $1.id }
  }
  func pairMembership(_ transactions: [Transaction]) -> [[String]] {
    Dictionary(grouping: transactions.filter { $0.crossEntryId != nil }) { $0.crossEntryId! }
      .values.map { $0.map(\.id).sorted() }.sorted { $0.lexicographicallyPrecedes($1) }
  }

  var assertions = 1
  var totalBookings = 0
  var totalUnits = 0
  var totalADRNames = 0
  var exactFixtures = 0
  var matchedFixtures = 0
  for fixture in oracle.cases {
    let file = fixture.file
    let result = try parsePDFText(input(file), context: context)
    try require(result.source == "DEGIRO", "DEGIRO: Öffentliche Importerkennung \(file)")
    assertions += 1
    if let reason = protected[file] {
      try require(
        result.errors.count == 1 && result.errors[0].contains(reason)
          && result.transactions.isEmpty && result.securities.isEmpty
          && (result.skippedItems ?? []).isEmpty,
        "DEGIRO: Gesperrter Beleg \(file), beobachtet \(result.errors)")
      assertions += 1
      continue
    }

    let bookings = result.transactions.filter { $0.ownerType == "portfolio" || $0.crossEntryId == nil }
    let pairs = Dictionary(grouping: result.transactions.filter { $0.crossEntryId != nil }) {
      $0.crossEntryId!
    }
    let securities = Dictionary(uniqueKeysWithValues: result.securities.map { ($0.id, $0) })
    try require(
      result.errors.isEmpty && fixture.errors.isEmpty && fixture.skippedItems.isEmpty
        && (result.skippedItems ?? []).isEmpty && bookings.count == fixture.transactions.count
        && !bookings.isEmpty,
      "DEGIRO: Anzahl, Fehler und Auslassungen \(file), \(bookings.count)/\(fixture.transactions.count), \(result.errors)")
    assertions += 1
    var observedADRName = false
    for (index, rows) in zip(bookings, fixture.transactions).enumerated() {
      let (booking, original) = rows
      let description = "\(file) Buchung \(index + 1)"
      try require(
        original.failure == nil && booking.type == original.type && booking.date == timestamp(original.date)
          && booking.currency == original.currency && equals(booking.amount, original.amount, scale: 100)
          && equals(booking.shares, original.shares, scale: 100_000_000)
          && booking.note == original.note && booking.exDate == timestamp(original.exDate)
          && unitsMatch(booking.units, original.units),
        "DEGIRO: Originalbeträge, Datum, Typ und geordnete Betragskomponenten \(description)")
      let security = booking.securityId.flatMap { securities[$0] }
      var securityName = original.securityName
      if original.securityName == nil, original.isin != nil, let printed = printedADRNames[file] {
        try require(["FEES", "FEES_REFUND"].contains(original.type) && original.note?.contains("ADR/GDR") == true,
                    "DEGIRO: Namensabweichung auf dokumentierte ADR-Gebühr begrenzen \(description)")
        securityName = printed
        observedADRName = true
        totalADRNames += 1
        assertions += 1
      }
      try require(
        security?.isin == original.isin && security?.wkn == original.wkn
          && security?.currency == original.securityCurrency && security?.name == securityName,
        "DEGIRO: Wertpapieridentität \(description)")
      if let pair = booking.crossEntryId {
        let members = pairs[pair] ?? []
        let cash = members.first { $0.ownerType == "account" }
        try require(
          members.count == 2 && ["BUY", "SELL"].contains(booking.type)
            && booking.ownerType == "portfolio" && booking.ownerId == context.portfolioId
            && cash?.ownerId == context.accountId && cash?.type == booking.type
            && cash?.amount == booking.amount && cash?.currency == booking.currency
            && cash?.date == booking.date && cash?.securityId == booking.securityId
            && cash?.shares == "0" && cash?.units.isEmpty == true,
          "DEGIRO: Atomare Konto-/Depot-Gegenbuchung \(description)")
      } else {
        let delivery = booking.type == "DELIVERY_OUTBOUND"
        try require(
          !["BUY", "SELL"].contains(booking.type)
            && booking.ownerType == (delivery ? "portfolio" : "account")
            && booking.ownerId == (delivery ? context.portfolioId : context.accountId),
          "DEGIRO: Richtige Buchungsseite \(description)")
      }
      assertions += 3
      totalBookings += 1
      totalUnits += booking.units.count
    }
    if !observedADRName { exactFixtures += 1 }
    matchedFixtures += 1

    let accountCurrency = result.transactions.first { $0.ownerType == "account" }?.currency ?? "EUR"
    let document = PortfolioDocument(
      baseCurrency: accountCurrency, securities: result.securities,
      accounts: [Account(id: "cash", name: "Testkonto", currency: accountCurrency)],
      portfolios: [Portfolio(id: "depot", name: "Testdepot", referenceAccountId: "cash")],
      transactions: result.transactions)
    let reread: PortfolioDocument
    do {
      reread = try parsePortfolioXML(exportPortfolioXML(document))
    } catch {
      throw CheckFailure(description: "DEGIRO: XML-Rundlauf \(file): \(error)")
    }
    try require(
      reread.transactions.count == result.transactions.count
        && pairMembership(reread.transactions) == pairMembership(result.transactions)
        && zip(orderedBookings(reread.transactions), orderedBookings(result.transactions)).allSatisfy {
          lhs, rhs in
          lhs.id == rhs.id && lhs.ownerType == rhs.ownerType && lhs.ownerId == rhs.ownerId
            && lhs.type == rhs.type && lhs.date == rhs.date && lhs.currency == rhs.currency
            && equals(lhs.amount, rhs.amount) && equals(lhs.shares, rhs.shares)
            && lhs.securityId == rhs.securityId && lhs.note == rhs.note && lhs.exDate == rhs.exDate
            && lhs.units == rhs.units
        },
      "DEGIRO: XML-Buchungen, Gegenbuchungen und Betragskomponenten \(file)")
    try require(
      reread.securities.count == result.securities.count
        && reread.securities.allSatisfy { item in
          guard let previous = securities[item.id] else { return false }
          return previous.name == item.name && previous.isin == item.isin
            && previous.wkn == item.wkn && previous.currency == item.currency
        },
      "DEGIRO: XML-Wertpapieridentitäten \(file)")
    assertions += 2
  }
  try require(
    exactFixtures == 61 && matchedFixtures == 64 && totalBookings == 1557 && totalUnits == 1909
      && totalADRNames == 4,
    "DEGIRO: Erwartete Originalabdeckung")
  assertions += 1

  let trade = try input("Transaktionsuebersicht01.txt")
  let broken = try input("Kontoauszug08.txt")
  let batch = parsePDFBatch([
    PDFImportInput(id: "valid", filename: "Handel.pdf", text: trade),
    PDFImportInput(id: "protected", filename: "Storno.pdf", text: broken),
  ], context: context)
  let all = assembleImportBatch(batch, including: ["valid", "protected"])
  let selected = assembleImportBatch(batch, including: ["valid"])
  try require(
    all.preview.errors.count == 1 && all.preview.errors[0].hasPrefix("Storno.pdf: DEGIRO:")
      && selected.preview.errors.isEmpty && !selected.preview.transactions.isEmpty
      && Set(selected.transactionFileIds.values) == ["valid"],
    "DEGIRO: Fehlerhafter Stapelbeleg sperrt Übernahme bis zur ausdrücklichen Abwahl")
  assertions += 1
  let duplicate = parsePDFBatch([
    PDFImportInput(id: "first", filename: "Handel.pdf", text: trade),
    PDFImportInput(id: "second", filename: "Handel.pdf", text: trade),
  ], context: context)
  let onlySecond = assembleImportBatch(duplicate, including: ["second"])
  try require(
    duplicate.files.allSatisfy { $0.preview.errors.isEmpty }
      && duplicate.files[1].preview.securities.isEmpty
      && onlySecond.preview.errors.isEmpty && !onlySecond.preview.securities.isEmpty
      && Set(onlySecond.transactionFileIds.values) == ["second"]
      && onlySecond.preview.transactions.count == selected.preview.transactions.count,
    "DEGIRO: Gemeinsame Wertpapieridentitäten und getrennte Dateiauswahl")
  assertions += 1
  for (label, override) in [
    ("Fehlendes Depot", ImportContext(accountId: "cash")),
    ("Falsche Kontowährung", ImportContext(accountId: "cash", portfolioId: "depot", accountCurrency: "CHF")),
    ("Widersprüchliche Stammdaten", ImportContext(
      accountId: "cash", portfolioId: "depot", existingSecurities: [
        Security(id: "old", name: "Test", currency: "USD", isin: "DE000C21EMZ1")
      ])),
  ] {
    let invalid = parsePDFText(trade, context: override)
    try require(
      invalid.source == "DEGIRO" && !invalid.errors.isEmpty
        && invalid.transactions.isEmpty && invalid.securities.isEmpty,
      "DEGIRO: Beleg wird atomar abgewiesen – \(label)")
    assertions += 1
  }
  let truncated = trade.replacingOccurrences(of: "EUR 447,30", with: "EUR unbekannt")
  try require(truncated != trade, "DEGIRO: Negativfall verändert geprüfte Handelszeile")
  let malformed = parsePDFText(truncated, context: context)
  try require(
    malformed.source == "DEGIRO" && !malformed.errors.isEmpty
      && malformed.transactions.isEmpty && malformed.securities.isEmpty,
    "DEGIRO: Defekte Handelszeile verwirft alle Buchungen im Dokument")
  assertions += 2
  let missingIdentifier = try parsePDFText(input("Transaktionsuebersicht16.txt"), context: context)
  try require(
    missingIdentifier.errors.isEmpty && !missingIdentifier.transactions.isEmpty
      && missingIdentifier.warnings.contains { $0.contains("ISIN ausgelassen (3)") },
    "DEGIRO: Vom Original ausgelassene Trades ohne ISIN bleiben als Hinweis sichtbar")
  assertions += 1
  let crlf = trade.replacingOccurrences(of: "\n", with: "\r\n")
  let lineEndings = parsePDFText(crlf, context: context)
  try require(
    lineEndings.source == "DEGIRO" && lineEndings.errors.isEmpty
      && lineEndings.transactions.map(\.amount) == selected.preview.transactions.map(\.amount),
    "DEGIRO: PDF-Zeilenenden ändern den erkannten Beleg nicht")
  assertions += 1
  let longLine = parsePDFText(trade + "\n" + String(repeating: "X", count: 4097), context: context)
  try require(
    longLine.errors.count == 1 && longLine.errors[0].contains("zu lang")
      && longLine.transactions.isEmpty && longLine.securities.isEmpty,
    "DEGIRO: Zu lange Zeile wird vor dem Layoutabgleich abgewiesen")
  assertions += 1
  print("DEGIRO: \(matchedFixtures) Finanzvergleiche, \(protected.count) Schutzfälle, \(assertions) Prüfungen")
  return assertions
}

struct DegiroCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.degiro"
  static func run() async throws -> Int { try runDegiroChecks() }
}
