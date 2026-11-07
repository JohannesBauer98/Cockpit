import Foundation
import PortfolioCore
import PortfolioIO

func runSBrokerAdditionalChecks() throws -> Int {
    let folder = CheckPaths.repository.appendingPathComponent("reference/sbroker-additional")
    let oracle = try JSONSerialization.jsonObject(with: Data(contentsOf: folder.appendingPathComponent("original.pp-0.90.0.json"))) as! [String: Any]
    let context = ImportContext(accountId: "cash", portfolioId: "depot", accountCurrency: "EUR")
    let keys = ["type", "amount", "currency", "forexAmount", "forexCurrency", "exchangeRate"]
    func units(_ values: [[String: Any]]) -> [[String?]] { values.map { value in keys.map { value[$0] as? String } } }
    func pairs(_ transactions: [Transaction]) -> [[String]] {
        Dictionary(grouping: transactions.filter { $0.crossEntryId != nil }, by: { $0.crossEntryId! })
            .values.map { $0.map(\.id).sorted() }.sorted { $0.lexicographicallyPrecedes($1) }
    }
    var count = 0
    for example in oracle["cases"] as! [[String: Any]] {
        let file = example["file"] as! String
        let raw = String(decoding: try Data(contentsOf: folder.appendingPathComponent(file)), as: UTF8.self)
        var target = context
        if file == "Verkauf01.txt" {
            target.pdfTransferAccount = Account(id: "refund", name: "Refund account", currency: "EUR")
        }
        let preview = parsePDFText(raw, context: target)
        let expected = example["transactions"] as! [[String: Any]]
        let bookings = preview.transactions.filter { $0.ownerType == "portfolio" || $0.crossEntryId == nil }
        try require(preview.errors.isEmpty && bookings.count == expected.count, "S Broker additional count: \(file) \(preview.errors)")
        count += 1
        for (booking, original) in zip(bookings, expected) {
            let security = preview.securities.first { $0.id == booking.securityId }
            try require(booking.type == original["type"] as? String && booking.currency == original["currency"] as? String
                && booking.date == (original["date"] as! String) + ":00" && booking.note == original["note"] as? String
                && Decimal(string: booking.amount).map { $0 * 100 } == Decimal(string: original["amount"] as! String)
                && Decimal(string: booking.shares).map { $0 * 100_000_000 } == Decimal(string: original["shares"] as! String)
                && security?.isin == original["isin"] as? String && security?.currency == original["securityCurrency"] as? String
                && units(originalScaleImportUnits(booking)) == units(original["units"] as! [[String: Any]]),
                "S Broker additional exact original fields: \(file)")
            if booking.type == "TAX_REFUND" && file.hasPrefix("Verkauf") {
                try require(booking.ownerId == (file == "Verkauf01.txt" ? "refund" : "cash"),
                            "The tax adjustment uses its explicitly selected destination")
                try require(preview.linkedBookingIds(including: [booking.id]).count == 3,
                            "The sale refund is selected with both trade sides")
            }
            count += 1
        }
        var document = PortfolioDocument()
        document.accounts = [Account(id: "cash", name: "Sale account", currency: "EUR"),
                             Account(id: "refund", name: "Refund account", currency: "EUR")]
        document.portfolios = [Portfolio(id: "depot", name: "Depot", referenceAccountId: "cash")]
        document.securities = preview.securities
        document.transactions = preview.transactions
        let reread = try parsePortfolioXML(exportPortfolioXML(document))
        try require(reread.transactions.count == preview.transactions.count
                    && pairs(reread.transactions) == pairs(preview.transactions)
                    && zip(reread.transactions.sorted { $0.id < $1.id }, preview.transactions.sorted { $0.id < $1.id }).allSatisfy {
                        $0.id == $1.id && $0.ownerId == $1.ownerId && $0.amount == $1.amount && $0.currency == $1.currency
                            && units(originalScaleImportUnits($0)) == units(originalScaleImportUnits($1))
                    }, "S Broker amounts, currency units and split cash destinations survive XML exchange")
        count += 1
    }
    let split = String(decoding: try Data(contentsOf: folder.appendingPathComponent("Verkauf01.txt")), as: UTF8.self)
    for counterpart in [Account?.none, Account(id: "cash", name: "Same account", currency: "EUR"),
                        Account(id: "refund", name: "Wrong currency", currency: "USD"),
                        Account(id: "refund", name: "Retired", currency: "EUR", retired: true)] {
        var target = context
        target.pdfTransferAccount = counterpart
        let rejected = parsePDFText(split, context: target)
        try require(!rejected.errors.isEmpty && rejected.transactions.isEmpty && rejected.securities.isEmpty,
                    "Different printed accounts need a distinct active counterpart with the refund currency")
        count += 1
    }
    let sale = String(decoding: try Data(contentsOf: folder.appendingPathComponent("Verkauf03.txt")), as: UTF8.self)
    for (before, after) in [("EUR 74,02", "EUR 74,03"), ("EUR 70,16", "EUR 70,17"),
                            ("11.05.2021 000000 00007", "11.05.2021 999999 00007")] {
        let changed = sale.replacingOccurrences(of: before, with: after)
        let rejected = parsePDFText(changed, context: context)
        try require(changed != sale && !rejected.errors.isEmpty && rejected.transactions.isEmpty && rejected.securities.isEmpty,
                    "A sale tax adjustment needs matching component totals and cash destinations")
        count += 1
    }
    let tax = String(decoding: try Data(contentsOf: folder.appendingPathComponent("Dividende09.txt")), as: UTF8.self)
    for (before, after) in [("EUR 0,65", "EUR 0,66"), ("EUR 11,90", "EUR 11,91"),
                            ("EUR/USD", "USD/EUR"), ("einbehaltene Kirchensteuer Ehegatte/Lebenspartner", "Unknown tax"),
                            ("USD 54,16", "USD 54,17")] {
        let changed = tax.replacingOccurrences(of: before, with: after)
        let rejected = parsePDFText(changed, context: context)
        try require(changed != tax && !rejected.errors.isEmpty && rejected.transactions.isEmpty && rejected.securities.isEmpty,
                    "An unrecognized tax, amount, liquidity, currency pair or income conflict blocks the accumulation statement")
        count += 1
    }
    let capital = String(decoding: try Data(contentsOf: folder.appendingPathComponent("Dividende08.txt")), as: UTF8.self)
    for (before, after) in [("0,89065 NOK", "0,99065 NOK"), ("10,8774", "9,8774"), ("4,67+ EUR", "4,67- EUR"),
                            ("S Broker AG & Co. KG", "Unknown institution")] {
        let changed = capital.replacingOccurrences(of: before, with: after)
        let rejected = parsePDFText(changed, context: context)
        try require(changed != capital && !rejected.errors.isEmpty && rejected.transactions.isEmpty && rejected.securities.isEmpty,
                    "A capital repayment needs a verified institution, quantity, unit amount and credit direction")
        count += 1
    }
    return count
}
