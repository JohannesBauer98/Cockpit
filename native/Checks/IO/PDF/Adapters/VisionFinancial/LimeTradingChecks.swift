import Foundation
import PortfolioCore
import PortfolioIO

private struct LimeTradingOracle: Decodable {
    struct Unit: Decodable {
        let type: String
        let currency: String
        let amount: String
        let forexCurrency: String?
        let forexAmount: String?
        let exchangeRate: String?

        var native: TransactionUnit {
            TransactionUnit(type: type, amount: LimeTradingOracle.unscale(amount, by: 100), currency: currency,
                forexAmount: forexAmount.map { LimeTradingOracle.unscale($0, by: 100) }, forexCurrency: forexCurrency,
                exchangeRate: exchangeRate.map { LimeTradingOracle.unscale($0, by: 1) })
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

    struct Case: Decodable {
        let file: String
        let transactions: [Row]
        let skippedItems: [String]
        let errors: [String]
    }
    let cases: [Case]

    static func unscale(_ value: String, by divisor: Decimal) -> String {
        let decimal = Decimal(string: value, locale: Locale(identifier: "en_US_POSIX"))! / divisor
        return NSDecimalNumber(decimal: decimal).stringValue
    }

    static func time(_ date: String) -> String { date.count == 16 ? date + ":00" : date }
}

private struct LimeTradingCoverage: Decodable {
    let oracleMatched: [String]
    let protected: [String]
}

func runLimeTradingChecks() throws -> Int {
    let root = CheckPaths.repository.appendingPathComponent("reference/limetradingcorp")
    let account = Account(id: "usd", name: "USD", currency: "USD")
    let portfolio = Portfolio(id: "p", name: "Lime Trading", referenceAccountId: account.id)
    let context = ImportContext(accountId: account.id, portfolioId: portfolio.id, accountCurrency: account.currency)
    func oracle(from folder: URL) throws -> LimeTradingOracle {
        try JSONDecoder().decode(LimeTradingOracle.self,
            from: Data(contentsOf: folder.appendingPathComponent("original.pp-0.90.0.json")))
    }
    let original = try oracle(from: root)
    let derived = root.appendingPathComponent("derived")
    let extra = try oracle(from: derived)
    let coverage = try JSONDecoder().decode(LimeTradingCoverage.self,
        from: Data(contentsOf: root.appendingPathComponent("coverage.json")))
    try require(original.cases.map(\.file) == coverage.oracleMatched && coverage.protected.isEmpty
        && original.cases.map { $0.transactions.count } == [10, 7],
        "Lime Trading public corpus and original bookings")
    try require(extra.cases.count == 1 && extra.cases.first?.transactions.map(\.type)
        == ["DELIVERY_INBOUND", "FEES", "DIVIDENDS"], "Lime Trading derived journal coverage")

    var count = 2
    func fixture(_ name: String, in folder: URL? = nil) throws -> String {
        String(decoding: try Data(contentsOf: (folder ?? root).appendingPathComponent(name)), as: UTF8.self)
    }
    func reject(_ raw: String, _ label: String, in destination: ImportContext? = nil) throws {
        let result = parsePDFText(raw, context: destination ?? context)
        try require(result.errors.count == 1 && result.transactions.isEmpty && result.securities.isEmpty,
            "Lime Trading protects \(label): \(result.errors)")
        count += 1
    }

    func check(_ test: LimeTradingOracle.Case, raw: String) throws {
        let result = parsePDFText(raw, context: context)
        let financial = result.transactions.filter { $0.ownerType == "portfolio" || $0.crossEntryId == nil }
        try require(test.errors.isEmpty && result.errors.isEmpty
            && result.source == "Lime Trading Corp." && financial.count == test.transactions.count,
            "LimeTrading original preview \(test.file): \(result.errors)")
        count += 1
        try require(test.skippedItems.isEmpty && result.skippedItems?.isEmpty != false, "Lime Trading has no omitted rows")
        count += 1
        for (transaction, original) in zip(financial, test.transactions) {
            let security = result.securities.first { $0.id == transaction.securityId }
            try require(original.failure == nil && transaction.type == original.type
                && transaction.date == LimeTradingOracle.time(original.date) && transaction.currency == original.currency
                && transaction.amount == LimeTradingOracle.unscale(original.amount, by: 100)
                && transaction.shares == LimeTradingOracle.unscale(original.shares, by: 100_000_000)
                && transaction.note == original.note && transaction.exDate == original.exDate.map(LimeTradingOracle.time)
                && transaction.units == original.units.map(\.native) && security?.isin == original.isin
                && security?.currency == original.securityCurrency && security?.wkn == original.wkn
                && security?.ticker == original.ticker
                && security?.name == original.securityName,
                "LimeTrading original row \(test.file) \(original.type) \(original.date)")
            if ["BUY", "SELL"].contains(original.type), let pair = transaction.crossEntryId {
                let peers = result.transactions.filter { $0.ownerType == "account" && $0.crossEntryId == pair }
                try require(peers.count == 1 && transaction.ownerId == portfolio.id && peers[0].ownerId == account.id
                    && peers[0].date == transaction.date && peers[0].type == transaction.type
                    && peers[0].amount == transaction.amount && peers[0].units.isEmpty
                    && peers[0].shares == "0" && peers[0].securityId == transaction.securityId,
                    "LimeTrading buy/sell counter-entry")
            } else {
                let owner = original.type == "DELIVERY_INBOUND" ? portfolio.id : account.id
                try require(!["BUY", "SELL"].contains(original.type) && transaction.ownerId == owner
                    && transaction.crossEntryId == nil, "LimeTrading standalone transaction")
            }
            count += 2
        }
        var document = PortfolioDocument()
        document.accounts = [account]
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
            "LimeTrading XML roundtrip \(test.file)")
        count += 1
    }

    for test in original.cases {
        try check(test, raw: fixture(test.file))
    }
    for test in extra.cases {
        try check(test, raw: fixture(test.file, in: derived))
    }
    let first = try fixture("AccountStatement01.txt")
    let second = try fixture("AccountStatement02.txt")
    let journal = try fixture("JournalLayouts.txt", in: derived)
    try reject(first.replacingOccurrences(of: "Lime Trading Corp", with: "Andere Bank"), "issuer")
    try reject(first.replacingOccurrences(of: "Sell 20 24.0901 481.79", with: "Sell 20 24.0901 480.79"),
        "inconsistent sale net")
    try reject(first.replacingOccurrences(of: "Wire In Ref #:", with: "Wire Out Ref #:"), "wire direction")
    try reject(second.replacingOccurrences(of: "Aug 15 Nra Withhold:", with: "Aug 16 Nra Withhold:"), "withholding date")
    try reject(second.replacingOccurrences(of: "29273V100 NRA Withhold", with: "12485U102 NRA Withhold"), "withholding CUSIP")
    try reject(second.replacingOccurrences(of: "Any Nra Withholding Adjustment 12485U102",
        with: "Any Nra Withholding Adjustment 12485U10"), "invalid refund CUSIP")
    try reject(second.replacingOccurrences(of: "Aug 21 Energy Transfer", with: "Sep 21 Energy Transfer"), "out of period")
    try reject(second.replacingOccurrences(of: "Account Activity Details", with: "Account Activity Details\nAccount Activity Details"),
        "ambiguous activity sections")
    try reject(journal.replacingOccurrences(of: "09075P105 Journal", with: "09075 Journal"), "short spinoff CUSIP")
    try reject(first, "missing depot", in: ImportContext(accountId: account.id, accountCurrency: account.currency))
    try reject(second, "wrong currency", in: ImportContext(accountId: "eur", portfolioId: portfolio.id, accountCurrency: "EUR"))
    let existing = Security(id: "existing", name: "Vorhandene Anlage", currency: "USD", wkn: "756109104")
    let reused = parsePDFText(second, context: ImportContext(accountId: account.id, portfolioId: portfolio.id,
        existingSecurities: [existing], accountCurrency: account.currency))
    try require(reused.errors.isEmpty && reused.securities.allSatisfy { $0.wkn != existing.wkn }
        && reused.transactions.filter({ $0.securityId == existing.id }).count == 3,
        "Lime Trading reuses one existing CUSIP")
    count += 1
    try reject(second, "duplicate CUSIP", in: ImportContext(accountId: account.id, portfolioId: portfolio.id,
        existingSecurities: [existing, Security(id: "duplicate", name: "Andere Anlage", currency: "USD", wkn: "756109104")],
        accountCurrency: account.currency))
    print("Lime Trading: \(count) Prüfungen")
    return count
}

struct LimeTradingCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.limetrading"
  static func run() async throws -> Int { try runLimeTradingChecks() }
}
