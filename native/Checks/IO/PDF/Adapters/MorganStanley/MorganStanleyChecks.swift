import Foundation
import PortfolioCore
import PortfolioIO

private struct MorganStanleyOracle: Decodable {
    struct Unit: Decodable {
        let type: String
        let currency: String
        let amount: String
        let forexCurrency: String?
        let forexAmount: String?
        let exchangeRate: String?

        var native: TransactionUnit {
            TransactionUnit(type: type, amount: MorganStanleyOracle.unscale(amount, by: 100), currency: currency,
                forexAmount: forexAmount.map { MorganStanleyOracle.unscale($0, by: 100) }, forexCurrency: forexCurrency,
                exchangeRate: exchangeRate.map { MorganStanleyOracle.unscale($0, by: 1) })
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

    struct Skipped: Decodable {
        let reason: String
        let date: String
        let amount: String
        let currency: String
        let shares: String
        let isin: String?
    }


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

private struct MorganStanleyCoverage: Decodable {
    let oracleMatched: [String]
    let protected: [String]
}

func runMorganStanleyChecks() throws -> Int {
    let root = CheckPaths.repository.appendingPathComponent("reference/morganstanley")
    let accounts = [Account(id: "usd", name: "USD", currency: "USD")]
    let byCurrency = Dictionary(uniqueKeysWithValues: accounts.map { ($0.currency, $0.id) })
    let portfolio = Portfolio(id: "p", name: "MorganStanley", referenceAccountId: "usd")
    let context = ImportContext(accountId: "usd", portfolioId: portfolio.id, accountCurrency: "USD",
        currencyAccountIds: byCurrency)
    func readOracle(_ name: String, from folder: URL) throws -> MorganStanleyOracle {
        try JSONDecoder().decode(MorganStanleyOracle.self, from: Data(contentsOf: folder.appendingPathComponent(name)))
    }
    let oracle = try readOracle("original.pp-0.90.0.json", from: root)
    let coverage = try JSONDecoder().decode(MorganStanleyCoverage.self,
        from: Data(contentsOf: root.appendingPathComponent("coverage.json")))
    let classified = coverage.oracleMatched + coverage.protected
    let accepted = oracle.cases.filter { coverage.oracleMatched.contains($0.file) }
    let blocked = oracle.cases.filter { coverage.protected.contains($0.file) }
    try require(accepted.reduce(0) { $0 + $1.transactions.count } == 17
        && accepted.flatMap(\.skippedItems).count == 3
        && blocked.flatMap(\.transactions).count == 4
        && blocked.flatMap(\.transactions).allSatisfy { $0.failure != nil },
        "MorganStanley accepted rows and original failures")
    try require(Set(classified).count == classified.count && classified.count == 8 && coverage.oracleMatched.count == 7
        && Set(classified) == Set(oracle.cases.map(\.file)), "MorganStanley complete public corpus inventory")

    var count = 2
    func fixture(_ name: String, from folder: URL? = nil) throws -> String {
        String(decoding: try Data(contentsOf: (folder ?? root).appendingPathComponent(name)), as: UTF8.self)
    }
    func reject(_ raw: String, _ label: String, in destination: ImportContext? = nil) throws {
        let result = parsePDFText(raw, context: destination ?? context)
        try require(result.errors.count == 1 && result.transactions.isEmpty && result.securities.isEmpty,
            "MorganStanley protects \(label): \(result.errors)")
        count += 1
    }

    for test in blocked {
        try reject(try fixture(test.file), test.file)
    }

    func check(_ test: MorganStanleyOracle.Case, raw: String) throws {
        let result = parsePDFText(raw, context: context)
        let financial = result.transactions.filter { $0.ownerType == "portfolio" || $0.crossEntryId == nil }
        try require(test.errors.isEmpty && result.errors.isEmpty
            && result.source == "Morgan Stanley Smith Barney LLC" && financial.count == test.transactions.count,
            "MorganStanley original preview \(test.file): \(result.errors)")
        count += 1
        let skipped = result.skippedItems ?? []
        try require(skipped.count == test.skippedItems.count, "Morgan Stanley omitted rows count")
        count += 1
        for (actual, expected) in zip(skipped, test.skippedItems) {
            try require(actual.reason == expected.reason && actual.date == MorganStanleyOracle.time(expected.date)
                && actual.currency == expected.currency && actual.amount == expected.amount
                && actual.shares == expected.shares && actual.isin == expected.isin,
                "Morgan Stanley original skipped row")
            count += 1
        }
        for (transaction, original) in zip(financial, test.transactions) {
            let security = result.securities.first { $0.id == transaction.securityId }
            try require(original.failure == nil && transaction.type == original.type
                && transaction.date == MorganStanleyOracle.time(original.date) && transaction.currency == original.currency
                && transaction.amount == MorganStanleyOracle.unscale(original.amount, by: 100)
                && transaction.shares == MorganStanleyOracle.unscale(original.shares, by: 100_000_000)
                && transaction.note == original.note && transaction.exDate == original.exDate.map(MorganStanleyOracle.time)
                && transaction.units == original.units.map(\.native) && security?.isin == original.isin
                && security?.currency == original.securityCurrency && security?.wkn == original.wkn
                && security?.ticker == original.ticker
                && security?.name == original.securityName?.trimmingCharacters(in: .whitespaces),
                "MorganStanley original row \(test.file) \(original.type) \(original.date)")
            if ["BUY", "SELL"].contains(original.type), let pair = transaction.crossEntryId {
                let peers = result.transactions.filter { $0.ownerType == "account" && $0.crossEntryId == pair }
                try require(peers.count == 1 && transaction.ownerId == portfolio.id && peers[0].ownerId == byCurrency[original.currency]
                    && peers[0].date == transaction.date && peers[0].type == transaction.type
                    && peers[0].amount == transaction.amount && peers[0].units.isEmpty
                    && peers[0].shares == "0" && peers[0].securityId == transaction.securityId,
                    "MorganStanley buy/sell counter-entry")
            } else {
                let owner = original.type == "DELIVERY_INBOUND" ? portfolio.id : byCurrency[original.currency]
                try require(!["BUY", "SELL"].contains(original.type) && transaction.ownerId == owner
                    && transaction.crossEntryId == nil, "Morgan Stanley standalone transaction")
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
            "MorganStanley XML roundtrip \(test.file)")
        count += 1
    }

    for test in accepted {
        try check(test, raw: fixture(test.file))
    }
    let trade = try fixture("DividendReinvestment01.txt")
    try reject(trade.replacingOccurrences(of: "Morgan Stanley Smith Barney LLC", with: "Andere Bank"), "issuer")
    try reject(trade.replacingOccurrences(of: "Net Proceeds: $36.37", with: "Net Proceeds: $36.38"),
        "inconsistent reinvestment net amount")
    try reject(trade, "missing depot", in: ImportContext(accountId: "usd", accountCurrency: "USD"))
    try reject(trade, "wrong cash currency", in: ImportContext(accountId: "eur", portfolioId: portfolio.id,
        accountCurrency: "EUR"))
    try reject(trade, "conflicting CUSIP", in: ImportContext(accountId: "usd", portfolioId: portfolio.id,
        existingSecurities: [Security(id: "other-abc", name: "ABC", currency: "USD", wkn: "123456789",
            ticker: "ABC")], accountCurrency: "USD"))
    let release = try fixture("Release03.txt")
    try reject(release.replacingOccurrences(of: "Quantity Withheld: 9.0000", with: "Quantity Withheld: 10.0000"),
        "withheld quantity does not match")
    try reject(release.replacingOccurrences(of: "Primary Payment Method: WTC $2,638.22",
        with: "Primary Payment Method: CASH $2,638.22"), "unrecognized withholding method")
    let quarterly = try fixture("QuarterlyStatement02.txt")
    try reject(quarterly.replacingOccurrences(of: "Number of Shares 62.055 93.055", with: "Number of Shares 62.055 92.055"),
        "unreconciled share balance")
    try reject(quarterly.replacingOccurrences(of: "Proceeds Disbursement (132.88)", with: "Proceeds Disbursement (132.89)"),
        "unreconciled cash balance")
    let reinvestment = try fixture("QuarterlyStatement01.txt")
    try reject(reinvestment.replacingOccurrences(of: "(48.29) (41.05)", with: "(48.29) (41.06)"),
        "unreconciled reinvestment")
    print("MorganStanley: \(count) Prüfungen")
    return count
}

struct MorganStanleyCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.morganstanley"
  static func run() async throws -> Int { try runMorganStanleyChecks() }
}
