import ReferenceCases
import Foundation
import PortfolioCore
import PortfolioIO

private struct TradeRepublicCSVOriginal: Decodable {
  struct Booking: Decodable {
    struct Unit: Decodable {
      var type: String
      var currency: String
      var amount: String
      var forexCurrency: String?
      var forexAmount: String?
      var exchangeRate: String?
    }
    var type: String
    var date: String
    var currency: String
    var amount: String
    var shares: String
    var isin: String?
    var ticker: String?
    var securityName: String?
    var securityCurrency: String?
    var note: String?
    var failure: String?
    var units: [Unit]
  }

  struct Skip: Decodable {
    var date: String
    var amount: String
    var currency: String
    var shares: String
    var isin: String?
  }

  struct Sample: Decodable {
    var file: String
    var transactions: [Booking]
    var skippedItems: [Skip]
    var errors: [String]
  }
  var cases: [Sample]
}

private struct TradeRepublicCSVCheckFailure: Error, CustomStringConvertible {
  var description: String
}

func runTradeRepublicCSVChecks() throws -> Int {
  let root = CheckPaths.repository
  let fixtures = ReferenceCase(id: "csv/traderepublic-csv").directory
  let originals = try JSONDecoder().decode(
    TradeRepublicCSVOriginal.self, from: Data(contentsOf: fixtures.appendingPathComponent("original.pp-0.90.0.json")))
  let context = ImportContext(accountId: "cash", portfolioId: "depot", accountCurrency: "EUR")
  var checks = 0
  func check(_ condition: @autoclosure () -> Bool, _ message: String) throws {
    guard condition() else { throw TradeRepublicCSVCheckFailure(description: message) }
    checks += 1
  }

  func decimal(_ value: String?) -> Decimal? {
    value.flatMap { Decimal(string: $0, locale: Locale(identifier: "en_US_POSIX")) }
  }

  func originalDate(_ date: String) -> String { date.count == 16 ? date + ":00" : date }

  try check(originals.cases.count == 6, "Trade-Republic-CSV: sechs öffentliche Originalexporte erwartet")
  for sample in originals.cases {
    let data = try Data(contentsOf: fixtures.appendingPathComponent(sample.file))
    let result = parseTradeRepublicCSV(data, filename: sample.file, context: context)
    let expected = sample.transactions.filter { $0.failure == nil }
    let failures = sample.transactions.count - expected.count
    let observed = result.transactions.filter { $0.ownerType != "account" || $0.crossEntryId == nil }
    try check(sample.errors.isEmpty && result.errors.count == failures,
              "Trade-Republic-CSV \(sample.file): \(result.errors)")
    try check(observed.count == expected.count,
              "Trade-Republic-CSV \(sample.file): \(observed.count)/\(expected.count) Buchungen")
    if sample.file == "TransactionExport01.csv" {
      try check(result.errors.first?.contains("Aktiensplit") == true,
                "Trade-Republic-CSV: Split ist ausdrücklich geschützt")
    }
    if sample.file == "TransactionExport04.csv" {
      try check(result.errors.count == 4 && result.errors.allSatisfy { $0.contains("ursprüngliche Dividende") },
                "Trade-Republic-CSV: Fehler für jede unzuordenbare Dividendenkorrektur")
    }
    let securities = Dictionary(uniqueKeysWithValues: result.securities.map { ($0.id, $0) })
    for (index, pair) in zip(observed, expected).enumerated() {
      let (row, original) = pair
      let tag = "Trade-Republic-CSV \(sample.file) Originalbuchung \(index + 1)"
      try check(row.type == original.type && row.currency == original.currency
                && row.date == originalDate(original.date)
                && decimal(row.amount).map { $0 * 100 } == decimal(original.amount)
                && decimal(row.shares).map { $0 * 100_000_000 } == decimal(original.shares)
                && (row.note ?? "") == (original.note ?? ""),
                "\(tag) · Betrag, Stückzahl, Datum, Art oder Notiz · \(row.type) \(row.date)")
      let security = row.securityId.flatMap { securities[$0] }
      try check(security?.isin == original.isin && security?.ticker == original.ticker
                && security?.currency == original.securityCurrency && security?.name == original.securityName,
                "\(tag) · Wertpapier")
      try check(row.units.count == original.units.count && zip(row.units, original.units).allSatisfy { native, expected in
        native.type == expected.type && native.currency == expected.currency
          && decimal(native.amount).map { $0 * 100 } == decimal(expected.amount)
          && native.forexCurrency == expected.forexCurrency
          && decimal(native.forexAmount).map { $0 * 100 } == decimal(expected.forexAmount)
          && decimal(native.exchangeRate) == decimal(expected.exchangeRate)
      }, "\(tag) · geordnete Gebühren-, Steuer- und FX-Einheiten")
      if let id = row.crossEntryId {
        let peer = result.transactions.first { $0.crossEntryId == id && $0.ownerType == "account" }
        try check(row.ownerType == "portfolio" && row.ownerId == "depot"
                  && peer?.ownerId == "cash" && peer?.date == row.date && peer?.amount == row.amount
                  && peer?.currency == row.currency && peer?.shares == "0" && peer?.units.isEmpty == true,
                  "\(tag) · Konto-/Depotgegenbuchung")
      }
    }
    let skips = result.skippedItems ?? []
    try check(skips.count == sample.skippedItems.count && zip(skips, sample.skippedItems).allSatisfy { native, expected in
      native.date == originalDate(expected.date) && native.currency == expected.currency
        && decimal(native.amount).map { $0 * 100 } == decimal(expected.amount)
        && decimal(native.shares).map { $0 * 100_000_000 } == decimal(expected.shares)
        && native.isin == expected.isin && native.sourceFilename == sample.file
    }, "Trade-Republic-CSV \(sample.file): sichtbare Informationszeilen")
    if result.errors.isEmpty {
      let portfolio = PortfolioDocument(
        securities: result.securities,
        accounts: [Account(id: "cash", name: "Konto", currency: "EUR")],
        portfolios: [Portfolio(id: "depot", name: "Depot", referenceAccountId: "cash")],
        transactions: result.transactions)
      let restored = try parsePortfolioXML(exportPortfolioXML(portfolio))
      let dates = Dictionary(uniqueKeysWithValues: restored.transactions.map { ($0.id, $0.date) })
      try check(result.transactions.count == dates.count && result.transactions.allSatisfy { dates[$0.id] == $0.date },
                "Trade-Republic-CSV \(sample.file): XML erhält Sekundenbruchteile")
    }
  }

  let header = "datetime,category,type,amount,currency,transaction_id,description\n"
  let input = header
    + "2026-03-06T10:00:00Z,CASH,CUSTOMER_INPAYMENT,20,EUR,one,\"Beleg, Überweisung\"\n"
    + "2026-03-06T10:01:00Z,CASH,NEUER_TYP,5,EUR,two,Unbekannt"
  let unknown = parseTradeRepublicCSV(Data(input.utf8), filename: "synthetisch.csv", context: context)
  try check(unknown.transactions.first?.note == "Beleg, Überweisung" && unknown.errors.count == 1
            && unknown.errors[0].contains("NEUER_TYP"), "Trade-Republic-CSV: unbekannte Zeile blockiert Vorschau")
  let duplicate = header
    + "2026-03-06T10:00:00Z,CASH,CUSTOMER_INPAYMENT,20,EUR,one,Erste\n"
    + "2026-03-06T10:01:00Z,CASH,CUSTOMER_INPAYMENT,20,EUR,one,Zweite"
  let duplicatePreview = parseTradeRepublicCSV(Data(duplicate.utf8), filename: "synthetisch.csv", context: context)
  try check(duplicatePreview.transactions.count == 1 && duplicatePreview.errors.count == 1,
            "Trade-Republic-CSV: doppelte Transaktionskennung blockiert Vorschau")
  let wrongCurrency = parseTradeRepublicCSV(Data(duplicate.utf8), filename: "synthetisch.csv",
                                            context: .init(accountId: "cash", accountCurrency: "USD"))
  try check(wrongCurrency.transactions.isEmpty && !wrongCurrency.errors.isEmpty,
            "Trade-Republic-CSV: Kontowährung geprüft")
  return checks
}

struct TradeRepublicCSVCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.csv.traderepubliccsv"
  static func run() async throws -> Int { try runTradeRepublicCSVChecks() }
}
