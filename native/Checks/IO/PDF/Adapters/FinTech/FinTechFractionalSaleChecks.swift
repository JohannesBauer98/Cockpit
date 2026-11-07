import Foundation
import PortfolioCore
import PortfolioIO

func runFinTechFractionalSaleChecks() throws -> Int {
    let folder = CheckPaths.repository.appendingPathComponent("reference/fintechgroupbank-fractional-sale")
    let original = try JSONSerialization.jsonObject(with: Data(contentsOf: folder.appendingPathComponent("original.pp-0.90.0.json"))) as! [String: Any]
    let context = ImportContext(accountId: "cash", portfolioId: "depot", accountCurrency: "EUR")
    var count = 0
    for example in original["cases"] as! [[String: Any]] {
        let file = example["file"] as! String
        let source = String(decoding: try Data(contentsOf: folder.appendingPathComponent(file)), as: UTF8.self)
        let preview = parsePDFText(source, context: context)
        let expected = (example["transactions"] as! [[String: Any]])[0]
        try require(preview.errors.isEmpty && preview.transactions.count == 2 && preview.securities.count == 1,
                    "Fractional Flatex sale matches the original pair count: \(file) \(preview.errors)")
        count += 1
        let booking = preview.transactions[0], cash = preview.transactions[1], security = preview.securities[0]
        let keys = ["type", "currency", "amount", "forexCurrency", "forexAmount", "exchangeRate"]
        let actualUnits = originalScaleImportUnits(booking).map { unit in keys.map { unit[$0] as? String } }
        let expectedUnits = (expected["units"] as! [[String: Any]]).map { unit in keys.map { unit[$0] as? String } }
        try require(booking.type == expected["type"] as? String && booking.note == expected["note"] as? String
            && booking.date == (expected["date"] as! String) + ":00" && booking.currency == "EUR"
            && Decimal(string: booking.amount).map { $0 * 100 } == Decimal(string: expected["amount"] as! String)
            && Decimal(string: booking.shares).map { $0 * 100_000_000 } == Decimal(string: expected["shares"] as! String)
            && security.isin == expected["isin"] as? String && security.wkn == expected["wkn"] as? String
            && security.name == expected["securityName"] as? String && security.currency == "EUR"
            && actualUnits == expectedUnits && cash.units.isEmpty && cash.shares == "0"
            && booking.crossEntryId != nil && booking.crossEntryId == cash.crossEntryId
            && booking.ownerId == "depot" && cash.ownerId == "cash" && booking.amount == cash.amount,
                    "Fractional Flatex sale preserves exact original identity, notes, financial fields and ordered units")
        count += 1
        for changed in [source + "\nUnknown charge 1,00 EUR\n",
                        source.replacingOccurrences(of: "Steuerbetrag**", with: "Missing tax"),
                        source.replacingOccurrences(of: "Gutschrift", with: "Belastung"),
                        source.replacingOccurrences(of: "0,00 EUR", with: "0,01 EUR")] {
            let invalid = parsePDFText(changed, context: context)
            try require(changed != source && !invalid.errors.isEmpty && invalid.transactions.isEmpty && invalid.securities.isEmpty,
                        "Fractional disposal rejects unknown money, incomplete taxes, direction or conflicting amounts atomically")
            count += 1
        }
        var foreign = context
        foreign.existingSecurities = [Security(id: "existing", name: "Keep", currency: "USD", isin: security.isin)]
        let invalid = parsePDFText(source, context: foreign)
        try require(!invalid.errors.isEmpty && invalid.transactions.isEmpty && invalid.securities.isEmpty,
                    "Fractional disposal requires evidence for an existing foreign security currency")
        count += 1
    }
    return count
}
