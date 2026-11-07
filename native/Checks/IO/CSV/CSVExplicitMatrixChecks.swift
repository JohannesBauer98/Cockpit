import ReferenceCases
import Foundation
import PortfolioCore
import PortfolioIO

func runCSVExplicitMatrixChecks() throws -> Int {
    let root = CheckPaths.repository
    func json(_ path: String) throws -> Any { try JSONSerialization.jsonObject(with: Data(contentsOf: ReferenceCase.resolve(path))) }
    let explicitScenarios = try json("reference/importers/synthetic-csv-explicit-matrix.json") as! [[String: Any]]
    let rateOnlyScenarios = try json("reference/importers/synthetic-csv-rate-only.json") as! [[String: Any]]
    let additionalScenarios = try json("reference/importers/synthetic-csv-additional-fx.json") as! [[String: Any]]
    let scenarios = explicitScenarios + rateOnlyScenarios + additionalScenarios
    let oracle = try json("reference/csv-explicit-matrix.pp-0.90.0.json") as! [String: Any]
    let rateOnlyOracle = try json("reference/csv-rate-only.pp-0.90.0.json") as! [String: Any]
    let additionalOracle = try json("reference/csv-additional-fx.pp-0.90.0.json") as! [String: Any]
    let originalCases = (oracle["cases"] as! [[String: Any]]) + (rateOnlyOracle["cases"] as! [[String: Any]])
        + (additionalOracle["cases"] as! [[String: Any]])
    let references = Dictionary(uniqueKeysWithValues: originalCases.map { ($0["id"] as! String, $0) })
    let columns = [("date", "Datum"), ("type", "Typ"), ("isin", "ISIN"), ("name", "Wertpapier"), ("value", "Betrag"), ("currency", "Währung"), ("shares", "Stück"), ("fees", "Gebühren"), ("taxes", "Steuern"), ("gross", "Bruttobetrag"), ("currencyGross", "Währung Bruttobetrag"), ("exchangeRate", "Wechselkurs"), ("note", "Notiz")]
    func csv(_ rows: [[String: String]]) -> String {
        func quote(_ s: String) -> String { "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }
        return ([columns.map(\.1)] + rows.map { v in columns.map { k, _ in k == "date" ? v[k]! + "T" + (v["time"] ?? "00:00") + ":00" : v[k] ?? "" } }).map { $0.map(quote).joined(separator: ";") }.joined(separator: "\n")
    }
    func scaled(_ s: String, _ scale: Decimal) -> String { NSDecimalNumber(decimal: Decimal(string: s)! * scale).stringValue }
    func fields(_ units: [[String: Any]]) -> [[String]] { units.map { u in ["type", "amount", "currency", "forexAmount", "forexCurrency", "exchangeRate"].map { key in
        let value = u[key] as? String ?? ""
        return key == "exchangeRate" && !value.isEmpty ? scaled(value, 1) : value
    } } }
    var count = 0
    for scenario in scenarios {
        let id = scenario["id"] as! String, values = scenario["values"] as! [String: String]
        let existing = (scenario["existingCurrency"] as? String).map { [Security(id: "s", name: "Existing", currency: $0, isin: "US0378331005")] } ?? []
        let delivery = values["type"]!.hasPrefix("DELIVERY_")
        let context = ImportContext(accountId: delivery ? "" : "a", portfolioId: "p", existingSecurities: existing, accountCurrency: delivery ? "XXX" : values["currency"]!)
        let result = parseCSV(csv([values]), context: context, mapping: CSVMapping(decimalSeparator: "."))
        // The matrix records the earlier explicit-only contract. Standalone portfolio rates
        // now have their own native and original comparison.
        if scenario["expectedNative"] as? String == "reject" && !id.hasPrefix("rate-only-") {
            try require(!result.errors.isEmpty && result.transactions.isEmpty && result.securities.isEmpty, "CSV protected original mode \(id)"); count += 1; continue
        }
        let ref = references[id]!, entries = ref["entries"] as! [[String: Any]]
        try require(result.errors.isEmpty && (ref["errors"] as! [String]).isEmpty && entries.count == 1, "CSV matrix \(id): \(result.errors)")
        let expected = ["portfolio", "account"].compactMap { entries[0][$0] as? [String: Any] }
        try require(expected.count == result.transactions.count, "CSV original transaction count \(id)")
        for (tx, original) in zip(result.transactions, expected) {
            let date = original["date"] as! String
            try require(tx.type == original["type"] as? String && tx.currency == original["currency"] as? String && tx.note == original["note"] as? String && tx.date == (date.count == 16 ? date + ":00" : date), "CSV original metadata \(id)")
            try require(scaled(tx.amount, 100) == original["amount"] as? String && scaled(tx.shares, 100000000) == original["shares"] as? String && fields(originalScaleImportUnits(tx)) == fields(original["units"] as! [[String: Any]]), "CSV original exact amount/shares/ordered units \(id)")
            let security = (existing + result.securities).first { $0.id == tx.securityId }
            try require(security?.currency == original["securityCurrency"] as? String && security?.isin == original["isin"] as? String, "CSV original security \(id)")
        }
        if expected.count == 2 { try require(result.transactions[0].crossEntryId != nil && result.transactions[0].crossEntryId == result.transactions[1].crossEntryId && result.transactions[1].units.isEmpty, "CSV paired cash invariant \(id)") }
        if scenario["expectedNative"] as? String == "warn" { try require(!result.warnings.isEmpty, "Original omitted populated field is visible \(id)") }
        if delivery { try require(result.transactions[0].ownerType == "portfolio" && result.transactions[0].crossEntryId == nil, "Delivery without cash or account \(id)") }
        // Every accepted scenario survives an actual modeled XML export/import, including unusual PP currency codes.
        var document = PortfolioDocument()
        document.accounts = delivery ? [] : [Account(id: "a", name: "Target", currency: values["currency"]!)]
        document.portfolios = [Portfolio(id: "p", name: "Target", referenceAccountId: delivery ? nil : "a")]
        document.securities = existing + result.securities; document.transactions = result.transactions
        let reread = try parsePortfolioXML(exportPortfolioXML(document))
        try require(reread.transactions.count == result.transactions.count && zip(reread.transactions.sorted { $0.id < $1.id }, result.transactions.sorted { $0.id < $1.id }).allSatisfy { fields(originalScaleImportUnits($0)) == fields(originalScaleImportUnits($1)) }, "CSV XML units \(id)")
        count += 1
    }
    let registryCases = scenarios.filter { ($0["id"] as! String).hasPrefix("registry-") }
    try require(Set(registryCases.map { String(($0["id"] as! String).dropFirst(9)) }) == Set(oracle["currencyCodes"] as! [String]), "Every original registry currency exercised"); count += 1
    let base = scenarios.first { $0["id"] as? String == "SELL-CHF-USD-new" }!["values"] as! [String: String]
    for type in ["BUY", "SELL", "DIVIDENDS"] {
        let result = parseCSV(csv([base.merging(["type": type]) { _, new in new }]), context: ImportContext(accountId: "", portfolioId: "p"), mapping: CSVMapping(decimalSeparator: "."))
        try require(!result.errors.isEmpty && result.transactions.isEmpty && result.securities.isEmpty, "Account remains mandatory for \(type)"); count += 1
    }
    for (field,value) in [("currency", "chf"), ("currency", "ZZZ"), ("currencyGross", "usd"), ("currencyGross", "ZZZ")] {
        let result = parseCSV(csv([base.merging([field: value]) { _, new in new }]), context: ImportContext(accountId: "a", portfolioId: "p"), mapping: CSVMapping(decimalSeparator: "."))
        try require(!result.errors.isEmpty && result.transactions.isEmpty && result.securities.isEmpty, "No original silent currency fallback \(field)=\(value)"); count += 1
    }
    let emptyDepot = parseCSV(csv([base.merging(["type": "DELIVERY_OUTBOUND"]) { _, new in new }]), context: ImportContext(accountId: "", portfolioId: ""), mapping: CSVMapping(decimalSeparator: "."))
    try require(!emptyDepot.errors.isEmpty && emptyDepot.transactions.isEmpty && emptyDepot.securities.isEmpty, "Empty delivery portfolio target is rejected atomically"); count += 1
    return count
}
