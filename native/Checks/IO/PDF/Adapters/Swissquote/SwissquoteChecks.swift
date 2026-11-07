import Foundation
import PortfolioCore
import PortfolioIO

private struct SwissquoteOracle: Decodable {
    struct Unit: Decodable {
        let type: String
        let currency: String
        let amount: String
        let forexCurrency: String?
        let forexAmount: String?
        let exchangeRate: String?

        var native: TransactionUnit {
            TransactionUnit(type: type, amount: SwissquoteOracle.unscale(amount, by: 100), currency: currency,
                forexAmount: forexAmount.map { SwissquoteOracle.unscale($0, by: 100) }, forexCurrency: forexCurrency,
                exchangeRate: exchangeRate.map(SwissquoteOracle.normalizeRate))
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

    static func normalizeRate(_ raw: String) -> String {
        var value = Decimal(string: raw, locale: Locale(identifier: "en_US_POSIX"))!
        var rounded = Decimal()
        NSDecimalRound(&rounded, &value, 12, .plain)
        return NSDecimalNumber(decimal: rounded).stringValue
    }

    static func time(_ date: String) -> String { date.count == 16 ? date + ":00" : date }
}

private struct SwissquoteCoverage: Decodable {
    let oracleMatched: [String]
    let protected: [String]
}

func runSwissquoteChecks() throws -> Int {
    let root = CheckPaths.repository.appendingPathComponent("reference/swissquote")
    let accounts = ["CHF", "USD", "EUR"].map { Account(id: $0.lowercased(), name: $0, currency: $0) }
    let byCurrency = Dictionary(uniqueKeysWithValues: accounts.map { ($0.currency, $0.id) })
    let portfolio = Portfolio(id: "p", name: "Swissquote", referenceAccountId: "chf")
    let context = ImportContext(accountId: "chf", portfolioId: portfolio.id, accountCurrency: "CHF",
        currencyAccountIds: byCurrency)
    let probes = root.appendingPathComponent("probes")
    func readOracle(_ name: String, from folder: URL) throws -> SwissquoteOracle {
        try JSONDecoder().decode(SwissquoteOracle.self, from: Data(contentsOf: folder.appendingPathComponent(name)))
    }
    let oracle = try readOracle("original.pp-0.90.0.json", from: root)
    let coverage = try JSONDecoder().decode(SwissquoteCoverage.self,
        from: Data(contentsOf: root.appendingPathComponent("coverage.json")))
    let classified = coverage.oracleMatched + coverage.protected
    let accepted = oracle.cases.filter { coverage.oracleMatched.contains($0.file) }
    let blocked = oracle.cases.filter { coverage.protected.contains($0.file) }
    try require(accepted.reduce(0) { $0 + $1.transactions.count } == 44
        && blocked.flatMap(\.transactions).filter { $0.failure != nil }.count == 3,
        "Swissquote accepted rows and original failures")
    try require(Set(classified).count == classified.count && classified.count == 44 && coverage.oracleMatched.count == 38
        && Set(classified) == Set(oracle.cases.map(\.file)), "Swissquote complete public corpus inventory")

    var count = 2
    func fixture(_ name: String, from folder: URL? = nil) throws -> String {
        String(decoding: try Data(contentsOf: (folder ?? root).appendingPathComponent(name)), as: UTF8.self)
    }
    func reject(_ raw: String, _ label: String, in destination: ImportContext? = nil) throws {
        let result = parsePDFText(raw, context: destination ?? context)
        try require(result.errors.count == 1 && result.transactions.isEmpty && result.securities.isEmpty,
            "Swissquote protects \(label): \(result.errors)")
        count += 1
    }

    for test in blocked {
        try reject(try fixture(test.file), test.file)
    }

    func check(_ test: SwissquoteOracle.Case, raw: String, existing: [Security] = []) throws {
        var context = context
        context.existingSecurities = existing
        let result = parsePDFText(raw, context: context)
        let financial = result.transactions.filter { $0.ownerType == "portfolio" || $0.crossEntryId == nil }
        try require(test.errors.isEmpty && test.skippedItems.isEmpty
            && result.errors.isEmpty && (result.skippedItems ?? []).isEmpty
            && result.source == "Swissquote Bank AG / Swissquote Bank Europe SA / Yuh (powered by Swissquote Bank AG)" && financial.count == test.transactions.count,
            "Swissquote original preview \(test.file): \(result.errors)")
        count += 1
        for (transaction, original) in zip(financial, test.transactions) {
            let security = (existing + result.securities).first { $0.id == transaction.securityId }
            try require(original.failure == nil && transaction.type == original.type
                && transaction.date == SwissquoteOracle.time(original.date) && transaction.currency == original.currency
                && transaction.amount == SwissquoteOracle.unscale(original.amount, by: 100)
                && transaction.shares == SwissquoteOracle.unscale(original.shares, by: 100_000_000)
                && transaction.note == original.note && transaction.exDate == original.exDate.map(SwissquoteOracle.time)
                && transaction.units == original.units.map(\.native) && security?.isin == original.isin
                && security?.currency == original.securityCurrency && security?.wkn == original.wkn
                && security?.ticker == original.ticker
                && security?.name == original.securityName?.trimmingCharacters(in: .whitespaces),
                "Swissquote original row \(test.file) \(original.type) \(original.date)")
            if ["BUY", "SELL"].contains(original.type), let pair = transaction.crossEntryId {
                let peers = result.transactions.filter { $0.ownerType == "account" && $0.crossEntryId == pair }
                try require(peers.count == 1 && transaction.ownerId == portfolio.id && peers[0].ownerId == byCurrency[original.currency]
                    && peers[0].date == transaction.date && peers[0].type == transaction.type
                    && peers[0].amount == transaction.amount && peers[0].units.isEmpty
                    && peers[0].shares == "0" && peers[0].securityId == transaction.securityId,
                    "Swissquote buy/sell counter-entry")
            } else {
                try require(!["BUY", "SELL"].contains(original.type) && transaction.ownerId == byCurrency[original.currency]
                    && transaction.crossEntryId == nil, "Swissquote standalone transaction")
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
            "Swissquote XML roundtrip \(test.file)")
        count += 1
    }

    for test in accepted {
        try check(test, raw: fixture(test.file))
    }
    for (filename, derived) in [("interest.pp-0.90.0.json", true), ("trade-existing-chf.pp-0.90.0.json", false),
        ("income-settlement-security.pp-0.90.0.json", false), ("income-foreign-security.pp-0.90.0.json", false)] {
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

    let purchase = try fixture("Kauf03.txt")
    try reject(purchase.replacingOccurrences(of: "Swissquote Bank", with: "Andere Bank"), "issuer")
    try reject(purchase.replacingOccurrences(of: "Wechselkurs 15.0198", with: "Wechselkurs 18.0198"), "inconsistent FX rate")
    try reject(purchase, "missing depot", in: ImportContext(accountId: "chf", accountCurrency: "CHF"))
    try reject(purchase, "wrong cash currency", in: ImportContext(accountId: "usd", portfolioId: portfolio.id, accountCurrency: "USD"))
    try reject(purchase, "wrong existing security currency", in: ImportContext(accountId: "chf",
        portfolioId: portfolio.id, existingSecurities: [Security(id: "usd-security", name: "VESTAS WIND SYSTEMS ORD",
            currency: "USD", isin: "DK0010268606")], accountCurrency: "CHF"))

    let statement = try fixture("Kontoauszug01.txt")
    try reject(statement, "unmapped multi-currency accounts", in: ImportContext(accountId: "chf", accountCurrency: "CHF"))
    try reject(statement, "shared USD/EUR target account", in: ImportContext(accountId: "chf", accountCurrency: "CHF",
        currencyAccountIds: ["USD": "other", "EUR": "other"]))
    try reject(statement.replacingOccurrences(of: "Depotgebühren 20.00", with: "UnbekannteGebühr 20.00"), "unknown statement booking")
    let warnings = parsePDFText(statement, context: context).warnings
    try require(warnings.count == 1 && warnings[0].contains("Einzelbelege"), "Swissquote statement warns about excluded summaries")
    count += 1

    let english = try fixture("Buy01.txt")
    try reject(english.replacingOccurrences(of: "Used Trading Credit 3.00", with: "Used Trading Credit 2.00"),
        "incorrect trading credit")
    let crypto = try fixture("CryptoKauf01.txt")
    try reject(crypto.replacingOccurrences(of: "0.02 BTC", with: "0.02 ETH"), "unrecognized crypto identity")
    let bitcoin = parsePDFText(crypto, context: context).securities.first
    try require(bitcoin?.ticker == "BTC" && bitcoin?.feed == "COINGECKO"
        && bitcoin?.feedProperties?["COINGECKOCOINID"] == "bitcoin", "Swissquote crypto quote metadata")
    count += 1
    print("Swissquote: \(count) Prüfungen")
    return count
}

struct SwissquoteCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.swissquote"
  static func run() async throws -> Int { try runSwissquoteChecks() }
}
