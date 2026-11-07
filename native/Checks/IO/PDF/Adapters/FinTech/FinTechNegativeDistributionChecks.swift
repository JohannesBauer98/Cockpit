import Foundation
import PortfolioCore
import PortfolioIO

func runFinTechNegativeDistributionChecks() throws -> Int {
    let folder = CheckPaths.repository.appendingPathComponent("reference/fintechgroupbank-negative-distribution")
    let source = String(decoding: try Data(contentsOf: folder.appendingPathComponent("FlatExDegiroDividende02.txt")), as: UTF8.self)
    let keys = ["type", "currency", "amount", "forexCurrency", "forexAmount", "exchangeRate"]
    func units(_ values: [[String: Any]]) -> [[String?]] { values.map { value in keys.map { value[$0] as? String } } }
    var count = 0
    for file in ["original.pp-0.90.0.json", "existing.pp-0.90.0.json"] {
        let original = try JSONSerialization.jsonObject(with: Data(contentsOf: folder.appendingPathComponent(file))) as! [String: Any]
        let expected = ((original["cases"] as! [[String: Any]])[0])["transactions"] as! [[String: Any]]
        var context = ImportContext(accountId: "cash", accountCurrency: "EUR")
        if file.hasPrefix("existing") {
            context.existingSecurities = [Security(id: "existing", name: "Keep", currency: "EUR", isin: "IE00BK1PV551")]
        }
        let preview = parsePDFText(source, context: context)
        try require(preview.errors.isEmpty && preview.transactions.count == 2 && expected.count == 2
                    && preview.securities.count == (context.existingSecurities.isEmpty ? 1 : 0),
                    "Negative Flatex distribution matches the original count and reuses an existing security: \(file) \(preview.errors)")
        count += 1
        for (booking, recorded) in zip(preview.transactions, expected) {
            try require(booking.type == recorded["type"] as? String && booking.currency == recorded["currency"] as? String
                && booking.note == recorded["note"] as? String && booking.date == (recorded["date"] as! String) + ":00"
                && booking.exDate == (recorded["exDate"] as? String).map { $0 + ":00" }
                && Decimal(string: booking.amount).map { $0 * 100 } == Decimal(string: recorded["amount"] as! String)
                && Decimal(string: booking.shares).map { $0 * 100_000_000 } == Decimal(string: recorded["shares"] as! String)
                && units(originalScaleImportUnits(booking)) == units(recorded["units"] as! [[String: Any]]),
                        "Negative Flatex distribution preserves exact original cash, quantity, notes, dates and ordered units")
            try require(preview.linkedBookingIds(including: [booking.id]) == Set(preview.transactions.map(\.id)),
                        "The positive distribution and larger tax debit are selected as one atomic group")
            count += 2
        }
        try require(preview.transactions.reduce(Decimal.zero, { $0 + ($1.type == "DIVIDENDS" ? 1 : -1) * Decimal(string: $1.amount)! }) == Decimal(string: "-68.18"),
                    "The linked Flatex distribution reproduces the printed negative settlement")
        count += 1
        var document = PortfolioDocument()
        document.accounts = [Account(id: "cash", name: "Cash", currency: "EUR")]
        document.securities = context.existingSecurities + preview.securities
        document.transactions = preview.transactions
        let reread = try parsePortfolioXML(exportPortfolioXML(document))
        try require(reread.transactions.count == 2 && zip(reread.transactions, preview.transactions).allSatisfy {
            $0.type == $1.type && $0.amount == $1.amount && $0.currency == $1.currency && $0.shares == $1.shares
                && $0.securityId == $1.securityId && $0.note == $1.note && $0.exDate == $1.exDate
                && units(originalScaleImportUnits($0)) == units(originalScaleImportUnits($1))
        }, "Both negative distribution legs preserve their financial fields during XML exchange")
        count += 1
    }
    let context = ImportContext(accountId: "cash", accountCurrency: "EUR")
    for (before, after) in [("-68,18 EUR", "-68,19 EUR"), ("0,2137000 USD", "0,3137000 USD"),
                            ("99,39 EUR", "99,40 EUR"), ("1,110600", "0,000000"),
                            ("02.03.2022", "30.02.2022")] {
        let changed = source.replacingOccurrences(of: before, with: after)
        let invalid = parsePDFText(changed, context: context)
        try require(changed != source && !invalid.errors.isEmpty && invalid.transactions.isEmpty && invalid.securities.isEmpty,
                    "A contradictory negative distribution blocks both legs and security creation")
        count += 1
    }
    let invalid = parsePDFText(source + "\nUnknown charge 1,00 EUR\n", context: context)
    try require(!invalid.errors.isEmpty && invalid.transactions.isEmpty && invalid.securities.isEmpty,
                "Unknown extra cash fields cannot be absorbed into the distribution tax debit")
    return count + 1
}
