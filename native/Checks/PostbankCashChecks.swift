import Foundation
import PortfolioIO

func runPostbankCashChecks() throws -> Int {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let context = ImportContext(accountId: "a", portfolioId: "p", accountCurrency: "EUR")
    func input(_ name: String) throws -> String { try String(contentsOf: root.appendingPathComponent("reference/importers/postbank-" + name + ".txt"), encoding: .utf8) }
    var count = 0
    func rejects(_ text: String, _ message: String) throws {
        let preview = parsePDFText(text, context: context)
        try require(!preview.errors.isEmpty && preview.transactions.isEmpty && preview.securities.isEmpty && (preview.skippedItems ?? []).isEmpty, message); count += 1
    }
    let tax = try input("Vorabpauschale01"), zero = try input("Vorabpauschale02"), statement = try input("Depotauszug02")
    let paid = parsePDFText(tax, context: context)
    try require(paid.errors.isEmpty && paid.transactions.count == 1 && paid.transactions[0].type == "TAXES" && paid.transactions[0].amount == "26.41" && paid.transactions[0].shares == "88" && paid.transactions[0].units.isEmpty && paid.transactions[0].date == "2024-01-02T00:00:00", "Postbank paid advance tax original amount/date/shares without double-counted TAX units"); count += 1
    try rejects(tax.replacingOccurrences(of: "26,41 EUR", with: "26,42 EUR"), "Advance tax sum must reconcile")
    try rejects(tax.replacingOccurrences(of: "Belastung mit Wert 02.01.2024 26,41 EUR", with: ""), "Positive tax basis cannot stand for missing cash debit")
    try rejects(tax + "\nKapitalertragsteuer (KESt) - 25,03 EUR\n", "Duplicate tax rows reject")
    try rejects(tax + "\nKirchensteuer - 0,01 EUR\n", "Unsupported extra tax cannot vanish")
    try rejects(tax.replacingOccurrences(of: "1,38 EUR", with: "1,38 USD"), "FX advance tax rejects")
    try rejects(tax.replacingOccurrences(of: "Wir belasten den Betrag von 26,41", with: "Wir belasten den Betrag von 26,42"), "Cash confirmation must agree")
    try rejects(tax + "\nBelastung mit Wert 03.01.2024 26,41 EUR\n", "Second cash debit rejects atomically")
    try rejects(zero.replacingOccurrences(of: "0,00 EUR", with: "1,00 EUR"), "Missing zero declaration is not a skip")
    try rejects(zero + "\nKapitalertragsteuer (KESt) - 1,00 EUR\n", "Zero tax with hidden debit rejects")
    try rejects(zero.replacingOccurrences(of: "15. Januar 2026", with: "15. Unbekannt 2026"), "Skip requires precise date")
    let skipped = parsePDFText(zero, context: context)
    let oracle = try JSONSerialization.jsonObject(with: Data(contentsOf: root.appendingPathComponent("reference/postbank-cash.pp-0.90.0.json"))) as! [String: Any]
    let cases = oracle["cases"] as! [[String: Any]]
    let originalSkip = (cases.first { ($0["file"] as? String)?.contains("Vorabpauschale02") == true }!["skippedItems"] as! [[String: Any]])[0]
    try require(skipped.errors.isEmpty && skipped.transactions.isEmpty && skipped.securities.isEmpty && skipped.skippedItems?.count == 1 && skipped.warnings.contains(where: { $0.contains("Übersprungen") }), "Zero tax is visible deliberate skip without transaction/security mutation"); count += 1
    let item = skipped.skippedItems![0]
    try require(item.date == (originalSkip["date"] as! String) + ":00" && Decimal(string: item.amount)! * 100 == Decimal(string: originalSkip["amount"] as! String)! && Decimal(string: item.shares)! * 100000000 == Decimal(string: originalSkip["shares"] as! String)! && item.currency == originalSkip["currency"] as? String && item.isin == originalSkip["isin"] as? String && originalSkip["type"] as? String == "TAXES", "Explicit Original SkippedItem fields match native skip"); count += 1
    let batch = parsePDFBatch([PDFImportInput(id: "zero", filename: "zero.pdf", text: zero), PDFImportInput(id: "tax", filename: "tax.pdf", text: tax)], context: context)
    let selected = assembleImportBatch(batch, including: ["zero", "tax"])
    try require(selected.preview.skippedItems?.first?.sourceFileId == "zero" && selected.preview.skippedItems?.first?.sourceFilename == "zero.pdf" && selected.preview.transactions.count == 1, "Batch retains selected skip provenance"); count += 1
    let excluded = assembleImportBatch(batch, including: ["tax"])
    try require((excluded.preview.skippedItems ?? []).isEmpty && !excluded.preview.warnings.contains(where: { $0.contains("Übersprungen") }), "Excluded zero file leaves no skip/warning"); count += 1
    let cash = parsePDFText(statement, context: context)
    try require(cash.errors.isEmpty && cash.transactions.map(\.type) == ["DEPOSIT", "REMOVAL", "REMOVAL"] && cash.transactions.map(\.amount) == ["1100", "8", "19.47"] && cash.warnings.contains(where: { $0.contains("Seite 1 von 8") }), "Modern fragment has three cash movements with partial-page warning"); count += 1
    try rejects(statement.replacingOccurrences(of: "2025 2025", with: "2024 2025"), "Statement explicit years must agree")
    try rejects(statement.replacingOccurrences(of: "SEPA Lastschrifteinzug von - 8,00", with: "Unbekannte Zahlung - 8,00"), "Unknown statement transaction blocks whole file")
    try rejects(statement.replacingOccurrences(of: "SEPA Lastschrifteinzug von - 8,00", with: "SEPA Lastschrifteinzug von + 8,00"), "Direct debit sign cannot reverse")
    try rejects(statement.replacingOccurrences(of: "vom 01.08.2025", with: "vom 01.12.2024"), "Year crossing needs separate supported semantics")
    try rejects(statement.replacingOccurrences(of: "EUR + 3.454,24", with: "USD + 3.454,24"), "Statement target currency must match")
    try rejects(statement + "\n02.08. 02.08. Zins/Divid. + 1,00\n2025 2025\n", "Statement security income cannot silently disappear")
    try rejects(tax + "\n" + zero, "Compound tax statements reject atomically")
    try rejects(tax + "\nSonstige Abgabe - 1,00 EUR\n", "Unmapped advance tax debit cannot disappear")
    try rejects(statement + "\nUnbekannte Zahlung + 1,00\n", "Undated cash row cannot disappear")
    try rejects(tax + "\n1,000000 865985 US0378331005\n", "Second tax security position rejects")
    let decoded = try JSONDecoder().decode(ImportPreview.self, from: Data("{\"securities\":[],\"transactions\":[],\"warnings\":[],\"errors\":[],\"source\":\"legacy\"}".utf8))
    try require(decoded.skippedItems == nil, "Legacy previews decode without new optional skip metadata"); count += 1
    try rejects(zero + "\nDividendengutschrift\nAusmachender Betrag 10,00+ EUR\n", "Skip cannot hide an appended income document")
    try rejects(statement + "\n" + tax, "Cash fragment cannot swallow an appended advance-tax document")
    for original in cases {
        let preview = parsePDFText(try String(contentsOf: root.appendingPathComponent("reference/importers/" + (original["file"] as! String)), encoding: .utf8), context: context)
        let expected = original["transactions"] as! [[String: Any]]
        try require(preview.transactions.count == expected.count && zip(preview.transactions, expected).allSatisfy { tx, ref in tx.note == ref["note"] as? String }, "Postbank original notes and transaction count preserved")
    }
    count += 1
    return count
}
