import ReferenceCases
import Foundation
import PortfolioCore
import PortfolioIO

private struct DABOriginalCorpus: Decodable {
  let cases: [DABOriginalCase]
}

private struct DABOriginalCase: Decodable {
  struct Booking: Decodable {
    struct Unit: Decodable {
      let type: String
      let currency: String
      let amount: String
      let forexCurrency: String?
      let forexAmount: String?
      let exchangeRate: String?
    }
    let type: String
    let date: String
    let currency: String
    let amount: String
    let shares: String
    let source: String
    let note: String?
    let exDate: String?
    let isin: String?
    let wkn: String?
    let securityCurrency: String?
    let securityName: String?
    let units: [Unit]
    let failure: String?
  }
  let file: String
  let transactions: [Booking]
  let errors: [String]
}

private struct DABCheckError: Error, CustomStringConvertible {
  let description: String
}

func runDABChecks(
  reference: URL? = nil
) throws -> Int {
  func resource(_ label: String) -> URL {
    reference?.appendingPathComponent(label) ?? ReferenceCase.resolve(label)
  }
  let oracle = try JSONDecoder().decode(
    DABOriginalCorpus.self,
    from: Data(contentsOf: resource("dab.pp-0.90.0.json")))
  let protected: [String: String] = [
    "Dividende02.txt": "Ertrag pro Stück", "Dividende05.txt": "Ertrag pro Stück",
    "Dividende10.txt": "Ertrag pro Stück", "Kauf02.txt": "Kurswert, Kosten",
    "Kauf11.txt": "Kurswert, Kosten",
  ]
  let originalFailures: [String: String] = [
    "Ausbuchung01.txt": "Freie Lieferung",
    "Kontoumsaetze09.txt": "separate Ginmon-Gebührenrechnung",
    "Kontoumsaetze11.txt": "Wertpapiergeschäft",
    "Kontoumsaetze12.txt": "Wertpapiergeschäft",
    "Split01.txt": "Aktiensplit",
  ]
  let context = ImportContext(accountId: "cash", portfolioId: "depot")
  var count = 0
  func check(_ condition: @autoclosure () throws -> Bool, _ message: String) throws {
    guard try condition() else { throw DABCheckError(description: message) }
    count += 1
  }
  func input(_ name: String) throws -> String {
    String(
      decoding: try Data(contentsOf: resource("dab/" + name)),
      as: UTF8.self)
  }
  func decimal(_ text: String?) -> Decimal? {
    text.flatMap { Decimal(string: $0, locale: Locale(identifier: "en_US_POSIX")) }
  }
  func date(_ value: String?) -> String? { value.map { $0.count == 16 ? $0 + ":00" : $0 } }
  func unit(_ observed: TransactionUnit, _ original: DABOriginalCase.Booking.Unit) -> Bool {
    observed.type == original.type && observed.currency == original.currency
      && decimal(observed.amount).map { $0 * 100 } == decimal(original.amount)
      && observed.forexCurrency == original.forexCurrency
      && decimal(observed.forexAmount).map { $0 * 100 } == decimal(original.forexAmount)
      && decimal(observed.exchangeRate) == decimal(original.exchangeRate)
  }
  func rejected(_ result: ImportPreview, matching: String? = nil) -> Bool {
    !result.errors.isEmpty && result.transactions.isEmpty && result.securities.isEmpty
      && (result.skippedItems ?? []).isEmpty
      && (matching.map { keyword in result.errors.contains { $0.contains(keyword) } } ?? true)
  }

  try check(oracle.cases.count == 65, "DAB-Korpus muss alle 65 öffentlichen Belege enthalten")
  let failed = oracle.cases.filter { $0.transactions.contains { $0.failure != nil } }
  try check(Set(failed.map(\.file)) == Set(originalFailures.keys), "DAB-Originalfälle mit Buchungsfehler")
  for sample in oracle.cases {
    let result = parsePDFText(try input(sample.file), context: context)
    try check(result.source == "DAB Bank / BNP Paribas S.A.", "DAB-Erkennung: \(sample.file)")
    if let reason = originalFailures[sample.file] ?? protected[sample.file] {
      try check(rejected(result, matching: reason), "DAB-Schutz: \(sample.file) · \(result.errors)")
      continue
    }
    let observed = result.transactions.filter {
      $0.ownerType != "account" || $0.crossEntryId == nil
    }
    try check(
      sample.errors.isEmpty && result.errors.isEmpty && (result.skippedItems ?? []).isEmpty
        && observed.count == sample.transactions.count,
      "DAB-Originalanzahl: \(sample.file) · \(result.errors)")
    let securities = Dictionary(uniqueKeysWithValues: result.securities.map { ($0.id, $0) })
    for (tx, expected) in zip(observed, sample.transactions) {
      try check(
        tx.type == expected.type && tx.date == date(expected.date)
          && tx.currency == expected.currency
          && decimal(tx.amount).map { $0 * 100 } == decimal(expected.amount)
          && decimal(tx.shares).map { $0 * 100_000_000 } == decimal(expected.shares),
        "DAB-Buchungswerte: \(sample.file) · \(tx.type)")
      let note = expected.note == "Abrechnungs-Nr. " ? "Abrechnungs-Nr." : expected.note
      try check(
        tx.note == note && tx.exDate == date(expected.exDate)
          && tx.units.count == expected.units.count
          && zip(tx.units, expected.units).allSatisfy(unit),
        "DAB-Einheiten, Notiz und Ex-Datum: \(sample.file) · \(tx.type)")
      let security = tx.securityId.flatMap { securities[$0] }
      try check(
        security?.isin == expected.isin && security?.wkn == expected.wkn
          && security?.currency == expected.securityCurrency
          && security?.name == expected.securityName,
        "DAB-Originalwertpapier: \(sample.file) · \(tx.type)")
      if let pair = tx.crossEntryId {
        let cash = result.transactions.filter {
          $0.crossEntryId == pair && $0.ownerType == "account"
        }
        try check(
          tx.ownerId == "depot" && cash.count == 1 && cash[0].ownerId == "cash"
            && cash[0].type == tx.type && cash[0].date == tx.date && cash[0].amount == tx.amount
            && cash[0].currency == tx.currency && cash[0].securityId == tx.securityId
            && cash[0].shares == "0" && cash[0].units.isEmpty,
          "DAB-Paarinvariante: \(sample.file)")
      }
    }
    let document = PortfolioDocument(
      securities: result.securities,
      accounts: [Account(id: "cash", name: "Konto", currency: observed.first?.currency ?? "EUR")],
      portfolios: [Portfolio(id: "depot", name: "Depot", referenceAccountId: "cash")],
      transactions: result.transactions)
    let reread: PortfolioDocument
    do {
      reread = try parsePortfolioXML(exportPortfolioXML(document))
    } catch {
      throw DABCheckError(
        description: "DAB-XML-Rundlauf: \(sample.file) · \(error.localizedDescription)")
    }
    let byID = Dictionary(uniqueKeysWithValues: reread.transactions.map { ($0.id, $0) })
    try check(
      reread.transactions.count == result.transactions.count
        && result.transactions.allSatisfy { tx in
          guard let saved = byID[tx.id] else { return false }
          let originalPair = tx.crossEntryId.map { group in
            Set(result.transactions.filter { $0.crossEntryId == group }.map(\.id))
          }
          let savedPair = saved.crossEntryId.map { group in
            Set(reread.transactions.filter { $0.crossEntryId == group }.map(\.id))
          }
          return saved.type == tx.type && saved.ownerId == tx.ownerId
            && saved.ownerType == tx.ownerType
            && saved.date == tx.date && saved.amount == tx.amount && saved.shares == tx.shares
            && saved.currency == tx.currency && saved.securityId == tx.securityId
            && savedPair == originalPair && saved.units == tx.units
            && saved.note == tx.note && saved.exDate == tx.exDate
        },
      "DAB-XML-Rundlauf: \(sample.file)")
  }

  let consorsOrder = """
    ORDERABRECHNUNG
    Machen Sie Ihre Einwendungen in Textform geltend, genügt die Absendung an die Consorsbank.
    BNP Paribas Wealth Management ist ein Geschäftsbereich der BNP Paribas S.A. Niederlassung Deutschland.
    """
  try check(
    parsePDFText(consorsOrder, context: context).source == "Consorsbank",
    "Gemeinsamer BNP-Absender übernimmt keine Consors-Orderabrechnung")

  let trade = try input("Kauf06.txt")
  let forex = try input("Kauf08.txt")
  let batch = parsePDFBatch(
    [
      .init(id: "trade", filename: "DAB-Handel.pdf", text: forex),
      .init(id: "bad", filename: "DAB-Widerspruch.pdf", text: try input("Kauf02.txt")),
    ], context: context)
  let selected = assembleImportBatch(batch, including: ["trade"])
  try check(
    selected.preview.errors.isEmpty && selected.preview.transactions.count == 2
      && selected.preview.transactions.allSatisfy {
        selected.transactionSourceFileIds[$0.id] == ["trade"]
      },
    "DAB-Stapelimport hält beide Seiten und ihre Originaldatei zusammen")
  try check(
    !assembleImportBatch(batch, including: ["trade", "bad"]).preview.errors.isEmpty,
    "DAB-Stapelimport sperrt ausgewählten Fehlerbeleg")

  func reject(
    _ text: String, _ label: String, context supplied: ImportContext? = nil, reason: String? = nil
  ) throws {
    try check(
      rejected(parsePDFText(text, context: supplied ?? context), matching: reason),
      "DAB atomar: \(label)")
  }
  try reject(trade + "\nStornoabrechnung\n", "Storno", reason: "Storno")
  try reject(trade + "\nConsorsbank\n", "zweiter Bankabsender", reason: "Gemischte Bankabsender")
  try reject(
    trade.replacingOccurrences(
      of: "BNP Paribas S.A. Niederlassung Deutschland", with: "Andere Bank"),
    "fehlender Absender")
  try reject(
    trade.replacingOccurrences(of: "1.381,58", with: "1.381,59"), "abweichende Kontobuchung")
  try reject(
    trade.replacingOccurrences(
      of: "Registrierungsspesen EUR 0,58-",
      with: "Registrierungsspesen EUR 0,58-\nHandelszeit 14:15* Registrierungsspesen EUR 0,58-"),
    "doppelte Gebühr", reason: "mehrfach")
  try reject(trade, "kein Depot", context: .init(accountId: "cash"))
  try reject(
    trade, "andere Kontowährung",
    context: .init(accountId: "cash", portfolioId: "depot", accountCurrency: "USD"))
  try reject(
    trade, "andere Bestandswährung",
    context: .init(
      accountId: "cash", portfolioId: "depot",
      existingSecurities: [
        Security(id: "existing", name: "Bekannt", currency: "USD", isin: "DE0005810055")
      ]))
  try reject(forex.replacingOccurrences(of: "1,22468", with: "0,00000"), "Nullkurs")
  try reject(forex.replacingOccurrences(of: "1,22468", with: "1,32468"), "abweichender Kurswert")
  let multiple = try input("MultipleKaufVerkauf01.txt")
  try reject(
    multiple.replacingOccurrences(of: "565,10", with: "565,11"),
    "Fehler im letzten Handelsabschnitt")
  let statement = try input("Kontoumsaetze10.txt")
  try reject(
    statement.replacingOccurrences(
      of: "Neuer Kontostand: EUR 0,32+", with: "Neuer Kontostand: EUR 0,31+"),
    "abweichender Kontostand", reason: "Kontoständen")
  let tax = try input("Vorabpauschale01.txt")
  try reject(tax.replacingOccurrences(of: "EUR 11,43", with: "EUR 0,00"), "unbelegte Nullsteuer")
  let refund = try input("Verkauf02.txt")
  try reject(
    refund.replacingOccurrences(of: "EUR 90,09", with: "EUR 90,10"), "abweichende Erstattung")
  return count
}

struct DABCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.dab"
  static func run() async throws -> Int { try runDABChecks() }
}
