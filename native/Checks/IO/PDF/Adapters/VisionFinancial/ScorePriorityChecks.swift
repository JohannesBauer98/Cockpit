import Foundation
import PortfolioCore
import PortfolioIO

private struct ScorePriorityOracle: Decodable {
    struct Unit: Decodable {
        let type: String
        let currency: String
        let amount: String
        let forexCurrency: String?
        let forexAmount: String?
        let exchangeRate: String?

        var native: TransactionUnit {
            TransactionUnit(type: type, amount: ScorePriorityOracle.unscale(amount, by: 100), currency: currency,
                forexAmount: forexAmount.map { ScorePriorityOracle.unscale($0, by: 100) }, forexCurrency: forexCurrency,
                exchangeRate: exchangeRate.map { ScorePriorityOracle.unscale($0, by: 1) })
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

private struct ScorePriorityCoverage: Decodable {
    let oracleMatched: [String]
    let protected: [String]
}

func runScorePriorityChecks() throws -> Int {
    let root = CheckPaths.repository.appendingPathComponent("reference/scorepriorityinc")
    let account = Account(id: "usd", name: "USD", currency: "USD")
    let portfolio = Portfolio(id: "p", name: "Score Priority", referenceAccountId: account.id)
    let context = ImportContext(accountId: account.id, portfolioId: portfolio.id, accountCurrency: account.currency)
    func oracle(from folder: URL) throws -> ScorePriorityOracle {
        try JSONDecoder().decode(ScorePriorityOracle.self,
            from: Data(contentsOf: folder.appendingPathComponent("original.pp-0.90.0.json")))
    }
    let original = try oracle(from: root)
    let derived = root.appendingPathComponent("derived")
    let extra = try oracle(from: derived)
    let coverage = try JSONDecoder().decode(ScorePriorityCoverage.self,
        from: Data(contentsOf: root.appendingPathComponent("coverage.json")))
    let accepted = original.cases.filter { coverage.oracleMatched.contains($0.file) }
    let protected = original.cases.filter { coverage.protected.contains($0.file) }
    try require(original.cases.map(\.file) == coverage.oracleMatched + coverage.protected
        && accepted.map { $0.transactions.count } == [10, 2, 13]
        && protected.count == 1 && protected[0].file == "AccountStatement04.txt"
        && protected[0].transactions.count == 9
        && protected[0].transactions.filter { $0.failure?.contains("09609") == true }.count == 1
        && original.cases.allSatisfy { $0.errors.isEmpty && $0.skippedItems.isEmpty },
        "Score Priority public corpus and original CUSIP failure")
    try require(extra.cases.count == 1 && extra.cases.first?.transactions.count == 8
        && extra.cases.first?.transactions.map(\.type)
        == ["BUY", "BUY", "DIVIDENDS", "DIVIDENDS", "DELIVERY_INBOUND", "DELIVERY_INBOUND", "FEES", "DIVIDENDS"],
        "Score Priority derived journal coverage")

    var count = 2
    func fixture(_ name: String, in folder: URL? = nil) throws -> String {
        String(decoding: try Data(contentsOf: (folder ?? root).appendingPathComponent(name)), as: UTF8.self)
    }
    func reject(_ raw: String, _ label: String, in destination: ImportContext? = nil) throws {
        let result = parsePDFText(raw, context: destination ?? context)
        try require(result.errors.count == 1 && result.transactions.isEmpty && result.securities.isEmpty,
            "Score Priority protects \(label): \(result.errors)")
        count += 1
    }

    func check(_ test: ScorePriorityOracle.Case, raw: String) throws {
        let result = parsePDFText(raw, context: context)
        let financial = result.transactions.filter { $0.ownerType == "portfolio" || $0.crossEntryId == nil }
        try require(test.errors.isEmpty && result.errors.isEmpty
            && result.source == "Score Priority Corp. / Just2Trade US" && financial.count == test.transactions.count,
            "ScorePriority original preview \(test.file): \(result.errors)")
        count += 1
        try require(test.skippedItems.isEmpty && result.skippedItems?.isEmpty != false, "Score Priority has no omitted rows")
        count += 1
        for (transaction, original) in zip(financial, test.transactions) {
            let security = result.securities.first { $0.id == transaction.securityId }
            try require(original.failure == nil && transaction.type == original.type
                && transaction.date == ScorePriorityOracle.time(original.date) && transaction.currency == original.currency
                && transaction.amount == ScorePriorityOracle.unscale(original.amount, by: 100)
                && transaction.shares == ScorePriorityOracle.unscale(original.shares, by: 100_000_000)
                && transaction.note == original.note && transaction.exDate == original.exDate.map(ScorePriorityOracle.time)
                && transaction.units == original.units.map(\.native) && security?.isin == original.isin
                && security?.currency == original.securityCurrency && security?.wkn == original.wkn
                && security?.ticker == original.ticker
                && security?.name == original.securityName,
                "ScorePriority original row \(test.file) \(original.type) \(original.date)")
            if ["BUY", "SELL"].contains(original.type), let pair = transaction.crossEntryId {
                let peers = result.transactions.filter { $0.ownerType == "account" && $0.crossEntryId == pair }
                try require(peers.count == 1 && transaction.ownerId == portfolio.id && peers[0].ownerId == account.id
                    && peers[0].date == transaction.date && peers[0].type == transaction.type
                    && peers[0].amount == transaction.amount && peers[0].units.isEmpty
                    && peers[0].shares == "0" && peers[0].securityId == transaction.securityId,
                    "ScorePriority buy/sell counter-entry")
            } else {
                let owner = original.type == "DELIVERY_INBOUND" ? portfolio.id : account.id
                try require(!["BUY", "SELL"].contains(original.type) && transaction.ownerId == owner
                    && transaction.crossEntryId == nil, "ScorePriority standalone transaction")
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
            "ScorePriority XML roundtrip \(test.file)")
        count += 1
    }

    for test in accepted {
        try check(test, raw: fixture(test.file))
    }
    for test in protected {
        try reject(try fixture(test.file), test.file)
    }
    for test in extra.cases {
        try check(test, raw: fixture(test.file, in: derived))
    }
    let first = try fixture("AccountStatement01.txt")
    let second = try fixture("AccountStatement02.txt")
    let third = try fixture("AccountStatement03.txt")
    try reject(first.replacingOccurrences(of: "Score Priority Corp", with: "Andere Bank"), "issuer")
    try reject(first.replacingOccurrences(of: "Sell 2 566.20 1,132.39", with: "Sell 2 566.20 1,131.39"),
        "inconsistent sale net")
    try reject(first.replacingOccurrences(of: "14 067901108 Return of Capital 1.26", with: "14 067901108 Return of Capital 1.25"),
        "unbalanced return of capital")
    try reject(first.replacingOccurrences(of: "067901108 Foreign Withholding", with: "64110L106 Foreign Withholding"),
        "unrelated withholding CUSIP")
    try reject(first.replacingOccurrences(of: "Sep 17 For Sec Withhold:", with: "Sep 18 For Sec Withhold:"), "withholding date")
    try reject(first.replacingOccurrences(of: "Page 5 of 6", with: "Page 6 of 6"), "nonconsecutive pages")
    try reject(first.replacingOccurrences(of: "Account Activity Details (Continued from previous page)", with: "Additional Activity"),
        "missing continuation page heading")
    try reject(first.replacingOccurrences(of: "ACCOUNT NUMBER: 12345678\nHojn Doe", with: "ACCOUNT NUMBER: 12345679\nHojn Doe"),
        "continuation account")
    try reject(second.replacingOccurrences(of: "Incoming Wire", with: "Outgoing Wire"), "wire direction")
    try reject(third.replacingOccurrences(of: "Jun 23 Cil Allocation", with: "Jul 23 Cil Allocation"), "outside statement period")
    try reject(first, "missing depot", in: ImportContext(accountId: account.id, accountCurrency: account.currency))
    try reject(second, "wrong currency", in: ImportContext(accountId: "eur", portfolioId: portfolio.id, accountCurrency: "EUR"))
    print("Score Priority: \(count) Prüfungen")
    return count
}

struct ScorePriorityCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.scorepriority"
  static func run() async throws -> Int { try runScorePriorityChecks() }
}
