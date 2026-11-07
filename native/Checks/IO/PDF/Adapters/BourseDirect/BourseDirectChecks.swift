import Foundation
import PortfolioCore
import PortfolioIO

private struct BourseDirectOracle: Decodable {
    struct Unit: Decodable {
        let type: String
        let currency: String
        let amount: String
        let forexCurrency: String?
        let forexAmount: String?
        let exchangeRate: String?

        var native: TransactionUnit {
            TransactionUnit(type: type, amount: BourseDirectOracle.unscale(amount, by: 100), currency: currency,
                forexAmount: forexAmount.map { BourseDirectOracle.unscale($0, by: 100) }, forexCurrency: forexCurrency,
                exchangeRate: exchangeRate.map { BourseDirectOracle.unscale($0, by: 1) })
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

private struct BourseDirectCoverage: Decodable {
    let oracleMatched: [String]
    let protected: [String]
}

func runBourseDirectChecks() throws -> Int {
    let root = CheckPaths.repository.appendingPathComponent("reference/boursedirect")
    let account = Account(id: "eur", name: "EUR", currency: "EUR")
    let portfolio = Portfolio(id: "p", name: "Bourse Direct", referenceAccountId: account.id)
    let context = ImportContext(accountId: account.id, portfolioId: portfolio.id, accountCurrency: account.currency)
    func oracle(from folder: URL) throws -> BourseDirectOracle {
        try JSONDecoder().decode(BourseDirectOracle.self,
            from: Data(contentsOf: folder.appendingPathComponent("original.pp-0.90.0.json")))
    }
    let original = try oracle(from: root)
    let derived = root.appendingPathComponent("derived")
    let extra = try oracle(from: derived)
    let coverage = try JSONDecoder().decode(BourseDirectCoverage.self,
        from: Data(contentsOf: root.appendingPathComponent("coverage.json")))
    let accepted = original.cases.filter { coverage.oracleMatched.contains($0.file) }
    let protected = original.cases.filter { coverage.protected.contains($0.file) }
    try require(Set(original.cases.map(\.file)) == Set(coverage.oracleMatched + coverage.protected)
        && accepted.map { $0.transactions.count } == [1, 1, 2, 1, 1]
        && protected.map(\.file) == ["ReleveDeCompte01.txt", "ReleveDeCompte02.txt"]
        && protected.map { $0.transactions.count } == [3, 5]
        && original.cases.allSatisfy { $0.errors.isEmpty && $0.skippedItems.isEmpty },
        "Bourse Direct complete public corpus and original rows")
    try require(extra.cases.map { $0.transactions.count }.sorted() == [3, 5]
        && extra.cases.flatMap(\.transactions).contains(where: { $0.amount == "36504" && $0.units.contains { $0.type == "TAX" && $0.amount == "145" } }),
        "Bourse Direct derived trade and financial transaction tax")

    var count = 2
    func fixture(_ name: String, in folder: URL? = nil) throws -> String {
        String(decoding: try Data(contentsOf: (folder ?? root).appendingPathComponent(name)), as: UTF8.self)
    }
    func reject(_ raw: String, _ label: String, in destination: ImportContext? = nil) throws {
        let result = parsePDFText(raw, context: destination ?? context)
        try require(result.errors.count == 1 && result.transactions.isEmpty && result.securities.isEmpty,
            "Bourse Direct protects \(label): \(result.errors)")
        count += 1
    }

    func check(_ test: BourseDirectOracle.Case, raw: String) throws {
        let result = parsePDFText(raw, context: context)
        let financial = result.transactions.filter { $0.ownerType == "portfolio" || $0.crossEntryId == nil }
        try require(test.errors.isEmpty && result.errors.isEmpty
            && result.source == "Bourse Direct" && financial.count == test.transactions.count,
            "BourseDirect original preview \(test.file): \(result.errors)")
        count += 1
        try require(test.skippedItems.isEmpty && result.skippedItems?.isEmpty != false, "Bourse Direct has no omitted rows")
        count += 1
        for (transaction, original) in zip(financial, test.transactions) {
            let security = result.securities.first { $0.id == transaction.securityId }
            try require(original.failure == nil && transaction.type == original.type
                && transaction.date == BourseDirectOracle.time(original.date) && transaction.currency == original.currency
                && transaction.amount == BourseDirectOracle.unscale(original.amount, by: 100)
                && transaction.shares == BourseDirectOracle.unscale(original.shares, by: 100_000_000)
                && transaction.note == original.note && transaction.exDate == original.exDate.map(BourseDirectOracle.time)
                && transaction.units == original.units.map(\.native) && security?.isin == original.isin
                && security?.currency == original.securityCurrency && security?.wkn == original.wkn
                && security?.ticker == original.ticker
                && security?.name == original.securityName,
                "BourseDirect original row \(test.file) \(original.type) \(original.date)")
            if ["BUY", "SELL"].contains(original.type), let pair = transaction.crossEntryId {
                let peers = result.transactions.filter { $0.ownerType == "account" && $0.crossEntryId == pair }
                try require(peers.count == 1 && transaction.ownerId == portfolio.id && peers[0].ownerId == account.id
                    && peers[0].date == transaction.date && peers[0].type == transaction.type
                    && peers[0].amount == transaction.amount && peers[0].units.isEmpty
                    && peers[0].shares == "0" && peers[0].securityId == transaction.securityId,
                    "BourseDirect buy/sell counter-entry")
            } else {
                let owner = original.type == "DELIVERY_INBOUND" ? portfolio.id : account.id
                try require(!["BUY", "SELL"].contains(original.type) && transaction.ownerId == owner
                    && transaction.crossEntryId == nil, "BourseDirect standalone transaction")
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
            "BourseDirect XML roundtrip \(test.file)")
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
    let deposit = try fixture("ReleveDeCompte04.txt")
    let foreign = try fixture("ReleveDeCompte05.txt")
    let dividend = try fixture("ReleveDeCompte06.txt")
    let taxed = try fixture("AchatsAvecTTFIncluse.txt", in: derived)
    try reject(deposit.replacingOccurrences(of: "Bourse Direct", with: "Andere Bank"), "issuer")
    try reject(deposit.replacingOccurrences(of: "Crédit (€)", with: "Crédit ($)"), "currency columns")
    try reject(foreign.replacingOccurrences(of: "TX USD/EUR", with: "TX USD/CHF"), "FX quote direction")
    try reject(foreign.replacingOccurrences(of: "1,193554080", with: "1,183554080"), "FX quote reconciliation")
    try reject(foreign.replacingOccurrences(of: "2 977,53", with: "2 977,54"), "net sale amount")
    try reject(foreign.replacingOccurrences(of: "TAXE ETRANG :  +0,01", with: "TAXE ETRANG :  +0,02"), "foreign tax")
    try reject(foreign, "missing depot", in: ImportContext(accountId: account.id, accountCurrency: account.currency))
    try reject(deposit, "wrong cash currency", in: ImportContext(accountId: "usd", portfolioId: portfolio.id, accountCurrency: "USD"))
    try reject(dividend.replacingOccurrences(of: "CONTRI.SOC :  +2,97", with: "CONTRI.SOC :  +2,90"), "dividend withholding")
    try reject(dividend, "existing security in foreign currency without quote", in: ImportContext(accountId: account.id,
        portfolioId: portfolio.id, existingSecurities: [Security(id: "usd-security", name: "L3HARRIS TECHN.",
            currency: "USD", isin: "US5024311095")], accountCurrency: account.currency))
    try reject(taxed.replacingOccurrences(of: "TOTALENERGIES SE  365,04", with: "TOTALENERGIES SE  363,59"),
        "separately posted tax does not reconcile")
    try reject(taxed.replacingOccurrences(of: "FR0000120271  TTF", with: "IE00B4BNMY34  TTF"), "unrelated transaction tax")
    print("Bourse Direct: \(count) Prüfungen")
    return count
}

struct BourseDirectCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.boursedirect"
  static func run() async throws -> Int { try runBourseDirectChecks() }
}
