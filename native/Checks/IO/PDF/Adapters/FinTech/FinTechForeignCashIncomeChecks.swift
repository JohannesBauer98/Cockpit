import Foundation
import PortfolioCore
import PortfolioIO

func runFinTechForeignCashIncomeChecks() throws -> Int {
    let folder = CheckPaths.repository.appendingPathComponent("reference/fintechgroupbank-foreign-income")
    let original = try JSONSerialization.jsonObject(with: Data(contentsOf: folder.appendingPathComponent("original.pp-0.90.0.json"))) as! [String: Any]
    var count = 0
    for example in original["cases"] as! [[String: Any]] {
        let file = example["file"] as! String
        let source = String(decoding: try Data(contentsOf: folder.appendingPathComponent(file)), as: UTF8.self)
        let expected = (example["transactions"] as! [[String: Any]])[0]
        let context = ImportContext(accountId: "cash", accountCurrency: expected["currency"] as? String)
        let preview = parsePDFText(source, context: context)
        if file == "FlatExDegiroDividende09.txt" {
            try require(!preview.errors.isEmpty && preview.transactions.isEmpty && preview.securities.isEmpty,
                        "The CHF dividend has a printed per-unit amount that contradicts its gross")
            count += 1
            continue
        }
        try require(preview.errors.isEmpty && preview.transactions.count == 1 && preview.securities.count == 1,
                    "Foreign cash Flatex dividend matches the original count: \(file) \(preview.errors)")
        count += 1
        let booking = preview.transactions[0], security = preview.securities[0]
        let keys = ["type", "currency", "amount", "forexCurrency", "forexAmount", "exchangeRate"]
        let actualUnits = originalScaleImportUnits(booking).map { unit in keys.map { unit[$0] as? String } }
        let expectedUnits = (expected["units"] as! [[String: Any]]).map { unit in keys.map { unit[$0] as? String } }
        try require(booking.type == expected["type"] as? String && booking.note == expected["note"] as? String
            && booking.date == (expected["date"] as! String) + ":00" && booking.currency == expected["currency"] as? String
            && booking.exDate == (expected["exDate"] as! String) + ":00"
            && Decimal(string: booking.amount).map { $0 * 100 } == Decimal(string: expected["amount"] as! String)
            && Decimal(string: booking.shares).map { $0 * 100_000_000 } == Decimal(string: expected["shares"] as! String)
            && security.isin == expected["isin"] as? String && security.wkn == expected["wkn"] as? String
            && security.currency == expected["securityCurrency"] as? String && actualUnits == expectedUnits,
                    "Foreign cash Flatex dividend preserves exact original financial fields and ordered units")
        count += 1
        if ["FlatExDegiroDividende13.txt", "FlatExDegiroDividende16.txt"].contains(file) {
            try require(preview.warnings.contains { $0.contains("no printed exchange rate") },
                        "The implied foreign tax cash deduction is visible in the preview")
            count += 1
        }
        for changed in [source + "\nEndbetrag: 1,00 USD\n", source.replacingOccurrences(of: "Endbetrag", with: "Unknown deduction"),
                        source.replacingOccurrences(of: "Bruttodividende", with: "Bruttothesaurierung")
                            .replacingOccurrences(of: "Bruttoausschüttung", with: "Bruttothesaurierung")
                            .replacingOccurrences(of: "Zinsbetrag", with: "Bruttothesaurierung")] {
            let invalid = parsePDFText(changed, context: context)
            try require(changed != source && !invalid.errors.isEmpty && invalid.transactions.isEmpty && invalid.securities.isEmpty,
                        "Foreign cash income rejects ambiguous totals, unknown fields and unsupported accumulation types atomically")
            count += 1
        }
        let wrongAccount = parsePDFText(source, context: ImportContext(accountId: "wrong", accountCurrency: booking.currency == "EUR" ? "USD" : "EUR"))
        try require(!wrongAccount.errors.isEmpty && wrongAccount.transactions.isEmpty && wrongAccount.securities.isEmpty,
                    "Foreign cash dividend requires a matching selected account currency")
        count += 1
        if file == "FlatExDegiroDividende10.txt" {
            let invalid = parsePDFText(source.replacingOccurrences(of: "1,6250 %", with: "1,7250 %"), context: context)
            try require(!invalid.errors.isEmpty && invalid.transactions.isEmpty && invalid.securities.isEmpty,
                        "Foreign bond interest reconciles the nominal and coupon rate against the gross")
            count += 1
        } else {
            for changed in [source + "\nUnknown charge 1,00 USD\n",
                            source.replacingOccurrences(of: "Kirchensteuer", with: "Missing tax component")] {
                let invalid = parsePDFText(changed, context: context)
                try require(changed != source && !invalid.errors.isEmpty && invalid.transactions.isEmpty && invalid.securities.isEmpty,
                            "Foreign dividends require a complete EUR tax breakdown and reject extra monetary fields after the footer")
                count += 1
            }
        }
    }
    return count
}
