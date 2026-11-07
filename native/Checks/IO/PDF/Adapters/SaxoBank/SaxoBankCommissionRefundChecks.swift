import Foundation
import PortfolioCore
import PortfolioIO

func runSaxoCommissionRefundChecks(_ source: String, root: URL) throws -> Int {
    let reference = try JSONSerialization.jsonObject(with: Data(contentsOf: root.appendingPathComponent("corrected.commission-refund.json"))) as! [String: Any]
    let expected = ((reference["cases"] as! [[String: Any]])[0])["transactions"] as! [[String: Any]]
    let context = ImportContext(accountId: "a", portfolioId: "p", accountCurrency: "CHF")
    let preview = parsePDFText(source, context: context)
    try require(preview.errors.isEmpty && preview.transactions.count == 3 && preview.securities.count == 1,
                "Saxo commission credit creates a sale pair and a separate refund: \(preview.errors)")
    var count = 1
    let bookings = preview.transactions.filter { $0.ownerType == "portfolio" || $0.crossEntryId == nil }
    let keys = ["type", "currency", "amount", "forexCurrency", "forexAmount", "exchangeRate"]
    func units(_ values: [[String: Any]]) -> [[String?]] { values.map { value in keys.map { value[$0] as? String } } }
    for (actual, recorded) in zip(bookings, expected) {
        let date = recorded["date"] as! String
        try require(actual.type == recorded["type"] as? String && actual.currency == recorded["currency"] as? String
                    && actual.date == (date.count == 16 ? date + ":00" : date) && actual.note == recorded["note"] as? String
                    && actual.exDate == nil
                    && Decimal(string: actual.amount).map { $0 * 100 } == Decimal(string: recorded["amount"] as! String)
                    && Decimal(string: actual.shares).map { $0 * 100_000_000 } == Decimal(string: recorded["shares"] as! String)
                    && units(originalScaleImportUnits(actual)) == units(recorded["units"] as! [[String: Any]]),
                    "Saxo sale and commission refund preserve the independently derived dates, amounts, quantities, notes and ordered units")
        try require(preview.linkedBookingIds(including: [actual.id]) == Set(preview.transactions.map(\.id)),
                    "Saxo sale and commission credit are selected together")
        count += 2
    }
    let security = preview.securities[0]
    try require(bookings.count == expected.count && security.isin == "CH0016999846" && security.ticker == "CSBGC7"
                && security.currency == "CHF" && security.name == "iShares Swiss Domestic Government Bnd 3-7 (CH) ETF",
                "Saxo commission credit retains the printed security identity and wrapped name")
    let cash = preview.transactions.filter { $0.ownerType == "account" }
    try require(cash.count == 2 && cash.allSatisfy { $0.ownerId == "a" }
                && cash.reduce(Decimal.zero, { $0 + Decimal(string: $1.amount)! }) == Decimal(string: "1130.17")
                && cash.first(where: { $0.type == "SELL" })?.units.isEmpty == true
                && preview.warnings.contains { $0.contains("commission credit") },
                "Saxo sale cash and refund sum to the printed CHF 1130.17 credit without duplicate costs")
    count += 2
    let document = PortfolioDocument(securities: preview.securities,
                                    accounts: [Account(id: "a", name: "Cash", currency: "CHF")],
                                    portfolios: [Portfolio(id: "p", name: "Depot", referenceAccountId: "a")],
                                    transactions: preview.transactions)
    let restored = try parsePortfolioXML(exportPortfolioXML(document))
    try require(restored.transactions.count == 3 && zip(restored.transactions.sorted { $0.id < $1.id }, preview.transactions.sorted { $0.id < $1.id }).allSatisfy {
        $0.type == $1.type && $0.ownerId == $1.ownerId && $0.amount == $1.amount && $0.shares == $1.shares
            && $0.currency == $1.currency && $0.securityId == $1.securityId && $0.note == $1.note && $0.date == $1.date
            && units(originalScaleImportUnits($0)) == units(originalScaleImportUnits($1))
    }, "Saxo commission refund, sale cash and all units survive XML exchange")
    count += 1
    for (before, after) in [("3,00 1,000000 0,00 3,00", "3,01 1,000000 0,00 3,01"),
                            ("Kundenprovisionsgu", "Unknown credit"), ("tschrift", "Missing credit label"),
                            ("49086666461 03-Nov-2025", "49086666461 31-Feb-2025"),
                            ("49086666461", "49088414311"), ("Menge -15,00", "Menge -16,00"),
                            ("Preis 75,4012 CHF", "Preis 76,4012 CHF"),
                            ("1.130,17", "1.130,18"), ("ID CHF CHF CHF", "ID USD CHF CHF")] {
        let changed = source.replacingOccurrences(of: before, with: after)
        let invalid = parsePDFText(changed, context: context)
        try require(changed != source && !invalid.errors.isEmpty && invalid.transactions.isEmpty && invalid.securities.isEmpty,
                    "A conflicting Saxo credit amount, label, date, ID, execution or currency blocks the complete statement")
        count += 1
    }
    let wrongAccount = parsePDFText(source, context: ImportContext(accountId: "a", portfolioId: "p", accountCurrency: "EUR"))
    try require(!wrongAccount.errors.isEmpty && wrongAccount.transactions.isEmpty && wrongAccount.securities.isEmpty,
                "Saxo commission credit needs the selected CHF settlement account")
    return count + 1
}
