import Foundation
import PortfolioCore
import PortfolioIO

func runFinTechNominalPurchaseChecks() throws -> Int {
    let folder = CheckPaths.repository.appendingPathComponent("reference/fintechgroupbank-nominal-purchase")
    let original = try JSONSerialization.jsonObject(with: Data(contentsOf: folder.appendingPathComponent("original.pp-0.90.0.json"))) as! [String: Any]
    let context = ImportContext(accountId: "cash", portfolioId: "depot", accountCurrency: "EUR")
    let keys = ["type", "currency", "amount", "forexCurrency", "forexAmount", "exchangeRate"]
    func units(_ values: [[String: Any]]) -> [[String?]] { values.map { value in keys.map { value[$0] as? String } } }
    var count = 0
    for example in original["cases"] as! [[String: Any]] {
        let file = example["file"] as! String
        let source = String(decoding: try Data(contentsOf: folder.appendingPathComponent(file)), as: UTF8.self)
        let preview = parsePDFText(source, context: context)
        if file == "FlatExDegiroKauf01.txt" {
            try require(!preview.errors.isEmpty && preview.transactions.isEmpty && preview.securities.isEmpty,
                        "The Fraport nominal and percentage quote contradict the printed market value")
            count += 1
            continue
        }
        let expected = example["transactions"] as! [[String: Any]]
        let bookings = preview.transactions.filter { $0.ownerType == "portfolio" || $0.crossEntryId == nil }
        try require(preview.errors.isEmpty && bookings.count == expected.count && preview.securities.count == 1,
                    "Nominal Flatex purchase matches the original booking count: \(file) \(preview.errors)")
        count += 1
        for (booking, recorded) in zip(bookings, expected) {
            let security = preview.securities.first { $0.id == booking.securityId }
            try require(booking.type == recorded["type"] as? String && booking.currency == recorded["currency"] as? String
                && booking.note == recorded["note"] as? String && booking.date == (recorded["date"] as! String) + ":00"
                && Decimal(string: booking.amount).map { $0 * 100 } == Decimal(string: recorded["amount"] as! String)
                && Decimal(string: booking.shares).map { $0 * 100_000_000 } == Decimal(string: recorded["shares"] as! String)
                && security?.isin == recorded["isin"] as? String && security?.wkn == recorded["wkn"] as? String
                && security?.currency == recorded["securityCurrency"] as? String
                && security?.name == recorded["securityName"] as? String
                && units(originalScaleImportUnits(booking)) == units(recorded["units"] as! [[String: Any]]),
                        "Nominal Flatex purchase preserves exact original fields, quantities and ordered tax, fee and FX units: \(file) \(booking.type)")
            count += 1
        }
        let trade = preview.transactions[0]
        let cash = preview.transactions.filter { $0.ownerType == "account" && $0.crossEntryId == trade.crossEntryId }
        try require(trade.type == "BUY" && trade.ownerId == "depot" && trade.crossEntryId != nil && cash.count == 1
                    && cash[0].ownerId == "cash" && cash[0].amount == trade.amount && cash[0].shares == "0" && cash[0].units.isEmpty,
                    "The nominal purchase has one cash counterpart without duplicated quantities or costs")
        count += 1
        if expected.count == 2 {
            try require(preview.transactions.count == 3 && preview.transactions[2].type == "TAX_REFUND"
                        && preview.transactions[2].ownerId == "cash"
                        && preview.linkedBookingIds(including: [preview.transactions[2].id]) == Set(preview.transactions.map(\.id)),
                        "The nominal purchase tax refund is selected together with both trade sides")
            count += 1
        }
        var document = PortfolioDocument()
        document.accounts = [Account(id: "cash", name: "Cash", currency: "EUR")]
        document.portfolios = [Portfolio(id: "depot", name: "Depot", referenceAccountId: "cash")]
        document.securities = preview.securities
        document.transactions = preview.transactions
        let reread = try parsePortfolioXML(exportPortfolioXML(document))
        try require(reread.transactions.count == preview.transactions.count
                    && zip(reread.transactions.sorted { $0.id < $1.id }, preview.transactions.sorted { $0.id < $1.id }).allSatisfy {
                        $0.type == $1.type && $0.ownerId == $1.ownerId && $0.amount == $1.amount && $0.shares == $1.shares
                            && $0.securityId == $1.securityId && $0.currency == $1.currency && $0.note == $1.note
                            && units(originalScaleImportUnits($0)) == units(originalScaleImportUnits($1))
                    }, "The nominal purchase and refund preserve their financial fields during XML exchange")
        count += 1
        let wrongCurrency = parsePDFText(source, context: ImportContext(accountId: "usd", portfolioId: "depot", accountCurrency: "USD"))
        try require(!wrongCurrency.errors.isEmpty && wrongCurrency.transactions.isEmpty && wrongCurrency.securities.isEmpty,
                    "The nominal purchase EUR debit requires a matching destination account")
        count += 1
    }
    let existingReference = try JSONSerialization.jsonObject(with: Data(contentsOf: folder.appendingPathComponent("existing.pp-0.90.0.json"))) as! [String: Any]
    for scenario in existingReference["scenarios"] as! [[String: Any]] {
        let identity = (scenario["provenance"] as! [String: Any])["existingSecurity"] as! [String: String]
        var target = context
        target.existingSecurities = [Security(id: "existing", name: "Keep", currency: identity["currency"]!, isin: identity["isin"])]
        let example = (scenario["cases"] as! [[String: Any]])[0]
        let text = String(decoding: try Data(contentsOf: folder.appendingPathComponent(example["file"] as! String)), as: UTF8.self)
        let preview = parsePDFText(text, context: target)
        let expected = example["transactions"] as! [[String: Any]]
        let bookings = preview.transactions.filter { $0.ownerType == "portfolio" || $0.crossEntryId == nil }
        try require(preview.errors.isEmpty && preview.securities.isEmpty && bookings.count == expected.count
                    && zip(bookings, expected).allSatisfy {
                        $0.securityId == "existing" && $0.currency == $1["currency"] as? String
                            && Decimal(string: $0.amount).map { $0 * 100 } == Decimal(string: $1["amount"] as! String)
                            && units(originalScaleImportUnits($0)) == units($1["units"] as! [[String: Any]])
                    }, "Nominal purchases preserve an existing EUR bond and the original omission of foreign-value units")
        count += 1
        target.existingSecurities[0].currency = "CHF"
        let invalid = parsePDFText(text, context: target)
        try require(!invalid.errors.isEmpty && invalid.transactions.isEmpty && invalid.securities.isEmpty,
                    "A third security currency needs separate conversion evidence for the nominal purchase")
        count += 1
    }
    let source = String(decoding: try Data(contentsOf: folder.appendingPathComponent("FlatExDegiroKauf03.txt")), as: UTF8.self)
    for (before, after) in [("63,240000 %", "64,240000 %"), ("2.000,000000 USD", "3.000,000000 USD"),
                            ("1,090800", "1,190800"), ("3,31 EUR", "3,32 EUR"), ("1,0000000", "2,0000000"),
                            ("-1.172,56 EUR", "-1.172,57 EUR"), ("-0,83 EUR", "-0,84 EUR"),
                            ("Provision", "Unknown fee"), ("18.12.2023", "30.02.2023")] {
        let changed = source.replacingOccurrences(of: before, with: after)
        let invalid = parsePDFText(changed, context: context)
        try require(changed != source && !invalid.errors.isEmpty && invalid.transactions.isEmpty && invalid.securities.isEmpty,
                    "Nominal purchase contradictions block the whole trade and refund atomically")
        count += 1
    }
    return count
}
