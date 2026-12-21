import ReferenceCases
import Foundation
import PortfolioCore
import PortfolioIO

func runCSVFXChecks() throws -> Int {
    let root = CheckPaths.repository
    func json(_ path: String) throws -> Any { try JSONSerialization.jsonObject(with: Data(contentsOf: ReferenceCase.resolve(path))) }
    let scenarios = try json("reference/importers/synthetic-csv-fx-scenarios.json") as! [[String: Any]]
    let oracle = try json("reference/csv-fx.pp-0.90.0.json") as! [String: Any]
    let references = Dictionary(uniqueKeysWithValues: (oracle["cases"] as! [[String: Any]]).map { ($0["id"] as! String, $0) })
    let base = scenarios[0]["values"] as! [String: String]
    let columns = [("date", "Datum"), ("type", "Typ"), ("isin", "ISIN"), ("name", "Wertpapier"), ("value", "Betrag"), ("currency", "Währung"), ("shares", "Stück"), ("fees", "Gebühren"), ("taxes", "Steuern"), ("gross", "Bruttobetrag"), ("currencyGross", "Bruttowährung"), ("exchangeRate", "Wechselkurs"), ("note", "Notiz")]
    func csv(_ values: [[String: String]]) -> String {
        func quote(_ s: String) -> String { "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }
        let rows = [columns.map(\.1)] + values.map { v in columns.map { key, _ in key == "date" ? v[key]! + "T" + (v["time"] ?? "00:00") + ":00" : v[key] ?? "" } }
        return rows.map { $0.map(quote).joined(separator: ";") }.joined(separator: "\n")
    }
    let context = ImportContext(accountId: "a", portfolioId: "p", accountCurrency: "EUR")
    let mapping = CSVMapping(decimalSeparator: ".")
    var count = 0
    func rejects(_ text: String, _ why: String, context ctx: ImportContext? = nil, mapping map: CSVMapping? = nil) throws {
        let result = parseCSV(text, context: ctx ?? context, mapping: map ?? mapping)
        try require(!result.errors.isEmpty && result.transactions.isEmpty && result.securities.isEmpty, why); count += 1
    }
    func unitFields(_ units: [[String: Any]]) -> [[String]] {
        units.map { unit in
            ["type", "amount", "currency", "forexAmount", "forexCurrency", "exchangeRate"].map { key in
                let value = unit[key] as? String ?? ""
                return key == "exchangeRate" && !value.isEmpty ? NSDecimalNumber(decimal: Decimal(string: value)!).stringValue : value
            }
        }
    }
    let rejected: Set<String> = ["existing-eur-conflict", "existing-gbp-conflict", "inconsistent-gross-autofix", "missing-rate-derived", "zero-rate-derived", "missing-all-fx-existing-usd"]
    for scenario in scenarios {
        let id = scenario["id"] as! String, values = scenario["values"] as! [String: String]
        let existing = (scenario["existingCurrency"] as? String).map { [Security(id: "s", name: "Existing synthetic", currency: $0, isin: "US0378331005")] } ?? []
        let ctx = ImportContext(accountId: "a", portfolioId: "p", existingSecurities: existing, accountCurrency: "EUR")
        let result = parseCSV(csv([values]), context: ctx, mapping: CSVMapping(decimalSeparator: scenario["format"] as? String == "de" ? "," : "."))
        if rejected.contains(id) {
            try require(!result.errors.isEmpty && result.transactions.isEmpty && result.securities.isEmpty, "CSV deliberate rejection of original implicit/conflicting mode: " + id); count += 1; continue
        }
        let entries = references[id]!["entries"] as! [[String: Any]], expected = entries[0]
        try require(result.errors.isEmpty && result.transactions.count == 2 && (references[id]!["errors"] as! [String]).isEmpty, "CSV original paired rows: \(id): \(result.errors)")
        for (tx, side) in zip(result.transactions, ["portfolio", "account"]) {
            let ref = expected[side] as! [String: Any]
            let date = ref["date"] as! String
            try require(tx.type == ref["type"] as? String && tx.currency == ref["currency"] as? String && tx.date == (date.count == 16 ? date + ":00" : date) && tx.note == ref["note"] as? String, "CSV original type/date/currency/note " + id)
            try require(NSDecimalNumber(decimal: Decimal(string: tx.amount)! * 100).stringValue == ref["amount"] as? String && NSDecimalNumber(decimal: Decimal(string: tx.shares)! * 100000000).stringValue == ref["shares"] as? String && unitFields(originalScaleImportUnits(tx)) == unitFields(ref["units"] as! [[String: Any]]), "CSV original exact amount/shares/ordered units " + id)
        }
        try require(result.transactions[0].crossEntryId != nil && result.transactions[0].crossEntryId == result.transactions[1].crossEntryId && (existing + result.securities).first?.currency == "USD", "CSV original USD security and paired cash invariant " + id)
        count += 1
    }
    for (key, value) in [("gross", ""), ("currencyGross", ""), ("exchangeRate", ""), ("exchangeRate", "0"), ("exchangeRate", "-0.9"), ("gross", "0"), ("gross", "-110"), ("gross", "100"), ("exchangeRate", "1.1111111111"), ("currencyGross", "EUR"), ("currency", "USD"), ("gross", "110.001"), ("exchangeRate", "0.9000000000001"), ("gross", "10000000000.01"), ("value", "10000000000.01"), ("exchangeRate", "0.0000001"), ("exchangeRate", "1000001"), ("type", "DIVIDENDS"), ("type", "SELL"), ("type", "TRANSFER_IN"), ("shares", "0")] {
        try rejects(csv([base.merging([key: value]) { _, new in new }]), "CSV FX rejects \(key)=\(value)")
    }
    let text = csv([base])
    let alias = text.replacingOccurrences(of: "Bruttowährung", with: "Währung Bruttobetrag")
    try require(parseCSV(alias, context: context, mapping: mapping).errors.isEmpty, "Exact original PP gross currency header alias"); count += 1
    try require(parseCSV(alias, context: context, mapping: CSVMapping(columns: ["currencyGross": "Bruttowährung"], decimalSeparator: ".")).errors.isEmpty, "Default UI mapping preserves original-header alias fallback"); count += 1
    let ambiguous = text.components(separatedBy: "\n").enumerated().map { $0.offset == 0 ? $0.element + ";Währung Bruttobetrag" : $0.element + ";USD" }.joined(separator: "\n")
    try rejects(ambiguous, "Two populated known FX currency aliases cannot be silently ignored")
    try rejects(text, "Remapped known populated gross column cannot be ignored", mapping: CSVMapping(columns: ["gross": "Other"], decimalSeparator: "."))
    let custom = text.replacingOccurrences(of: "Bruttobetrag", with: "Gross USD").replacingOccurrences(of: "Bruttowährung", with: "FX CCY").replacingOccurrences(of: "Wechselkurs", with: "USD to EUR")
    try require(parseCSV(custom, context: context, mapping: CSVMapping(columns: ["gross": "Gross USD", "currencyGross": "FX CCY", "exchangeRate": "USD to EUR"], decimalSeparator: ".")).errors.isEmpty, "Custom FX column mapping is functional"); count += 1
    try rejects(text, "Error after security creation leaves no orphan", context: ImportContext(accountId: "a", accountCurrency: "EUR"))
    try rejects(text, "Wrong account currency leaves no orphan", context: ImportContext(accountId: "a", portfolioId: "p", accountCurrency: "USD"))
    let badSecond = base.merging(["isin": "US5949181045", "name": "Rejected second security", "shares": "0"]) { _, new in new }
    let partial = parseCSV(csv([base, badSecond]), context: context, mapping: mapping)
    try require(partial.errors.count == 1 && partial.transactions.count == 2 && partial.securities.count == 1 && partial.securities[0].isin == "US0378331005", "Partial preview keeps valid pair but rejected row cannot mutate securities"); count += 1
    let repeatedSecurity = parseCSV(csv([base, base]), context: context, mapping: mapping)
    try require(repeatedSecurity.errors.isEmpty && repeatedSecurity.securities.count == 1
        && repeatedSecurity.transactions.count == 4
        && Set(repeatedSecurity.transactions.compactMap(\.securityId)).count == 1,
        "Indexed CSV security lookup reuses one security across valid rows"); count += 1
    let excessiveRows = "Datum;Typ;Betrag;Währung\n"
        + String(repeating: "2025-01-01;DEPOSIT;1;EUR\n", count: 10_001)
    let rowLimited = parseCSV(excessiveRows, context: context, mapping: mapping)
    try require(rowLimited.transactions.isEmpty && rowLimited.securities.isEmpty
        && rowLimited.errors.contains(where: { $0.contains("10.000 Buchungszeilen") }),
        "CSV row budget rejects oversized previews before constructing transactions"); count += 1
    let oversizedCell = "Datum;Typ;Betrag;Währung;Notiz\n2025-01-01;DEPOSIT;1;EUR;"
        + String(repeating: "a", count: 64 * 1_024 + 1)
    let cellLimited = parseCSV(oversizedCell, context: context, mapping: mapping)
    try require(cellLimited.transactions.isEmpty && cellLimited.securities.isEmpty
        && cellLimited.errors.contains(where: { $0.contains("64 KiB") }),
        "CSV cell budget rejects oversized fields before constructing transactions"); count += 1
    let clean = parseCSV(text, context: context, mapping: mapping)
    var document = PortfolioDocument()
    document.accounts = [Account(id: "a", name: "EUR account", currency: "EUR")]
    document.portfolios = [Portfolio(id: "p", name: "Depot", referenceAccountId: "a")]
    document.securities = clean.securities; document.transactions = clean.transactions
    let exported = try exportPortfolioXML(document), reread = try parsePortfolioXML(exported)
    try require(reread.transactions.count == 2 && reread.securities[0].currency == "USD" && unitFields(originalScaleImportUnits(reread.transactions.first { $0.ownerType == "portfolio" }!)) == unitFields(originalScaleImportUnits(clean.transactions[0])), "CSV FX original units survive native XML roundtrip"); count += 1
    let absentNote = "Datum;Typ;ISIN;Betrag;Währung;Stück;Gebühren;Steuern;Bruttobetrag;Bruttowährung;Wechselkurs\n2025-01-15;BUY;US0378331005;102;EUR;2;1;2;110;USD;0.9"
    for input in [absentNote, csv([base.merging(["note": ""]) { _, new in new }])] {
        let preview = parseCSV(input, context: context, mapping: mapping)
        var withoutNote = document
        withoutNote.securities = preview.securities; withoutNote.transactions = preview.transactions
        let roundtrip = try parsePortfolioXML(exportPortfolioXML(withoutNote))
        try require(preview.errors.isEmpty && preview.transactions.count == 2 && roundtrip.transactions.count == 2 && preview.transactions.allSatisfy { $0.note == nil } && roundtrip.transactions.allSatisfy { $0.note == nil }, "Absent/empty CSV note is nil and survives XML export"); count += 1
    }
    return count + (try runCSVExplicitMatrixChecks()) + (try runCSVExportSecurityChecks())
}

struct CSVFXCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.csv.csvfx"
  static func run() async throws -> Int { try runCSVFXChecks() }
}
