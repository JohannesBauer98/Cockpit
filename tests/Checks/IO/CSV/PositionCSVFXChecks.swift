import ReferenceCases
import Foundation
import PortfolioCore
import PortfolioIO

func runPositionCSVFXChecks() throws -> Int {
    let root = CheckPaths.repository
    let scenarios = try JSONSerialization.jsonObject(with: Data(contentsOf: ReferenceCase(id: "csv/synthetic-csv-holdings-fx").file("metadata/synthetic-csv-holdings-fx.json"))) as! [[String: Any]]
    let oracle = try JSONSerialization.jsonObject(with: Data(contentsOf: ReferenceCase(id: "csv/csv-holdings-fx").file("oracle/csv-holdings-fx"))) as! [String: Any]
    let originals = Dictionary(uniqueKeysWithValues: (oracle["cases"] as! [[String: Any]]).map { ($0["id"] as! String, $0) })
    let columns = [("date", "Datum"), ("time", "Uhrzeit"), ("isin", "ISIN"), ("name", "Wertpapiername"),
                   ("value", "Wert"), ("currency", "Währung"), ("shares", "Stück"), ("note", "Notiz"),
                   ("gross", "Bruttobetrag"), ("currencyGross", "Währung Bruttobetrag"), ("exchangeRate", "Wechselkurs"),
                   ("quote", "Kurs"), ("quoteDate", "Kursdatum")]
    let keys = ["type", "amount", "currency", "forexAmount", "forexCurrency", "exchangeRate"]
    func units(_ rows: [[String: Any]]) -> [[String]] {
        rows.map { row in keys.map { key in
            let raw = row[key] as? String ?? ""
            return key == "exchangeRate" && !raw.isEmpty ? NSDecimalNumber(string: raw).stringValue : raw
        } }
    }
    func scaled(_ value: String, _ scale: Decimal) -> String { NSDecimalNumber(decimal: Decimal(string: value)! * scale).stringValue }
    var count = 0
    for scenario in scenarios {
        let id = scenario["id"] as! String, values = scenario["values"] as! [String: String]
        let account = Account(id: "cash", name: "Account", currency: scenario["accountCurrency"] as? String ?? values["currency"]!)
        let depot = Portfolio(id: "depot", name: "Depot", referenceAccountId: account.id)
        var document = PortfolioDocument(accounts: [account], portfolios: [depot])
        if let currency = scenario["existingCurrency"] as? String {
            document.securities = [Security(id: "existing", name: "Existing synthetic security", currency: currency, isin: values["isin"])]
        }
        var source = values
        source["quote"] = scenario["quote"] as? String
        source["quoteDate"] = scenario["quoteDate"] as? String
        let csv = columns.map(\.1).joined(separator: ";") + "\n" + columns.map { source[$0.0] ?? "" }.joined(separator: ";")
        let mapping = PositionCSVMapping(decimalSeparator: scenario["format"] as? String == "de" ? "," : ".")
        let preview = parsePositionCSV(csv, document: document, account: account, portfolio: depot, mapping: mapping)
        if scenario["expectedNative"] as? String == "reject" {
            try require(!preview.errors.isEmpty && preview.transactions.isEmpty && preview.securities.isEmpty,
                        "Holdings FX rejects incomplete or conflicting inputs: \(id)")
            count += 1
            continue
        }
        let reference = originals[id]!, entries = reference["entries"] as! [[String: Any]]
        try require(preview.errors.isEmpty && (reference["errors"] as! [String]).isEmpty && entries.count == 1
                    && preview.transactions.count == 2, "Holdings FX original paired count: \(id) \(preview.errors)")
        count += 1
        for (booking, side) in zip(preview.transactions, ["portfolio", "account"]) {
            let expected = entries[0][side] as! [String: Any]
            let date = expected["date"] as! String
            try require(booking.type == expected["type"] as? String && booking.currency == expected["currency"] as? String
                && booking.date == (date.count == 16 ? date + ":00" : date) && booking.note == expected["note"] as? String
                && scaled(booking.amount, 100) == expected["amount"] as? String
                && scaled(booking.shares, 100_000_000) == expected["shares"] as? String
                && units(originalScaleImportUnits(booking)) == units(expected["units"] as! [[String: Any]]),
                "Holdings FX exact original financial fields and ordered units: \(id)")
            count += 1
        }
        let security = (document.securities + preview.securities).first { $0.id == preview.transactions[0].securityId }
        try require(security?.currency == (entries[0]["portfolio"] as! [String: Any])["securityCurrency"] as? String,
                    "Holdings FX security currency follows the explicit gross currency")
        count += 1
        let applied = try applyPositionCSV(preview, to: document)
        let reread = try parsePortfolioXML(exportPortfolioXML(applied))
        try require(reread.transactions.count == 2
                    && units(originalScaleImportUnits(reread.transactions.first { $0.ownerType == "portfolio" }!))
                        == units(originalScaleImportUnits(preview.transactions[0])),
                    "Holdings FX units survive selected-pair apply and XML exchange")
        count += 1
        if id == "explicit-new-usd" {
            try require(applied.securities.first?.prices == [Price(date: "2025-03-04", value: "55")],
                        "The historical quote stays in the security's USD currency")
            let repeatPreview = parsePositionCSV(csv, document: applied, account: account, portfolio: depot, mapping: mapping)
            try require(repeatPreview.errors.isEmpty && repeatPreview.possibleDuplicatePurchaseIds.count == 1
                        && repeatPreview.selection().transactions.isEmpty && repeatPreview.selection().securities.isEmpty,
                        "A repeated FX holding defaults to excluding the existing purchase and cash pair")
            count += 2
        }
        let alias = csv.replacingOccurrences(of: "Währung Bruttobetrag", with: "Bruttowährung")
        try require(parsePositionCSV(alias, document: document, account: account, portfolio: depot, mapping: mapping).errors.isEmpty,
                    "Holdings FX recognizes the established gross-currency alias")
        count += 1
    }
    return count
}
