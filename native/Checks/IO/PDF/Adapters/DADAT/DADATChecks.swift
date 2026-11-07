import Foundation
import PortfolioCore
import PortfolioIO

private struct DADATOracle: Decodable {
    struct Unit: Decodable {
        let type: String
        let currency: String
        let amount: String
        let forexCurrency: String?
        let forexAmount: String?
        let exchangeRate: String?

        var native: TransactionUnit {
            TransactionUnit(type: type, amount: DADATOracle.unscale(amount, by: 100), currency: currency,
                forexAmount: forexAmount.map { DADATOracle.unscale($0, by: 100) }, forexCurrency: forexCurrency,
                exchangeRate: exchangeRate.map { DADATOracle.unscale($0, by: 1) })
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

private struct DADATCoverage: Decodable {
    let oracleMatched: [String]
    let protected: [String]
}

func runDADATChecks() throws -> Int {
    let root = CheckPaths.repository.appendingPathComponent("reference/dadatbankenhaus")
    let account = Account(id: "eur", name: "DADAT", currency: "EUR")
    let other = Account(id: "other", name: "Gegenkonto", currency: "EUR")
    let accounts = [account, other]
    let portfolio = Portfolio(id: "p", name: "DADAT", referenceAccountId: account.id)
    let context = ImportContext(accountId: account.id, portfolioId: portfolio.id, accountCurrency: account.currency,
        pdfTransferAccount: other)
    let probes = root.appendingPathComponent("probes")
    func readOracle(_ name: String, from folder: URL) throws -> DADATOracle {
        try JSONDecoder().decode(DADATOracle.self, from: Data(contentsOf: folder.appendingPathComponent(name)))
    }
    let oracle = try readOracle("original.pp-0.90.0.json", from: root)
    let coverage = try JSONDecoder().decode(DADATCoverage.self,
        from: Data(contentsOf: root.appendingPathComponent("coverage.json")))
    let classified = coverage.oracleMatched + coverage.protected
    let accepted = oracle.cases.filter { coverage.oracleMatched.contains($0.file) }
    let blocked = oracle.cases.filter { coverage.protected.contains($0.file) }
    try require(accepted.reduce(0) { $0 + $1.transactions.count } == 46
        && blocked.flatMap(\.transactions).count == 18
        && blocked.flatMap(\.transactions).filter { $0.failure != nil }.count == 7,
        "DADAT accepted rows and original failures")
    try require(Set(classified).count == classified.count && classified.count == 37 && coverage.oracleMatched.count == 29
        && Set(classified) == Set(oracle.cases.map(\.file)), "DADAT complete public corpus inventory")

    var count = 2
    func fixture(_ name: String, from folder: URL? = nil) throws -> String {
        String(decoding: try Data(contentsOf: (folder ?? root).appendingPathComponent(name)), as: UTF8.self)
    }
    func reject(_ raw: String, _ label: String, in destination: ImportContext? = nil) throws {
        let result = parsePDFText(raw, context: destination ?? context)
        try require(result.errors.count == 1 && result.transactions.isEmpty && result.securities.isEmpty,
            "DADAT protects \(label): \(result.errors)")
        count += 1
    }

    for test in blocked {
        try reject(try fixture(test.file), test.file)
    }

    func check(_ test: DADATOracle.Case, raw: String, existing: [Security] = []) throws {
        var context = context
        context.existingSecurities = existing
        let result = parsePDFText(raw, context: context)
        let financial = result.transactions.filter {
            $0.ownerType == "portfolio" || $0.crossEntryId == nil || $0.type.hasPrefix("TRANSFER_")
        }
        try require(test.errors.isEmpty && test.skippedItems.isEmpty
            && result.errors.isEmpty && (result.skippedItems ?? []).isEmpty
            && result.source == "DADAT / Bankhaus Schelhammer & Schattera AG" && financial.count == test.transactions.count,
            "DADAT original preview \(test.file): \(result.errors)")
        count += 1
        for (transaction, original) in zip(financial, test.transactions) {
            let security = (existing + result.securities).first { $0.id == transaction.securityId }
            try require(original.failure == nil && transaction.type == original.type
                && transaction.date == DADATOracle.time(original.date) && transaction.currency == original.currency
                && transaction.amount == DADATOracle.unscale(original.amount, by: 100)
                && transaction.shares == DADATOracle.unscale(original.shares, by: 100_000_000)
                && transaction.note == original.note && transaction.exDate == original.exDate.map(DADATOracle.time)
                && transaction.units == original.units.map(\.native) && security?.isin == original.isin
                && security?.currency == original.securityCurrency && security?.wkn == original.wkn
                && security?.ticker == original.ticker
                && security?.name == original.securityName?.trimmingCharacters(in: .whitespaces),
                "DADAT original row \(test.file) \(original.type) \(original.date)")
            if ["BUY", "SELL"].contains(original.type), let pair = transaction.crossEntryId {
                let peers = result.transactions.filter { $0.ownerType == "account" && $0.crossEntryId == pair }
                try require(peers.count == 1 && transaction.ownerId == portfolio.id && peers[0].ownerId == account.id
                    && peers[0].date == transaction.date && peers[0].type == transaction.type
                    && peers[0].amount == transaction.amount && peers[0].units.isEmpty
                    && peers[0].shares == "0" && peers[0].securityId == transaction.securityId,
                    "DADAT buy/sell counter-entry")
            } else if original.type.hasPrefix("TRANSFER_"), let pair = transaction.crossEntryId {
                let peers = financial.filter { $0.crossEntryId == pair }
                let outgoing = test.file == "UmbuchungEingang.txt" ? other.id : account.id
                let incoming = outgoing == account.id ? other.id : account.id
                try require(peers.count == 2 && peers.first { $0.type == "TRANSFER_OUT" }?.ownerId == outgoing
                    && peers.first { $0.type == "TRANSFER_IN" }?.ownerId == incoming, "DADAT transfer direction")
            } else {
                try require(!["BUY", "SELL"].contains(original.type) && transaction.ownerId == account.id
                    && transaction.crossEntryId == nil, "DADAT standalone transaction")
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
            "DADAT XML roundtrip \(test.file)")
        count += 1
    }

    for test in accepted {
        try check(test, raw: fixture(test.file))
    }
    for (filename, derived) in [("incoming-transfer.pp-0.90.0.json", true), ("existing-eur.pp-0.90.0.json", false)] {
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
    try reject(purchase.replacingOccurrences(of: "DADAT", with: "Andere Bank"), "issuer")
    try reject(purchase.replacingOccurrences(of: "Kurswert: -1.800,--", with: "Kurswert: -1.900,--"),
        "inconsistent trade gross")
    try reject(purchase, "missing depot", in: ImportContext(accountId: account.id, accountCurrency: account.currency))
    try reject(purchase, "wrong cash currency",
        in: ImportContext(accountId: account.id, portfolioId: portfolio.id, accountCurrency: "USD"))
    try reject(purchase, "wrong existing security currency", in: ImportContext(accountId: account.id,
        portfolioId: portfolio.id, existingSecurities: [Security(id: "usd-security", name: "BlackRock",
            currency: "USD", isin: "US09247X1019")], accountCurrency: account.currency))
    let statement = try fixture("Kontoauszug01.txt")
    try reject(statement.replacingOccurrences(of: "99,68-", with: "99,69-"), "inconsistent booking costs")
    try reject(statement.replacingOccurrences(of: "Kauf aus Dauerauftrag", with: "Unbekannte Buchung"),
        "unknown statement booking")
    let transfer = try fixture("Kontoauszug22.txt")
    try reject(transfer, "missing transfer counter-account",
        in: ImportContext(accountId: account.id, accountCurrency: account.currency))
    try reject(transfer, "same transfer counter-account",
        in: ImportContext(accountId: account.id, accountCurrency: account.currency, pdfTransferAccount: account))
    try reject(transfer, "foreign transfer counter-account",
        in: ImportContext(accountId: account.id, accountCurrency: account.currency,
            pdfTransferAccount: Account(id: "usd", name: "USD", currency: "USD")))
    let dividend = try fixture("Dividende01.txt")
    try reject(dividend.replacingOccurrences(of: "QUELLENSTEUER: -1,86", with: "QUELLENSTEUER: -1,96"),
        "inconsistent dividend tax")
    print("DADAT: \(count) Prüfungen")
    return count
}

struct DADATCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.dadat"
  static func run() async throws -> Int { try runDADATChecks() }
}
