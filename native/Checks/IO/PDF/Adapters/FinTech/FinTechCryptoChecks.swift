import Foundation
import PortfolioCore
import PortfolioIO

func runFinTechCryptoChecks() throws -> Int {
    let folder = CheckPaths.repository.appendingPathComponent("reference/fintechgroupbank-crypto")
    let oracle = try JSONSerialization.jsonObject(with: Data(contentsOf: folder.appendingPathComponent("original.pp-0.90.0.json"))) as! [String: Any]
    let context = ImportContext(accountId: "cash", portfolioId: "depot", accountCurrency: "EUR")
    let keys = ["type", "currency", "amount", "forexCurrency", "forexAmount", "exchangeRate"]
    func units(_ values: [[String: Any]]) -> [[String?]] { values.map { value in keys.map { value[$0] as? String } } }
    var count = 0
    for example in oracle["cases"] as! [[String: Any]] {
        let file = example["file"] as! String
        let text = String(decoding: try Data(contentsOf: folder.appendingPathComponent(file)), as: UTF8.self)
        let preview = parsePDFText(text, context: context)
        let expected = example["transactions"] as! [[String: Any]]
        let trades = preview.transactions.filter { $0.ownerType == "portfolio" }
        try require(preview.errors.isEmpty && trades.count == expected.count && preview.transactions.count == expected.count * 2,
                    "Flatex cryptocurrency trade count: \(file) \(preview.errors)")
        count += 1
        for (trade, original) in zip(trades, expected) {
            let security = preview.securities.first { $0.id == trade.securityId }
            try require(trade.type == original["type"] as? String && trade.currency == original["currency"] as? String
                && trade.date == (original["date"] as! String) + ":00" && trade.note == original["note"] as? String
                && Decimal(string: trade.amount).map { $0 * 100 } == Decimal(string: original["amount"] as! String)
                && Decimal(string: trade.shares).map { $0 * 100_000_000 } == Decimal(string: original["shares"] as! String)
                && security?.name == original["securityName"] as? String && security?.currency == original["securityCurrency"] as? String
                && security?.isin == nil && security?.wkn == nil
                && units(originalScaleImportUnits(trade)) == units(original["units"] as! [[String: Any]]),
                "Flatex cryptocurrency exact original financial fields: \(file)")
            try require(security?.ticker == (security?.name == "BITCOIN" ? "BTC" : "ETH")
                        && security?.feedProperties?["COINGECKOCOINID"] == (security?.ticker == "BTC" ? "bitcoin" : "ethereum"),
                        "Flatex cryptocurrency identities use the existing native coin resolver")
            let cash = preview.transactions.filter { $0.ownerType == "account" && $0.crossEntryId == trade.crossEntryId }
            try require(trade.crossEntryId != nil && cash.count == 1 && cash[0].amount == trade.amount
                        && cash[0].shares == "0" && cash[0].units.isEmpty,
                        "Flatex cryptocurrency cash counterpart does not duplicate quantities or costs")
            count += 3
        }
    }
    let buy = String(decoding: try Data(contentsOf: folder.appendingPathComponent("FlatExDegiroCryptoKauf01.txt")), as: UTF8.self)
    for (before, after) in [("-10,70 EUR", "-10,71 EUR"), ("76.064,2600", "86.064,2600"),
                            ("BITCOIN", "UNKNOWN COIN"), ("0,05 EUR", "0,05 USD"),
                            ("Tangany GmbH", "Unknown custodian"), ("Provision", "Unknown charge")] {
        let changed = buy.replacingOccurrences(of: before, with: after)
        let rejected = parsePDFText(changed, context: context)
        try require(changed != buy && !rejected.errors.isEmpty && rejected.transactions.isEmpty && rejected.securities.isEmpty,
                    "An unverified coin, custodian, currency, amount or charge blocks the entire crypto statement")
        count += 1
    }
    var existing = context
    existing.existingSecurities = [Security(id: "btc", name: "Existing Bitcoin", currency: "EUR", ticker: "BTC")]
    let reused = parsePDFText(buy, context: existing)
    try require(reused.errors.isEmpty && reused.securities.isEmpty && reused.transactions.first?.securityId == "btc",
                "An existing compatible BTC asset is reused with its original identity")
    count += 1
    existing.existingSecurities = [Security(id: "stock", name: "Unrelated BTC stock", currency: "EUR", isin: "US0378331005", ticker: "BTC")]
    let unrelated = parsePDFText(buy, context: existing)
    try require(!unrelated.errors.isEmpty && unrelated.transactions.isEmpty && unrelated.securities.isEmpty,
                "The crypto import cannot silently bind to an unrelated stock ticker")
    return count + 1
}
