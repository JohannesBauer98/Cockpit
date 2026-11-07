import Foundation
import PortfolioCore
import PortfolioIO

private struct AlpianOracle: Decodable {
    struct Unit: Decodable {
        let type: String
        let currency: String
        let amount: String
        let forexCurrency: String?
        let forexAmount: String?
        let exchangeRate: String?

        var native: TransactionUnit {
            TransactionUnit(type: type, amount: AlpianOracle.unscale(amount, by: 100), currency: currency,
                forexAmount: forexAmount.map { AlpianOracle.unscale($0, by: 100) }, forexCurrency: forexCurrency,
                exchangeRate: exchangeRate.map { AlpianOracle.unscale($0, by: 1) })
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
    struct Provenance: Decodable {
        struct ExistingSecurity: Decodable {
            let isin: String?
            let currency: String?
        }
        let existingSecurity: ExistingSecurity
    }

    let cases: [Case]
    let provenance: Provenance

    static func unscale(_ value: String, by divisor: Decimal) -> String {
        let decimal = Decimal(string: value, locale: Locale(identifier: "en_US_POSIX"))! / divisor
        return NSDecimalNumber(decimal: decimal).stringValue
    }

    static func time(_ date: String) -> String { date.count == 16 ? date + ":00" : date }
}

private struct AlpianCoverage: Decodable {
    let oracleMatched: [String]
    let protected: [String]
}

func runAlpianChecks() throws -> Int {
    let root = CheckPaths.repository.appendingPathComponent("reference/alpian")
    let accounts = [Account(id: "chf", name: "CHF", currency: "CHF")]
    let byCurrency = Dictionary(uniqueKeysWithValues: accounts.map { ($0.currency, $0.id) })
    let portfolio = Portfolio(id: "p", name: "Alpian", referenceAccountId: "chf")
    let context = ImportContext(accountId: "chf", portfolioId: portfolio.id, accountCurrency: "CHF",
        currencyAccountIds: byCurrency)
    let probes = root.appendingPathComponent("probes")
    func readOracle(_ name: String, from folder: URL) throws -> AlpianOracle {
        try JSONDecoder().decode(AlpianOracle.self, from: Data(contentsOf: folder.appendingPathComponent(name)))
    }
    let oracle = try readOracle("original.pp-0.90.0.json", from: root)
    let coverage = try JSONDecoder().decode(AlpianCoverage.self,
        from: Data(contentsOf: root.appendingPathComponent("coverage.json")))
    let classified = coverage.oracleMatched + coverage.protected
    let accepted = oracle.cases.filter { coverage.oracleMatched.contains($0.file) }
    let blocked = oracle.cases.filter { coverage.protected.contains($0.file) }
    try require(accepted.reduce(0) { $0 + $1.transactions.count } == 9
        && blocked.flatMap(\.transactions).count == 13
        && blocked.flatMap(\.transactions).allSatisfy { $0.failure != nil },
        "Alpian accepted rows and original failures")
    try require(Set(classified).count == classified.count && classified.count == 9 && coverage.oracleMatched.count == 7
        && Set(classified) == Set(oracle.cases.map(\.file)), "Alpian complete public corpus inventory")

    var count = 2
    func fixture(_ name: String, from folder: URL? = nil) throws -> String {
        String(decoding: try Data(contentsOf: (folder ?? root).appendingPathComponent(name)), as: UTF8.self)
    }
    func reject(_ raw: String, _ label: String, in destination: ImportContext? = nil) throws {
        let result = parsePDFText(raw, context: destination ?? context)
        try require(result.errors.count == 1 && result.transactions.isEmpty && result.securities.isEmpty,
            "Alpian protects \(label): \(result.errors)")
        count += 1
    }

    for test in blocked {
        try reject(try fixture(test.file), test.file)
    }

    func check(_ test: AlpianOracle.Case, raw: String, existing: [Security] = []) throws {
        var context = context
        context.existingSecurities = existing
        let result = parsePDFText(raw, context: context)
        let financial = result.transactions.filter { $0.ownerType == "portfolio" || $0.crossEntryId == nil }
        try require(test.errors.isEmpty && test.skippedItems.isEmpty
            && result.errors.isEmpty && (result.skippedItems ?? []).isEmpty
            && result.source == "Alpian SA" && financial.count == test.transactions.count,
            "Alpian original preview \(test.file): \(result.errors)")
        count += 1
        for (transaction, original) in zip(financial, test.transactions) {
            let security = (existing + result.securities).first { $0.id == transaction.securityId }
            try require(original.failure == nil && transaction.type == original.type
                && transaction.date == AlpianOracle.time(original.date) && transaction.currency == original.currency
                && transaction.amount == AlpianOracle.unscale(original.amount, by: 100)
                && transaction.shares == AlpianOracle.unscale(original.shares, by: 100_000_000)
                && transaction.note == original.note && transaction.exDate == original.exDate.map(AlpianOracle.time)
                && transaction.units == original.units.map(\.native) && security?.isin == original.isin
                && security?.currency == original.securityCurrency && security?.wkn == original.wkn
                && security?.ticker == original.ticker
                && security?.name == original.securityName?.trimmingCharacters(in: .whitespaces),
                "Alpian original row \(test.file) \(original.type) \(original.date)")
            if ["BUY", "SELL"].contains(original.type), let pair = transaction.crossEntryId {
                let peers = result.transactions.filter { $0.ownerType == "account" && $0.crossEntryId == pair }
                try require(peers.count == 1 && transaction.ownerId == portfolio.id && peers[0].ownerId == byCurrency[original.currency]
                    && peers[0].date == transaction.date && peers[0].type == transaction.type
                    && peers[0].amount == transaction.amount && peers[0].units.isEmpty
                    && peers[0].shares == "0" && peers[0].securityId == transaction.securityId,
                    "Alpian buy/sell counter-entry")
            } else {
                try require(!["BUY", "SELL"].contains(original.type) && transaction.ownerId == byCurrency[original.currency]
                    && transaction.crossEntryId == nil, "Alpian standalone transaction")
            }
            count += 2
        }
        var document = PortfolioDocument()
        document.accounts = accounts
        document.portfolios = [portfolio]
        document.securities = existing + result.securities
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
            "Alpian XML roundtrip \(test.file)")
        count += 1
    }

    for test in accepted {
        try check(test, raw: fixture(test.file))
    }
    for (filename, derived) in [("derived.pp-0.90.0.json", true), ("existing-chf.pp-0.90.0.json", false)] {
        let probe = try readOracle(filename, from: probes)
        let identified = probe.provenance.existingSecurity
        let securities: [Security]
        if let isin = identified.isin, let currency = identified.currency {
            securities = [Security(id: "reference-security", name: "Existing reference security", currency: currency, isin: isin)]
        } else {
            securities = []
        }
        for test in probe.cases {
            try check(test, raw: fixture(test.file, from: derived ? probes : root), existing: securities)
        }
    }

    let purchase = try fixture("Kauf01.txt")
    try reject(purchase.replacingOccurrences(of: "Alpian SA", with: "Andere Bank"), "issuer")
    try reject(purchase.replacingOccurrences(of: "EUR 71.370000000", with: "EUR 72.370000000"), "inconsistent gross amount")
    try reject(purchase.replacingOccurrences(of: "2023-12-12-10:19:19", with: "2023-12-11-10:19:19"),
        "inconsistent execution date")
    try reject(purchase, "missing depot", in: ImportContext(accountId: "chf", accountCurrency: "CHF"))
    try reject(purchase, "wrong cash currency", in: ImportContext(accountId: "usd", portfolioId: portfolio.id, accountCurrency: "USD"))
    try reject(purchase, "wrong existing security currency", in: ImportContext(accountId: "chf",
        portfolioId: portfolio.id, existingSecurities: [Security(id: "usd-security", name: "iShares Core MSCI Europe E",
            currency: "USD", isin: "IE00B4K48X80")], accountCurrency: "CHF"))

    let statement = try fixture("Kontoauszug01.txt")
    try reject(statement.replacingOccurrences(of: "23 May CHF 29,999.00", with: "23 May CHF 29,998.00"),
        "unreconciled balances")
    try reject(statement.replacingOccurrences(of: "Debit Internal Transfer", with: "Unknown internal transfer"),
        "unknown statement booking")
    try reject(statement.replacingOccurrences(of: "15 May 15 May", with: "15 May 31 Apr"), "impossible value date")

    let dividend = try fixture("Dividende01.txt")
    try reject(dividend.replacingOccurrences(of: "CHF 0.61", with: "CHF 0.62"), "inconsistent dividend tax")
    print("Alpian: \(count) Prüfungen")
    return count
}

struct AlpianCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.alpian"
  static func run() async throws -> Int { try runAlpianChecks() }
}
