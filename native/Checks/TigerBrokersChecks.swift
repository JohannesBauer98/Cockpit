import Foundation
import PortfolioCore
import PortfolioIO

private struct TigerBrokersOracle: Decodable {
    struct Unit: Decodable {
        let type: String
        let currency: String
        let amount: String
        let forexCurrency: String?
        let forexAmount: String?
        let exchangeRate: String?

        var native: TransactionUnit {
            TransactionUnit(type: type, amount: TigerBrokersOracle.unscale(amount, by: 100), currency: currency,
                forexAmount: forexAmount.map { TigerBrokersOracle.unscale($0, by: 100) }, forexCurrency: forexCurrency,
                exchangeRate: exchangeRate.map { TigerBrokersOracle.unscale($0, by: 1) })
        }
    }

    struct Row: Decodable {
        let type: String
        let date: String
        let currency: String
        let amount: String
        let shares: String
        let isin: String?
        let wkn: String?
        let ticker: String?
        let securityCurrency: String?
        let securityName: String?
        let note: String?
        let exDate: String?
        let units: [Unit]
        let failure: String?
    }

    struct Skipped: Decodable { let reason: String? }


    struct Case: Decodable {
        let file: String
        let transactions: [Row]
        let skippedItems: [Skipped]
        let errors: [String]
    }
    let cases: [Case]

    static func unscale(_ value: String, by divisor: Decimal) -> String {
        let decimal = Decimal(string: value, locale: Locale(identifier: "en_US_POSIX"))! / divisor
        return NSDecimalNumber(decimal: decimal).stringValue
    }

    static func time(_ date: String) -> String { date.count == 16 ? date + ":00" : date }
}

private struct TigerBrokersCoverage: Decodable {
    let oracleMatched: [String]
    let protected: [String]
}

func runTigerBrokersChecks() throws -> Int {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("reference/tigerbrokerspteltd")
    let accounts = [Account(id: "usd", name: "USD", currency: "USD")]
    let byCurrency = Dictionary(uniqueKeysWithValues: accounts.map { ($0.currency, $0.id) })
    let portfolio = Portfolio(id: "p", name: "TigerBrokers", referenceAccountId: "usd")
    let context = ImportContext(accountId: "usd", portfolioId: portfolio.id, accountCurrency: "USD",
        currencyAccountIds: byCurrency)
    let probes = root.appendingPathComponent("probes")
    func readOracle(_ name: String, from folder: URL) throws -> TigerBrokersOracle {
        try JSONDecoder().decode(TigerBrokersOracle.self, from: Data(contentsOf: folder.appendingPathComponent(name)))
    }
    let oracle = try readOracle("original.pp-0.90.0.json", from: root)
    let coverage = try JSONDecoder().decode(TigerBrokersCoverage.self,
        from: Data(contentsOf: root.appendingPathComponent("coverage.json")))
    let classified = coverage.oracleMatched + coverage.protected
    let accepted = oracle.cases.filter { coverage.oracleMatched.contains($0.file) }
    let blocked = oracle.cases.filter { coverage.protected.contains($0.file) }
    try require(accepted.reduce(0) { $0 + $1.transactions.count } == 8
        && blocked.flatMap(\.transactions).count == 58
        && blocked.flatMap(\.transactions).allSatisfy { $0.failure == nil },
        "TigerBrokers accepted rows and original failures")
    try require(Set(classified).count == classified.count && classified.count == 11 && coverage.oracleMatched.count == 4
        && Set(classified) == Set(oracle.cases.map(\.file)), "TigerBrokers complete public corpus inventory")

    var count = 2
    func fixture(_ name: String, from folder: URL? = nil) throws -> String {
        String(decoding: try Data(contentsOf: (folder ?? root).appendingPathComponent(name)), as: UTF8.self)
    }
    func reject(_ raw: String, _ label: String, in destination: ImportContext? = nil) throws {
        let result = parsePDFText(raw, context: destination ?? context)
        try require(result.errors.count == 1 && result.transactions.isEmpty && result.securities.isEmpty,
            "TigerBrokers protects \(label): \(result.errors)")
        count += 1
    }

    for test in blocked {
        try reject(try fixture(test.file), test.file)
    }

    func check(_ test: TigerBrokersOracle.Case, raw: String) throws {
        let result = parsePDFText(raw, context: context)
        let financial = result.transactions.filter { $0.ownerType == "portfolio" || $0.crossEntryId == nil }
        try require(test.errors.isEmpty && test.skippedItems.isEmpty
            && result.errors.isEmpty && (result.skippedItems ?? []).isEmpty
            && result.source == "Tiger Brokers (Singapore) Pte. Ltd." && financial.count == test.transactions.count,
            "TigerBrokers original preview \(test.file): \(result.errors)")
        count += 1
        for (transaction, original) in zip(financial, test.transactions) {
            let security = result.securities.first { $0.id == transaction.securityId }
            try require(original.failure == nil && transaction.type == original.type
                && transaction.date == TigerBrokersOracle.time(original.date) && transaction.currency == original.currency
                && transaction.amount == TigerBrokersOracle.unscale(original.amount, by: 100)
                && transaction.shares == TigerBrokersOracle.unscale(original.shares, by: 100_000_000)
                && transaction.note == original.note && transaction.exDate == original.exDate.map(TigerBrokersOracle.time)
                && transaction.units == original.units.map(\.native) && security?.isin == original.isin
                && security?.currency == original.securityCurrency && security?.wkn == original.wkn
                && security?.ticker == original.ticker
                && security?.name == original.securityName?.trimmingCharacters(in: .whitespaces),
                "TigerBrokers original row \(test.file) \(original.type) \(original.date)")
            if ["BUY", "SELL"].contains(original.type), let pair = transaction.crossEntryId {
                let peers = result.transactions.filter { $0.ownerType == "account" && $0.crossEntryId == pair }
                try require(peers.count == 1 && transaction.ownerId == portfolio.id && peers[0].ownerId == byCurrency[original.currency]
                    && peers[0].date == transaction.date && peers[0].type == transaction.type
                    && peers[0].amount == transaction.amount && peers[0].units.isEmpty
                    && peers[0].shares == "0" && peers[0].securityId == transaction.securityId,
                    "TigerBrokers buy/sell counter-entry")
            } else {
                try require(!["BUY", "SELL"].contains(original.type) && transaction.ownerId == byCurrency[original.currency]
                    && transaction.crossEntryId == nil, "TigerBrokers standalone transaction")
            }
            count += 2
        }
        var document = PortfolioDocument()
        document.accounts = accounts
        document.portfolios = [portfolio]
        document.securities = result.securities
        document.transactions = result.transactions
        let read = try parsePortfolioXML(exportPortfolioXML(document))
        func pairs(_ rows: [Transaction]) -> Set<Set<String>> {
            Set(Dictionary(grouping: rows.filter { $0.crossEntryId != nil }, by: { $0.crossEntryId! })
                .values.map { Set($0.map(\.id)) })
        }
        let before = result.transactions.sorted { $0.id < $1.id }
        let after = read.transactions.sorted { $0.id < $1.id }
        try require(before.count == after.count && pairs(before) == pairs(after)
            && zip(before, after).allSatisfy { a, b in
                a.id == b.id && a.ownerType == b.ownerType && a.ownerId == b.ownerId && a.type == b.type
                    && a.date == b.date && a.amount == b.amount && a.currency == b.currency
                    && a.shares == b.shares && a.securityId == b.securityId && a.note == b.note && a.units == b.units
                    && a.exDate == b.exDate
            } && Set(read.securities.compactMap(\.isin)) == Set(document.securities.compactMap(\.isin))
            && Set(read.securities.compactMap(\.ticker)) == Set(document.securities.compactMap(\.ticker))
            && Set(read.securities.compactMap(\.wkn)) == Set(document.securities.compactMap(\.wkn)),
            "TigerBrokers XML roundtrip \(test.file)")
        count += 1
    }

    for test in accepted {
        try check(test, raw: fixture(test.file))
    }
    let derived = try readOracle("derived.pp-0.90.0.json", from: probes)
    try require(derived.cases.count == 5 && derived.cases.flatMap(\.transactions).count == 7, "Tiger Brokers derived inventory")
    count += 1
    for test in derived.cases {
        try check(test, raw: fixture(test.file, from: probes))
    }

    let trade = try fixture("AccountStatement03.txt")
    try reject(trade.replacingOccurrences(of: "Tiger Brokers (Singapore) PTE.LTD.", with: "Andere Bank"), "issuer")
    try reject(trade.replacingOccurrences(of: "261.58000 262.79 Commission", with: "261.58000 263.79 Commission"),
        "inconsistent trade gross")
    try reject(trade, "missing depot", in: ImportContext(accountId: "usd", accountCurrency: "USD"))
    try reject(trade, "wrong cash currency", in: ImportContext(accountId: "eur", portfolioId: portfolio.id,
        accountCurrency: "EUR"))
    try reject(trade, "wrong existing security currency", in: ImportContext(accountId: "usd",
        portfolioId: portfolio.id, existingSecurities: [Security(id: "eur-title", name: "QQQ", currency: "EUR",
            ticker: "QQQ")], accountCurrency: "USD"))
    let dividend = try fixture("AccountStatement02.txt")
    try reject(dividend.replacingOccurrences(of: "Cash Dividend 0.6381", with: "Cash Dividend 0.2572"),
        "inconsistent dividend shares")
    try reject(dividend.replacingOccurrences(of: "Cash Dividend 0.6381 USD per Share - Tax",
        with: "Cash Dividend 0.6382 USD per Share - Tax"), "unassigned withholding rate")
    let lateDividend = try fixture("AccountStatement09_late24.txt")
    try reject(lateDividend.replacingOccurrences(of: "Paid 63.17 0 Dividend tax: 9.48 53.69 USD",
        with: "Paid 63.17 0 Dividend tax: 9.48 53.70 USD"), "inconsistent dividend net amount")
    let settlement = try fixture("TradeSettlementAndDeposit.txt", from: probes)
    try reject(settlement.replacingOccurrences(of: "Settlement Fee: -0.00", with: "Settlement Fee: -0.14"),
        "omitted settlement fee")
    print("TigerBrokers: \(count) Prüfungen")
    return count
}
