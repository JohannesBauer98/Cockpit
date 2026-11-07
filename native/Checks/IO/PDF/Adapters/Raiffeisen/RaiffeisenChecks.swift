import Foundation
import PortfolioCore
import PortfolioIO

func runRaiffeisenChecks() throws -> Int {
  struct Report: Decodable { let cases: [Sample] }
  struct Sample: Decodable {
    let file: String
    let errors: [String]
    let transactions: [Booking]
  }
  struct Booking: Decodable {
    let type: String
    let date: String
    let currency: String
    let amount: String
    let shares: String
    let note: String?
    let exDate: String?
    let failure: String?
    let isin: String?
    let wkn: String?
    let securityName: String?
    let securityCurrency: String?
    let units: [Unit]
  }
  struct Unit: Decodable {
    let type: String
    let currency: String
    let amount: String
    let forexCurrency: String?
    let forexAmount: String?
    let exchangeRate: String?
  }

  let root =
    ProcessInfo.processInfo.environment["RAIFFEISEN_REFERENCE_ROOT"]
    .map { URL(fileURLWithPath: $0) }
    ?? CheckPaths.repository.appendingPathComponent("reference/raiffeisenbankgruppe")
  let report = try JSONDecoder().decode(
    Report.self,
    from: Data(contentsOf: root.appendingPathComponent("raiffeisenbankgruppe.pp-0.90.0.json")))
  func fixture(_ name: String) throws -> String {
    String(
      decoding: try Data(contentsOf: root.appendingPathComponent("fixtures/" + name)), as: UTF8.self
    )
  }
  func scaled(_ amount: String, by factor: Decimal) -> String? {
    Decimal(string: amount, locale: Locale(identifier: "en_US_POSIX"))
      .map { NSDecimalNumber(decimal: $0 * factor).stringValue }
  }
  func date(_ date: String?) -> String? {
    date.map { $0.count == 16 ? $0 + ":00" : $0 }
  }

  let protectedStatements = [
    "Kontoauszug01.txt": "nicht zugeordnete Buchungsart",
    "Kontoauszug02.txt": "stimmen nicht mit dem Kontostand überein",
    "Kontoauszug07.txt": "stimmen nicht mit dem Kontostand überein",
    "Kontoauszug08.txt": "Seitenfolge ist nicht eindeutig",
    "Kontoauszug09.txt": "Kontonummer",
  ]
  var checks = 0
  var failures: [String] = []
  for sample in report.cases {
    do {
      let currency = sample.transactions.first?.currency ?? "EUR"
      let context = ImportContext(accountId: "a", portfolioId: "p", accountCurrency: currency)
      let raw = try fixture(sample.file)
      var preview = parsePDFText(raw, context: context)
      let protectedReason =
        protectedStatements[sample.file]
        ?? (sample.transactions.contains(where: { $0.failure != nil }) ? "Kapitalmaßnahme" : nil)
      if let reason = protectedReason {
        try require(
          preview.source == "Raiffeisenbank Bankgruppe"
            && preview.errors.contains(where: { $0.contains(reason) })
            && preview.transactions.isEmpty && preview.securities.isEmpty,
          "Schutzfall: \(preview.source) \(preview.errors)")
        checks += 1
        // The original documents remain blocked. The variant check uses
        // synthetically standardized headers and the original transaction data.
        switch sample.file {
        case "Kontoauszug08.txt":
          let renumbered = raw.replacingOccurrences(of: "Blatt  1 von 4", with: "Blatt  1 von 2")
            .replacingOccurrences(of: "Blatt  4 von 4", with: "Blatt  2 von 2")
          preview = parsePDFText(renumbered, context: context)
        case "Kontoauszug09.txt":
          let singleAccount = raw.replacingOccurrences(
            of: "EUR-Konto Kontonummer 2647513", with: "EUR-Konto Kontonummer 1522168")
          preview = parsePDFText(singleAccount, context: context)
        default:
          continue
        }
      }
      let bookings = preview.transactions.filter {
        $0.ownerType == "portfolio" || $0.crossEntryId == nil
      }
      try require(
        preview.source == "Raiffeisenbank Bankgruppe" && preview.errors.isEmpty
          && sample.errors.isEmpty
          && bookings.count == sample.transactions.count,
        "Originalbuchungsanzahl: \(preview.errors)")
      checks += 1
      for (actual, expected) in zip(bookings, sample.transactions) {
        let security = preview.securities.first { $0.id == actual.securityId }
        let financial =
          actual.type == expected.type && actual.currency == expected.currency
          && scaled(actual.amount, by: 100) == expected.amount
          && scaled(actual.shares, by: 100_000_000) == expected.shares
        try require(
          financial,
          "Typ, Betrag oder Stückzahl: \(actual.type), \(actual.amount), \(actual.shares)")
        try require(
          actual.date == date(expected.date) && actual.exDate == date(expected.exDate)
            && actual.note == expected.note,
          "Datum oder Notiz: \(actual.date), \(actual.exDate ?? "") \(actual.note ?? "")")
        try require(
          security?.isin == expected.isin && security?.wkn == expected.wkn
            && security?.name == expected.securityName
            && security?.currency == expected.securityCurrency,
          "Wertpapier: \(security?.name ?? ""), \(security?.currency ?? "")")
        try require(
          actual.units.count == expected.units.count
            && zip(actual.units, expected.units).allSatisfy {
              $0.type == $1.type && $0.currency == $1.currency
                && scaled($0.amount, by: 100) == $1.amount
                && $0.forexCurrency == $1.forexCurrency
                && $0.forexAmount.flatMap { scaled($0, by: 100) } == $1.forexAmount
                && $0.exchangeRate.flatMap { scaled($0, by: 1) }
                  == $1.exchangeRate.flatMap { scaled($0, by: 1) }
            },
          "Original-Units: \(actual.units)")
        checks += 4
        if actual.type == "BUY" || actual.type == "SELL" {
          let cash = preview.transactions.filter {
            $0.crossEntryId == actual.crossEntryId && $0.ownerType == "account"
          }
          try require(
            actual.crossEntryId != nil && cash.count == 1 && cash[0].amount == actual.amount
              && cash[0].currency == actual.currency && cash[0].shares == "0"
              && cash[0].units.isEmpty,
            "Gegenbuchung")
          checks += 1
        }
      }
      let document = PortfolioDocument(
        securities: preview.securities,
        accounts: [Account(id: "a", name: "Konto", currency: currency)],
        portfolios: [Portfolio(id: "p", name: "Depot", referenceAccountId: "a")],
        transactions: preview.transactions)
      let restored = try parsePortfolioXML(exportPortfolioXML(document))
      try require(
        restored.transactions.count == document.transactions.count
          && restored.securities.map(\.wkn) == document.securities.map(\.wkn)
          && zip(
            restored.transactions.sorted { $0.id < $1.id },
            document.transactions.sorted { $0.id < $1.id }
          ).allSatisfy { $0.amount == $1.amount && $0.units == $1.units && $0.exDate == $1.exDate },
        "XML-Rundlauf")
      checks += 1
    } catch {
      failures.append(
        sample.file + ": " + error.localizedDescription + " " + String(describing: error))
    }
  }
  try require(failures.isEmpty, failures.joined(separator: "\n"))

  let buy = try fixture("Kauf04.txt")
  let dividend = try fixture("Dividende15.txt")
  let statement = try fixture("Kontoauszug03.txt")
  let invalid = [
    buy.replacingOccurrences(of: "-1.121,40 EUR", with: "-1.121,50 EUR"),
    buy.replacingOccurrences(of: "1,406 (20.01.2022)", with: "1,410 (20.01.2022)"),
    dividend.replacingOccurrences(of: "122,50 CHF", with: "122,50 USD"),
    statement.replacingOccurrences(of: "Basislastschrift", with: "Unbekannte Buchung"),
    statement.replacingOccurrences(of: "829,30 H", with: "829,31 H"),
  ]
  for raw in invalid {
    let preview = parsePDFText(
      raw, context: ImportContext(accountId: "a", portfolioId: "p", accountCurrency: "EUR"))
    try require(
      !preview.errors.isEmpty && preview.transactions.isEmpty && preview.securities.isEmpty,
      "Raiffeisen: fehlerhafte Währung oder Abrechnung atomar ablehnen")
    checks += 1
  }
  return checks
}

struct RaiffeisenCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.raiffeisen"
  static func run() async throws -> Int { try runRaiffeisenChecks() }
}
