import Foundation
import PortfolioCore
import PortfolioIO

func runFinTechRedemptionChecks() throws -> Int {
    let folder = CheckPaths.repository.appendingPathComponent("reference/fintechgroupbank-redemptions")
    let oracle = try JSONSerialization.jsonObject(with: Data(contentsOf: folder.appendingPathComponent("original.pp-0.90.0.json"))) as! [String: Any]
    let context = ImportContext(accountId: "cash", portfolioId: "depot", accountCurrency: "EUR")
    let protected: Set<String> = ["FinTechWertpapierAusgang06.txt"]
    let corrected = try JSONSerialization.jsonObject(with: Data(contentsOf: folder.appendingPathComponent("corrected.incoming.json"))) as! [String: Any]
    let incoming = Dictionary(uniqueKeysWithValues: (corrected["cases"] as! [[String: Any]]).map { ($0["file"] as! String, $0) })
    let keys = ["type", "amount", "currency", "forexAmount", "forexCurrency", "exchangeRate"]
    func units(_ values: [[String: Any]]) -> [[String?]] { values.map { value in keys.map { value[$0] as? String } } }
    var count = 0
    for example in oracle["cases"] as! [[String: Any]] {
        let file = example["file"] as! String
        let raw = String(decoding: try Data(contentsOf: folder.appendingPathComponent(file)), as: UTF8.self)
        let preview = parsePDFText(raw, context: context)
        if protected.contains(file) {
            try require(!preview.errors.isEmpty && preview.transactions.isEmpty && preview.securities.isEmpty,
                        "Unverified incoming values or zero-cash outgoing type blocks the document: \(file)")
            count += 1
            continue
        }
        let expected = (incoming[file] ?? example)["transactions"] as! [[String: Any]]
        if incoming[file] != nil {
            try require(!preview.warnings.isEmpty, "A source-derived acquisition value is visible in the incoming preview")
        }
        let bookings = preview.transactions.filter { $0.ownerType == "portfolio" || $0.crossEntryId == nil }
        try require(preview.errors.isEmpty && bookings.count == expected.count, "Flatex redemption original count: \(file) \(preview.errors)")
        count += 1
        for (booking, original) in zip(bookings, expected) {
            let security = preview.securities.first { $0.id == booking.securityId }
            try require(booking.type == original["type"] as? String && booking.currency == original["currency"] as? String
                && booking.date == (original["date"] as! String) + ":00" && booking.note == original["note"] as? String
                && Decimal(string: booking.amount).map { $0 * 100 } == Decimal(string: original["amount"] as! String)
                && Decimal(string: booking.shares).map { $0 * 100_000_000 } == Decimal(string: original["shares"] as! String)
                && security?.isin == original["isin"] as? String && security?.currency == original["securityCurrency"] as? String
                && units(originalScaleImportUnits(booking)) == units(original["units"] as! [[String: Any]]),
                "Flatex redemption exact original fields: \(file)")
            if booking.type == "TAX_REFUND" {
                try require(preview.linkedBookingIds(including: [booking.id]).count == 3, "Redemption refund remains linked to both sale sides")
            }
            count += 1
        }
    }
    let raw = String(decoding: try Data(contentsOf: folder.appendingPathComponent("FinTechWertpapierAusgang01.txt")), as: UTF8.self)
    for (before, after) in [("2.867,88", "2.867,89"), ("325,000000", "326,000000"), ("382,12", "382,13"),
                            ("Fälligkeitstag", "Unknown date"), ("Einbeh. Steuer*", "Unknown charge*"),
                            ("Steuer    : 382,12", "Steuer    : 382,13")] {
        let broken = raw.replacingOccurrences(of: before, with: after)
        let preview = parsePDFText(broken, context: context)
        try require(broken != raw && !preview.errors.isEmpty && preview.transactions.isEmpty && preview.securities.isEmpty,
                    "An inconsistent amount, quantity, tax or unrecognized field blocks the whole redemption")
        count += 1
    }
    let bond = String(decoding: try Data(contentsOf: folder.appendingPathComponent("biwAGWertpapierEingang01.txt")), as: UTF8.self)
    let withoutCash = parsePDFText(bond, context: ImportContext(accountId: "", portfolioId: "depot", accountCurrency: "USD"))
    try require(withoutCash.errors.isEmpty && withoutCash.transactions.count == 1
                && withoutCash.transactions[0].shares == "250" && withoutCash.transactions[0].amount == "7517.59",
                "Incoming nominal is represented as 250 units at the full printed price without a cash booking")
    count += 1
    for (before, after) in [("1,000000", "1,100000"), ("0,00 EUR", "1,00 EUR"),
                            ("30,070360", "30,0703600000000000000000000000000000000000"),
                            ("30,070360", "30,07")] {
        let changed = bond.replacingOccurrences(of: before, with: after)
        let rejected = parsePDFText(changed, context: context)
        try require(changed != bond && !rejected.errors.isEmpty && rejected.transactions.isEmpty && rejected.securities.isEmpty,
                    "Incoming lots reject an unsupported rate, tax, price precision or ambiguous cent value")
        count += 1
    }
    return count
}
