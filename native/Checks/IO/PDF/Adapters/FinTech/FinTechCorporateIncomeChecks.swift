import Foundation
import PortfolioCore
import PortfolioIO

func runFinTechCorporateIncomeChecks() throws -> Int {
    let folder = CheckPaths.repository.appendingPathComponent("reference/fintechgroupbank-corporate-income")
    func source(_ name: String) throws -> String { String(decoding: try Data(contentsOf: folder.appendingPathComponent(name)), as: UTF8.self) }
    let reference = try JSONSerialization.jsonObject(with: Data(contentsOf: folder.appendingPathComponent("original.pp-0.90.0.json"))) as! [String: Any]
    let context = ImportContext(accountId: "cash", portfolioId: "depot", accountCurrency: "EUR")
    let keys = ["type", "currency", "amount", "forexCurrency", "forexAmount", "exchangeRate"]
    func units(_ values: [[String: Any]]) -> [[String?]] { values.map { value in keys.map { value[$0] as? String } } }
    var count = 0
    for example in reference["cases"] as! [[String: Any]] {
        let file = example["file"] as! String
        let text = try source(file)
        let preview = parsePDFText(text, context: context)
        let expected = example["transactions"] as! [[String: Any]]
        let bookings = preview.transactions.filter { $0.ownerType == "portfolio" || $0.crossEntryId == nil }
        try require(preview.errors.isEmpty && bookings.count == expected.count,
                    "Flatex corporate income matches the original booking count: \(file) \(preview.errors)")
        count += 1
        for (booking, recorded) in zip(bookings, expected) {
            let security = preview.securities.first { $0.id == booking.securityId }
            let name = (recorded["securityName"] as? String)?.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            try require(booking.type == recorded["type"] as? String && booking.currency == recorded["currency"] as? String
                        && booking.date == (recorded["date"] as! String) + ":00" && booking.note == recorded["note"] as? String
                        && booking.exDate == nil
                        && Decimal(string: booking.amount).map { $0 * 100 } == Decimal(string: recorded["amount"] as! String)
                        && Decimal(string: booking.shares).map { $0 * 100_000_000 } == Decimal(string: recorded["shares"] as! String)
                        && security?.isin == recorded["isin"] as? String && security?.wkn == recorded["wkn"] as? String
                        && security?.currency == recorded["securityCurrency"] as? String && security?.name == name
                        && units(originalScaleImportUnits(booking)) == units(recorded["units"] as! [[String: Any]]),
                        "Flatex corporate income preserves exact original financial fields, references and ordered units: \(file)")
            count += 1
        }
        var document = PortfolioDocument()
        document.accounts = [Account(id: "cash", name: "Cash", currency: "EUR")]
        document.portfolios = [Portfolio(id: "depot", name: "Depot", referenceAccountId: "cash")]
        document.securities = preview.securities
        document.transactions = preview.transactions
        let restored = try parsePortfolioXML(exportPortfolioXML(document))
        try require(restored.transactions.count == preview.transactions.count
                    && zip(restored.transactions.sorted { $0.id < $1.id }, preview.transactions.sorted { $0.id < $1.id }).allSatisfy {
                        $0.type == $1.type && $0.ownerId == $1.ownerId && $0.amount == $1.amount && $0.currency == $1.currency
                            && $0.shares == $1.shares && $0.securityId == $1.securityId && $0.note == $1.note
                            && units(originalScaleImportUnits($0)) == units(originalScaleImportUnits($1))
                    }, "Flatex corporate income financial values and linked securities survive XML exchange")
        count += 1
        for changed in [text + "\nUnknown fee 1,00 EUR\n", text.replacingOccurrences(of: "EUR", with: "USD")] {
            let invalid = parsePDFText(changed, context: context)
            try require(changed != text && !invalid.errors.isEmpty && invalid.transactions.isEmpty && invalid.securities.isEmpty,
                        "An extra monetary field or unverified currency blocks the complete Flatex corporate statement")
            count += 1
        }
    }
    let stock = try source("FlatExStockDividende01.txt")
    let stockPreview = parsePDFText(stock, context: context)
    let cash = stockPreview.transactions.filter { $0.ownerType == "account" }
    try require(stockPreview.transactions.count == 4 && stockPreview.securities.count == 2
                && cash.count == 3 && cash.reduce(Decimal.zero, { $0 + ($1.type == "DIVIDENDS" ? 1 : -1) * Decimal(string: $1.amount)! }) == Decimal(string: "-37.54")
                && stockPreview.transactions.allSatisfy { stockPreview.linkedBookingIds(including: [$0.id]) == Set(stockPreview.transactions.map(\.id)) },
                "The stock dividend funds its purchase and leaves only the printed tax debit in cash, with all four rows linked")
    count += 1
    for (before, after) in [("178,000000", "278,000000"), ("3,000000", "4,000000"),
                            ("45,000000", "46,000000"), ("-37,54 EUR", "-37,55 EUR"),
                            ("33,09 EUR", "33,10 EUR"), ("01.04.2021", "30.02.2021")] {
        let changed = stock.replacingOccurrences(of: before, with: after)
        let invalid = parsePDFText(changed, context: context)
        try require(changed != stock && !invalid.errors.isEmpty && invalid.transactions.isEmpty && invalid.securities.isEmpty,
                    "Stock dividend quantity, allocation, valuation and tax conflicts block all legs")
        count += 1
    }
    var foreign = context
    foreign.existingSecurities = [Security(id: "old", name: "Keep", currency: "USD", isin: "NL00150001Q9")]
    for target in [foreign, ImportContext(accountId: "cash", accountCurrency: "EUR")] {
        let invalid = parsePDFText(stock, context: target)
        try require(!invalid.errors.isEmpty && invalid.transactions.isEmpty && invalid.securities.isEmpty,
                    "A stock dividend with an unverified existing currency or missing portfolio leaves no partial securities or cash rows")
        count += 1
    }
    let closing = try source("FlatExDegiroRechnungsabschluss01.txt")
    for (before, after) in [("-530,53 EUR", "-530,54 EUR"), ("Summe Zinsen: -8,21 EUR", "Summe Zinsen: -8,22 EUR"),
                            ("Einbehaltene Steuer: 0,00 EUR", "Einbehaltene Steuer: 1,00 EUR"),
                            ("6,250 %", "0,000 %"), ("01.04.2026 - 30.06.2026 -525,55", "02.04.2026 - 30.06.2026 -525,55")] {
        let changed = closing.replacingOccurrences(of: before, with: after)
        let invalid = parsePDFText(changed, context: context)
        try require(changed != closing && !invalid.errors.isEmpty && invalid.transactions.isEmpty,
                    "The interest closing rejects balance, interest, tax, rate and period conflicts")
        count += 1
    }
    let fee = try source("FlatExDegiroDividendeReinvestGebuehren01.txt")
    let existingReference = try JSONSerialization.jsonObject(with: Data(contentsOf: folder.appendingPathComponent("existing.pp-0.90.0.json"))) as! [String: Any]
    let expected = (((existingReference["cases"] as! [[String: Any]])[0])["transactions"] as! [[String: Any]])[0]
    var existing = context
    existing.existingSecurities = [Security(id: "existing", name: "Keep", currency: "USD", isin: "GB0002374006")]
    let preview = parsePDFText(fee, context: existing)
    try require(preview.errors.isEmpty && preview.securities.isEmpty && preview.transactions.count == 1
                && preview.transactions[0].securityId == "existing"
                && Decimal(string: preview.transactions[0].amount).map { $0 * 100 } == Decimal(string: expected["amount"] as! String)
                && units(originalScaleImportUnits(preview.transactions[0])) == units(expected["units"] as! [[String: Any]]),
                "The reinvestment fee retains an existing foreign security and original empty units")
    return count + 1
}
