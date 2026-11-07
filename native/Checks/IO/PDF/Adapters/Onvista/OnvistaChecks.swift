import Foundation
import PortfolioCore
import PortfolioIO

func runOnvistaChecks() throws -> Int {
  let root =
    ProcessInfo.processInfo.environment["ONVISTA_REFERENCE_ROOT"].map { URL(fileURLWithPath: $0) }
    ?? CheckPaths.repository.appendingPathComponent("reference/onvista")
  let oracle =
    try JSONSerialization.jsonObject(
      with: Data(contentsOf: root.appendingPathComponent("onvista.pp-0.90.0.json")))
    as! [String: Any]
  let cases = oracle["cases"] as! [[String: Any]]
  let protected: Set<String> = [
    "DividendeStorno01.txt", "DividendeWithOutbondDelivery01.txt", "EinbuchungVonRechten01.txt",
    "FreieLieferung01.txt", "FreierErhalt01.txt", "Fusion01.txt", "Kapitalerhoehung01.txt",
    "Kapitalherabsetzung01.txt", "Kapitalherabsetzung02.txt", "Kontoauszug14.txt",
    "Kontoauszug16.txt", "Split01.txt", "Umtausch01.txt", "Umtausch02.txt", "Umtausch03.txt",
    "Umtausch04.txt",
  ]
  func input(_ name: String) throws -> String {
    String(
      decoding: try Data(contentsOf: root.appendingPathComponent("fixtures/" + name)), as: UTF8.self
    )
  }
  func value(_ s: String, _ scale: Decimal = 1) -> String {
    NSDecimalNumber(decimal: Decimal(string: s)! * scale).stringValue
  }
  func datetime(_ s: String?) -> String? { s.map { $0.count == 16 ? $0 + ":00" : $0 } }
  func units(_ rows: [[String: Any]]) -> [[String]] {
    rows.map { row in
      ["type", "currency", "amount", "forexCurrency", "forexAmount", "exchangeRate"].map { key in
        let raw = row[key] as? String ?? ""
        return key == "exchangeRate" && !raw.isEmpty ? value(raw) : raw
      }
    }
  }
  func onvistaOriginalUnits(_ tx: Transaction) -> [[String: Any]] {
    tx.units.map { u in
      var row: [String: Any] = [
        "type": u.type, "currency": u.currency, "amount": value(u.amount, 100),
      ]
      if let x = u.forexCurrency { row["forexCurrency"] = x }
      if let x = u.forexAmount { row["forexAmount"] = value(x, 100) }
      if let x = u.exchangeRate { row["exchangeRate"] = x }
      return row
    }
  }
  let context = ImportContext(accountId: "a", portfolioId: "p")
  var count = 0
  for c in cases {
    let name = c["file"] as! String
    let result = try parsePDFText(input(name), context: context)
    if protected.contains(name) {
      try require(
        !result.errors.isEmpty && result.transactions.isEmpty && result.securities.isEmpty
          && (result.skippedItems ?? []).isEmpty, "Onvista protected contradiction \(name)")
      count += 1
      continue
    }
    let original = c["transactions"] as! [[String: Any]]
    let originalSkips = c["skippedItems"] as! [[String: Any]]
    let txs = result.transactions.filter { $0.ownerType != "account" || $0.crossEntryId == nil }
    try require(
      result.errors.isEmpty && (c["errors"] as! [String]).isEmpty && txs.count == original.count
        && (result.skippedItems ?? []).count == originalSkips.count,
      "Onvista counts/errors \(name): \(result.errors), \(txs.count)/\(original.count), skips\((result.skippedItems ?? []).count)/\(originalSkips.count)"
    )
    for (tx, ref) in zip(txs, original) {
      try require(
        tx.type == ref["type"] as? String && tx.date == datetime(ref["date"] as? String)
          && tx.currency == ref["currency"] as? String
          && value(tx.amount, 100) == ref["amount"] as? String
          && value(tx.shares, 100_000_000) == ref["shares"] as? String,
        "Onvista exact original financial fields \(name)")
      try require(
        tx.note == ((ref["note"] as? String).flatMap { $0.isEmpty ? nil : $0 })
          && tx.exDate == datetime(ref["exDate"] as? String)
          && units(onvistaOriginalUnits(tx)) == units(ref["units"] as! [[String: Any]]),
        "Onvista exact ordered units/note/ex-date \(name)")
      let security = result.securities.first { $0.id == tx.securityId }
      try require(
        security?.isin == ref["isin"] as? String && security?.wkn == ref["wkn"] as? String
          && security?.currency == ref["securityCurrency"] as? String
          && security?.name == ref["securityName"] as? String,
        "Onvista original security fields \(name)")
      if let pair = tx.crossEntryId {
        let cash = result.transactions.filter {
          $0.crossEntryId == pair && $0.ownerType == "account"
        }
        try require(
          cash.count == 1 && cash[0].amount == tx.amount && cash[0].currency == tx.currency
            && cash[0].date == tx.date && cash[0].shares == "0" && cash[0].units.isEmpty,
          "Onvista cash pair invariant \(name)")
      }
    }
    for (skip, ref) in zip(result.skippedItems ?? [], originalSkips) {
      try require(
        skip.date == datetime(ref["date"] as? String)
          && value(skip.amount, 100) == ref["amount"] as? String
          && value(skip.shares, 100_000_000) == ref["shares"] as? String
          && skip.currency == ref["currency"] as? String && skip.isin == ref["isin"] as? String
          && !skip.reason.isEmpty && !result.warnings.isEmpty,
        "Onvista visible original skip fields \(name)")
    }
    var document = PortfolioDocument()
    document.accounts = [
      Account(id: "a", name: "Test", currency: original.first?["currency"] as? String ?? "EUR")
    ]
    document.portfolios = [Portfolio(id: "p", name: "Test", referenceAccountId: "a")]
    document.securities = result.securities
    document.transactions = result.transactions
    let reread = try parsePortfolioXML(exportPortfolioXML(document))
    try require(
      reread.transactions.count == result.transactions.count
        && zip(
          reread.transactions.sorted { $0.id < $1.id }, result.transactions.sorted { $0.id < $1.id }
        ).allSatisfy {
          $0.note == $1.note && $0.exDate == $1.exDate
            && units(onvistaOriginalUnits($0)) == units(onvistaOriginalUnits($1))
        }, "Onvista XML metadata/unit roundtrip \(name)")
    count += 1
  }
  func reject(_ text: String, _ label: String, _ ctx: ImportContext? = nil) throws {
    let result = parsePDFText(text, context: ctx ?? context)
    try require(
      !result.errors.isEmpty && result.transactions.isEmpty && result.securities.isEmpty
        && (result.skippedItems ?? []).isEmpty, "Onvista atomic rejection: " + label)
    count += 1
  }
  func change(_ text: String, _ from: String, _ to: String) throws -> String {
    try require(text.contains(from), "Onvista mutation exists: " + from)
    return text.replacingOccurrences(of: from, with: to)
  }
  let buy = try input("Kauf02.txt")
  let income = try input("Dividende03.txt")
  let cash = try input("Kontoauszug01.txt")
  let reinvest = try input("DividendeWithReinvest02.txt")
  try reject(change(buy, "1.536,13", "1.536,15"), "FX net contradicts gross/costs")
  try reject(change(buy, "1,1026", "0,0000"), "zero FX")
  try reject(change(buy, "1,1026", "0,9069472157"), "inverted FX")
  try reject(change(buy, "1,1026", "1,10260000001"), "excess rate precision")
  try reject(change(buy, "USD 11,03-", "GBP 11,03-"), "third fee currency")
  try reject(change(buy, "USD 1.677,20-", "GBP 1.677,20-"), "third gross currency")
  try reject(
    change(income, "ausländische Dividende EUR 18,10", "ausländische Dividende GBP 18,10"),
    "third dividend gross currency")
  try reject(
    change(buy, "Wir haben für Sie gekauft", "Wir haben für Sie verkauft"),
    "direction contradicts trade heading")
  try reject(
    change(
      buy, "Handelstag 19.08.2019 Kurswert USD 1.677,20-",
      "Handelstag 19.08.2019"), "ordinary trade without gross")

  try reject(
    change(buy, "Orderprovision USD 11,03-", "Unbekannte Kosten USD 11,03-"), "unmapped costs")
  try reject(buy + "\nZusatzkosten EUR 0,00-\n", "unmapped zero cost")
  try reject(change(buy, "USD 11,03-", "USD 11,03+"), "positive fee direction")
  try reject(
    change(
      income, "einbehaltene Kapitalertragsteuer EUR 1,81",
      "einbehaltene Kapitalertragsteuer EUR -1,81"), "negative withholding tax")
  try reject(buy + "\nStorno\n", "trade cancellation")
  try reject(buy + "\nOrderprovision EUR 1,00-\n", "duplicate fee")
  try reject(buy + "\n21.08.2019 372650044 EUR/USD 1,1026 EUR 1.536,13\n", "duplicate settlement")
  try reject(change(buy, "19.08.2019", "31.02.2019"), "invalid trade date")
  try reject(buy, "missing portfolio", ImportContext(accountId: "a"))
  try reject(
    buy, "wrong account currency",
    ImportContext(accountId: "a", portfolioId: "p", accountCurrency: "USD"))
  try reject(buy, "missing account", ImportContext(accountId: "", portfolioId: "p"))
  let buyPreview = parsePDFText(buy, context: context)
  let security = buyPreview.securities[0]
  try reject(
    buy, "existing wrong security currency",
    ImportContext(
      accountId: "a", portfolioId: "p",
      existingSecurities: [
        Security(id: "old", name: security.name, currency: "EUR", isin: security.isin)
      ]))
  try reject(change(buy, "USD", "ZZZ"), "unknown currency")
  try reject(buy + "\nPostbank\n", "mixed issuer")
  try reject(
    change(buy, "Frankfurt am Main,", "Andere Stadt,").replacingOccurrences(
      of: "onvista bank", with: "Andere Bank"
    ).replacingOccurrences(of: "OnVista Bank", with: "Andere Bank"), "bank identity absent")
  try reject(change(income, "EUR 13,47", "EUR 13,49"), "dividend net discrepancy")
  try reject(change(income, "EUR 2,72", "CHF 2,72"), "third tax currency")
  try reject(
    change(cash, "Überweisungseingang SEPA", "Unbekannte Überweisung"), "unknown cash movement")
  try reject(cash + "\n01.07. 01.07. REF: 123 12,00-\n", "truncated statement")
  try reject(change(reinvest, "EUR 6,50", "EUR 6,51"), "reinvestment cash difference")
  try reject(change(reinvest, "GBP 14,910000", "GBP 15,910000"), "reinvestment price difference")
  let refund = try input("Verkauf03.txt")
  try reject(change(refund, "EUR 0,28", "EUR 0,29"), "refund sum mismatch")
  try reject(
    change(refund, "zu versteuern (negativ)", "zu versteuern"),
    "refund without negative taxable basis")
  let zero = try input("Vorabpauschale02.txt")
  try reject(
    change(zero, "zu versteuern EUR 0,00", "zu versteuern EUR 0,01"), "nonzero tax may not skip")
  let invalid = try change(buy, "1.536,13", "1.536,15")
  try reject(buy + "\n" + invalid, "mixed valid/invalid document clears preview")
  let batchFiles = [
    "Kauf02.txt", "Dividende03.txt", "DividendeWithReinvest01.txt", "Vorabpauschale02.txt",
  ]
  let batch = parsePDFBatch(
    try batchFiles.map { PDFImportInput(id: $0, filename: $0, text: try input($0)) },
    context: context)
  let selected = assembleImportBatch(batch, including: Set(batchFiles))
  let out = selected.preview
  let originalBatch =
    try JSONSerialization.jsonObject(
      with: Data(contentsOf: root.appendingPathComponent("onvista-batch.pp-0.90.0.json")))
    as! [String: Any]
  let originalCase = (originalBatch["cases"] as! [[String: Any]])[0]
  let txs = out.transactions.filter { $0.ownerType != "account" || $0.crossEntryId == nil }
  let refs = originalCase["transactions"] as! [[String: Any]]
  try require(
    out.errors.isEmpty && txs.count == refs.count
      && (out.skippedItems ?? []).count == (originalCase["skippedItems"] as! [[String: Any]]).count,
    "Onvista combined original counts")
  count += 1
  for (tx, ref) in zip(txs, refs) {
    try require(
      tx.type == ref["type"] as? String && tx.date == datetime(ref["date"] as? String)
        && value(tx.amount, 100) == ref["amount"] as? String
        && tx.currency == ref["currency"] as? String
        && value(tx.shares, 100_000_000) == ref["shares"] as? String
        && tx.note == ref["note"] as? String
        && units(onvistaOriginalUnits(tx)) == units(ref["units"] as! [[String: Any]]),
      "Onvista original batch fields")
    try require(
      selected.transactionSourceFileIds[tx.id] == Set([ref["source"] as! String]),
      "Onvista original source filename matches selected provenance")
    count += 1
  }
  try require(
    selected.transactionSourceFileIds.values.allSatisfy { $0.count == 1 },
    "Onvista batch preserves per-file provenance, no unproven cross-file reconciliation")
  count += 1
  let excluded = assembleImportBatch(batch, including: ["Dividende03.txt"])
  try require(
    excluded.preview.errors.isEmpty && excluded.preview.transactions.count == 1
      && excluded.preview.securities.count == 1 && excluded.preview.skippedItems?.isEmpty != false,
    "Onvista exclusion rebuilds security/skip provenance")
  count += 1
  let mixed = parsePDFBatch(
    [
      PDFImportInput(id: "valid", filename: "valid.txt", text: buy),
      PDFImportInput(id: "invalid", filename: "invalid.txt", text: invalid),
    ], context: context)
  try require(
    !assembleImportBatch(mixed, including: ["valid", "invalid"]).preview.errors.isEmpty
      && assembleImportBatch(mixed, including: ["valid"]).preview.transactions.count == 2,
    "Onvista rejected selected file prevents batch commit; explicit exclusion rebuilds")
  count += 1
  let duplicate = parsePDFBatch(
    [
      PDFImportInput(id: "one", filename: "one.txt", text: buy),
      PDFImportInput(id: "two", filename: "two.txt", text: buy),
    ], context: context)
  let duplicateSelection = assembleImportBatch(duplicate, including: ["one", "two"])
  let duplicateOracle =
    try JSONSerialization.jsonObject(
      with: Data(contentsOf: root.appendingPathComponent("onvista-duplicate.pp-0.90.0.json")))
    as! [String: Any]
  let duplicateRefs =
    ((duplicateOracle["cases"] as! [[String: Any]])[0]["transactions"]) as! [[String: Any]]
  let duplicateRows = duplicateSelection.preview.transactions.filter { $0.ownerType == "portfolio" }
  try require(
    duplicate.files.count == 2 && duplicateSelection.preview.errors.isEmpty
      && duplicateRows.count == duplicateRefs.count && duplicateRows.count == 2
      && duplicateSelection.preview.securities.count == 1,
    "Onvista duplicate input retains original rows and shared security for downstream duplicate review"
  )
  count += 1
  for (tx, ref) in zip(duplicateRows, duplicateRefs) {
    try require(
      value(tx.amount, 100) == ref["amount"] as? String
        && units(onvistaOriginalUnits(tx)) == units(ref["units"] as! [[String: Any]]),
      "Onvista duplicate original financial fields")
  }

  let existing = Security(
    id: "old", name: "Existing reference security", currency: "USD", isin: "US56035L1044")
  let reused = parsePDFText(
    income, context: ImportContext(accountId: "a", portfolioId: "p", existingSecurities: [existing])
  )
  let originalExisting =
    try JSONSerialization.jsonObject(
      with: Data(contentsOf: root.appendingPathComponent("onvista-existing-usd.pp-0.90.0.json")))
    as! [String: Any]
  let reference =
    (((originalExisting["cases"] as! [[String: Any]])[0]["transactions"]) as! [[String: Any]])[0]
  try require(
    reused.errors.isEmpty && reused.securities.isEmpty && reused.transactions[0].securityId == "old"
      && units(onvistaOriginalUnits(reused.transactions[0]))
        == units(reference["units"] as! [[String: Any]]),
    "Onvista matching existing USD security preserves independently checked FX units")
  count += 1
  return count
}

struct OnvistaCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.onvista"
  static func run() async throws -> Int { try runOnvistaChecks() }
}
