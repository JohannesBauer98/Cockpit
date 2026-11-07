import Foundation
import PortfolioCore
import PortfolioIO

func runPostfinanceChecks() throws -> Int {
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
    let isin: String?
    let wkn: String?
    let ticker: String?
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
    ProcessInfo.processInfo.environment["POSTFINANCE_REFERENCE_ROOT"]
    .map { URL(fileURLWithPath: $0) }
    ?? CheckPaths.repository.appendingPathComponent("reference/postfinance")
  let report = try JSONDecoder().decode(
    Report.self,
    from: Data(contentsOf: root.appendingPathComponent("postfinance.pp-0.90.0.json")))
  let mixedReport = try JSONDecoder().decode(
    Report.self,
    from: Data(contentsOf: root.appendingPathComponent("account-mixed.pp-0.90.0.json")))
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
    "Kontoauszug01.txt": "Seitenfolge",
    "Kontoauszug03.txt": "Zwischensaldo",
    "Kontoauszug04.txt": "Seitenfolge",
    "Kontoauszug06.txt": "Seitenfolge",
    "Kontoauszug7MitPFPay.txt": "Endsaldo",
  ]
  var checks = 0
  var failures: [String] = []
  for sample in report.cases.filter({ $0.file != "Kontoauszug05MitTwintKauf.txt" }) + mixedReport.cases {
    do {
      let currency = sample.transactions.first?.currency ?? "EUR"
      let context = ImportContext(accountId: "a", portfolioId: "p", accountCurrency: currency)
      let raw = try fixture(sample.file)
      var preview = parsePDFText(raw, context: context)
      if let reason = protectedStatements[sample.file] {
        try require(
          preview.source == "PostFinance AG"
            && preview.errors.contains(where: { $0.contains(reason) })
            && preview.transactions.isEmpty && preview.securities.isEmpty,
          "Schutzfall: \(preview.source) \(preview.errors)")
        checks += 1
        // Synthetically completed statements exercise the card layouts.
        switch sample.file {
        case "Kontoauszug06.txt":
          let complete =
            raw.replacingOccurrences(of: "Seite: 1 / 6", with: "Seite: 1 / 1")
            + "\n31.01.25 Kontostand 444.05\n"
          preview = parsePDFText(complete, context: context)
        case "Kontoauszug7MitPFPay.txt":
          preview = parsePDFText(raw + "\n31.03.26 Kontostand 40.00\n", context: context)
        default:
          continue
        }
      }
      let bookings = preview.transactions.filter {
        $0.ownerType == "portfolio" || $0.crossEntryId == nil
      }
      try require(
        preview.source == "PostFinance AG" && preview.errors.isEmpty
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
            && actual.note == expected.note.flatMap({ $0.isEmpty ? nil : $0 }),
          "Datum oder Notiz: \(actual.date), \(actual.exDate ?? "") \(actual.note ?? "")")
        try require(
          security?.isin == expected.isin && security?.wkn == expected.wkn
            && security?.name == expected.securityName
            && security?.currency == expected.securityCurrency
            && security?.ticker == expected.ticker,
          "Wertpapier: \(security?.name ?? ""), \(security?.currency ?? "") \(security?.ticker ?? "")"
        )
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

  let twint = """
    PostFinance AG
    Privatkonto Seite: 1 / 1
    Kontoauszug 01.12.2024 - 31.12.2024 Datum: 01.01.2025
    Kontonummer 00-00000-0 CHF
    Datum Text Gutschrift Lastschrift Valuta Saldo
    30.11.24 Kontostand 7 790.97
    15.12.24 TWINT KAUF/DIENSTLEISTUNG VOM  21.00 15.12.24 7 769.97
    15.12.2024
    31.12.24 Kontostand 7 769.97
    """
  let twintPreview = parsePDFText(
    twint, context: ImportContext(accountId: "a", portfolioId: "p", accountCurrency: "CHF"))
  let expectedTwint = report.cases.first { $0.file == "Kontoauszug05MitTwintKauf.txt" }?
    .transactions.first { $0.note == "TWINT Kauf/Dienstleistung" }
  try require(
    twintPreview.errors.isEmpty && twintPreview.transactions.count == 1
      && twintPreview.transactions.first?.type == expectedTwint?.type
      && twintPreview.transactions.first?.date == date(expectedTwint?.date)
      && twintPreview.transactions.first.flatMap { scaled($0.amount, by: 100) }
        == expectedTwint?.amount
      && twintPreview.transactions.first?.note == expectedTwint?.note,
    "Saldierte TWINT-Kartenbewegung")
  checks += 1

  let buy = try fixture("Kauf03.txt")
  let dividend = try fixture("Dividende01.txt")
  let statement = try fixture("Kontoauszug02.txt")
  let interest = try fixture("Zinsabschluss02.txt")
  let mixed = try fixture("Kontoauszug05MitTwintKauf.txt")
  let mixedPreview = parsePDFText(mixed, context: ImportContext(accountId: "a", accountCurrency: "CHF"))
  try require(mixedPreview.errors.isEmpty && mixedPreview.transactions.count == 27
    && mixedPreview.securities.isEmpty && (mixedPreview.skippedItems ?? []).isEmpty
    && mixedPreview.warnings.contains { $0.contains("3 securities cash rows") && $0.contains("-100.37 CHF") },
    "A mixed PostFinance account statement reconciles every cash row, imports the original 27 bookings and discloses separate securities statements")
  checks += 1
  for (before, after) in [("NETTOAUSSCHÜTTUNG 16.35", "NETTOAUSSCHÜTTUNG 16.36"),
                          ("FONDSANTEILEN 16.39", "FONDSANTEILEN 17.39"),
                          ("Total 8 982.15 11 200.90", "Total 8 982.16 11 200.90"),
                          ("ISIN LU0245329841", "Missing security reference"),
                          ("31.12.24 Kontostand 5 780.67", "31.12.24 Kontostand 5 780.68"),
                          ("ZINSABSCHLUSS 01.01.2024 -  0.00 31.12.24 \n31.12.2024", "ZINSABSCHLUSS 01.01.2024 -  0.00 31.12.24 \nMissing period end")] {
    let changed = mixed.replacingOccurrences(of: before, with: after)
    let rejected = parsePDFText(changed, context: ImportContext(accountId: "a", accountCurrency: "CHF"))
    try require(changed != mixed && !rejected.errors.isEmpty && rejected.transactions.isEmpty && rejected.securities.isEmpty,
                "Mixed PostFinance cash statements reject conflicting rows, totals, identities or period details atomically")
    checks += 1
  }
  let invalid = [
    buy.replacingOccurrences(of: "1.08279", with: "1.10279"),
    buy.replacingOccurrences(of: "Lasten", with: "Gunsten"),
    dividend.replacingOccurrences(of: "EUR 3.69", with: "USD 3.69"),
    statement.replacingOccurrences(of: "30 000.00", with: "30 000.01"),
    interest.replacingOccurrences(of: "40.83", with: "42.83"),
  ]
  for raw in invalid {
    let preview = parsePDFText(
      raw, context: ImportContext(accountId: "a", portfolioId: "p", accountCurrency: nil))
    try require(
      !preview.errors.isEmpty && preview.transactions.isEmpty && preview.securities.isEmpty,
      "Postfinance: widersprüchlichen Beleg atomar ablehnen")
    checks += 1
  }
  return checks
}

struct PostfinanceCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.postfinance"
  static func run() async throws -> Int { try runPostfinanceChecks() }
}
