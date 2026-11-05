import Foundation
import PortfolioCore
import PortfolioIO

func runNativeImportChecks() throws -> Int {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let context = ImportContext(accountId: "a", portfolioId: "p", baseCurrency: "EUR", accountCurrency: "EUR")
    let csv = parseCSV("Datum;Typ;Wertpapier;Betrag;Währung;Stück;Notiz\r\n02.01.2025;Kauf;Test;1.001,25;EUR;10;\"Mehrzeilig\nmit \"\"Zitat\"\"\"", context: context)
    try require(csv.errors.isEmpty && csv.transactions.count == 2, "Native CSV: \(csv.errors)")
    try require(csv.transactions[0].amount == "1001.25" && csv.transactions[0].shares == "10", "Native CSV decimal scale")
    try require(csv.transactions[1].shares == "0" && csv.transactions[1].units.isEmpty && csv.transactions[0].crossEntryId == csv.transactions[1].crossEntryId, "Native import pair invariant")
    try require(!parseCSV("Datum;Typ;Betrag\n31.02.2025;Einzahlung;1", context: context).errors.isEmpty, "Native CSV invalid calendar date")
    try require(!parseCSV("Datum;Typ;Betrag\n\"offen", context: context).errors.isEmpty, "Native CSV malformed quotes")
    let foreignContext = ImportContext(accountId: "a", portfolioId: "p", existingSecurities: [Security(id: "foreign", name: "US Aktie", currency: "USD", isin: "US0378331005")], accountCurrency: "EUR")
    let unsupportedFX = parseCSV("Datum;Typ;ISIN;Betrag;Währung;Stück\n2025-01-01;BUY;US0378331005;100;EUR;1", context: foreignContext)
    try require(!unsupportedFX.errors.isEmpty && unsupportedFX.transactions.isEmpty, "Existing foreign security requires supported FX evidence")
    let excessiveShares = parseIBFlexXML("<FlexStatement><Trade assetCategory=\"OPT\" buySell=\"BUY\" currency=\"EUR\" netCash=\"10\" quantity=\"0.00000001\" multiplier=\"0.1\" tradeDate=\"20250101\" symbol=\"OPT\"/></FlexStatement>", context: context)
    try require(!excessiveShares.errors.isEmpty && excessiveShares.transactions.isEmpty, "IB multiplied shares retain supported precision")
    let unsupportedAction = parseIBFlexXML("<FlexStatement><CorporateAction type=\"SPLIT\"/></FlexStatement>", context: context)
    try require(!unsupportedAction.errors.isEmpty, "Unsupported IB corporate action blocks commit")
    let prices = parsePriceCSV("Datum;Kurs\n02.01.2025;1.234,56789123\n01.01.2025;0\n02.01.2025;1.234,56789123")
    try require(prices.errors.isEmpty && prices.prices.map(\.value) == ["0", "1234.56789123"] && prices.warnings.count == 1, "Native price CSV precision, sorting and duplicates")
    try require(parsePriceCSV(exportPriceCSV(prices.prices)).prices == prices.prices, "Price CSV roundtrip")
    try require(!parsePriceCSV("Datum;Kurs\n2025-02-30;1\n2025-02-01;-1\n2025-03-01;1.000000001").errors.isEmpty, "Invalid price date/sign/precision rejected")
    try require(!parsePriceCSV("Datum;Kurs\n2025-01-01;1\n2025-01-01;2").errors.isEmpty, "Conflicting duplicate price blocks import")
    let mapped = parsePriceCSV("Date,Close\n2025-01-01,\"1,234.50\"", mapping: PriceCSVMapping(dateColumn: "Date", closeColumn: "Close", decimalSeparator: "."))
    try require(mapped.errors.isEmpty && mapped.prices.first?.value == "1234.5", "Mapped English price CSV")
    var count = 13
    for bank in ["traderepublic", "scalablecapital", "baaderbank", "ingdiba", "dkb", "comdirect", "consorsbank", "ibflex"] {
        let oracle = try JSONSerialization.jsonObject(with: Data(contentsOf: root.appendingPathComponent("reference/\(bank).pp-0.90.0.json"))) as! [String: Any]
        for item in oracle["cases"] as! [[String: Any]] {
            let file = item["file"] as! String, input = try String(contentsOf: root.appendingPathComponent("reference/importers/" + file), encoding: .utf8), result = bank == "ibflex" ? parseIBFlexXML(input, context: context) : parsePDFText(input, context: context)
            try require(result.errors.isEmpty, "Native PDF \(file): \(result.errors)")
            let actual = result.transactions.filter { $0.ownerType == "portfolio" || $0.crossEntryId == nil }, expected = item["transactions"] as! [[String: Any]]
            try require(actual.count == expected.count, "Native PDF transaction count \(file)")
            func decimal(_ s: String) -> Decimal { Decimal(string: s, locale: Locale(identifier: "en_US_POSIX"))! }
            for (tx, ref) in zip(actual, expected) {
                try require(tx.type == ref["type"] as? String && tx.currency == ref["currency"] as? String, "Native PDF type/currency \(file)")
                let expectedDate = ref["date"] as! String
                try require(tx.date == (expectedDate.count == 16 ? expectedDate + ":00" : expectedDate), "Native PDF date \(file)")
                try require(decimal(tx.amount) * 100 == decimal(ref["amount"] as! String), "Native PDF amount \(file)")
                try require(decimal(tx.shares) * 100000000 == decimal(ref["shares"] as! String), "Native PDF shares \(file)")
                for (type, field) in [("FEE", "fees"), ("TAX", "taxes")] { try require(tx.units.filter { $0.type == type }.reduce(Decimal.zero) { $0 + decimal($1.amount) } * 100 == decimal(ref[field] as! String), "Native PDF \(field) \(file)") }
                let sec = result.securities.first { $0.id == tx.securityId }; try require(sec?.isin == ref["isin"] as? String && sec?.currency == ref["securityCurrency"] as? String, "Native PDF security \(file)")
                if let units = ref["units"] as? [[String: Any]] { try require(canonicalImportUnits(originalScaleImportUnits(tx)) == canonicalImportUnits(units), "Native original unit fields \(file)") }
                if let gross = ref["grossValue"] as? String {
                    guard let unit = tx.units.first(where: { $0.type == "GROSS_VALUE" }) else { throw CheckFailure(description: "Missing native FX unit") }
                    try require(decimal(unit.amount) * 100 == decimal(gross) && decimal(unit.forexAmount!) * 100 == decimal(ref["forexGrossValue"] as! String) && decimal(unit.exchangeRate!) == decimal(ref["exchangeRate"] as! String) && unit.forexCurrency == ref["forexCurrency"] as? String, "Native PDF FX unit \(file)")
                }
            }
            count += 1
        }
    }
    let unknown = parsePDFText("Unbekannte Bank", context: context); try require(!unknown.errors.isEmpty && unknown.transactions.isEmpty, "Unknown native PDF fails closed")
    return count + 1 + (try runNativePDFCorpusChecks())
}
