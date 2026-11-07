import Foundation
import PortfolioCore
import PortfolioIO

private struct SutorBankOracle: Decodable {
    struct Unit: Decodable {
        let type: String
        let currency: String
        let amount: String
        let forexCurrency: String?
        let forexAmount: String?
        let exchangeRate: String?

        var native: TransactionUnit {
            TransactionUnit(type: type, amount: SutorBankOracle.unscale(amount, by: 100), currency: currency,
                forexAmount: forexAmount.map { SutorBankOracle.unscale($0, by: 100) }, forexCurrency: forexCurrency,
                exchangeRate: exchangeRate.map { SutorBankOracle.unscale($0, by: 1) })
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

private struct SutorBankCoverage: Decodable {
    let oracleMatched: [String]
    let protected: [String]
}

func runSutorBankChecks() throws -> Int {
    let root = CheckPaths.repository.appendingPathComponent("reference/sutorbankgmbh")
    let account = Account(id: "a", name: "Sutor-Konto", currency: "EUR")
    let portfolio = Portfolio(id: "p", name: "Sutor-Depot", referenceAccountId: account.id)
    let context = ImportContext(accountId: account.id, portfolioId: portfolio.id, accountCurrency: account.currency)
    let oracle = try JSONDecoder().decode(SutorBankOracle.self,
        from: Data(contentsOf: root.appendingPathComponent("original.pp-0.90.0.json")))
    let coverage = try JSONDecoder().decode(SutorBankCoverage.self,
        from: Data(contentsOf: root.appendingPathComponent("coverage.json")))
    let classified = coverage.oracleMatched + coverage.protected
    let accepted = oracle.cases.filter { coverage.oracleMatched.contains($0.file) }
    let blocked = oracle.cases.filter { coverage.protected.contains($0.file) }
    try require(accepted.reduce(0) { $0 + $1.transactions.count } == 239
        && blocked.flatMap(\.transactions).filter { $0.failure != nil }.count == 6,
        "SutorBank accepted rows and original failures")
    try require(Set(classified).count == classified.count && classified.count == 33 && coverage.oracleMatched.count == 29
        && Set(classified) == Set(oracle.cases.map(\.file)), "SutorBank complete public corpus inventory")

    var count = 2
    func fixture(_ name: String) throws -> String {
        String(decoding: try Data(contentsOf: root.appendingPathComponent(name)), as: UTF8.self)
    }
    func reject(_ raw: String, _ label: String, in destination: ImportContext? = nil) throws {
        let result = parsePDFText(raw, context: destination ?? context)
        try require(result.errors.count == 1 && result.transactions.isEmpty && result.securities.isEmpty,
            "SutorBank protects \(label): \(result.errors)")
        count += 1
    }

    for test in oracle.cases {
        let raw = try fixture(test.file)
        if coverage.protected.contains(test.file) {
            try reject(raw, test.file)
            continue
        }
        let result = parsePDFText(raw, context: context)
        let financial = result.transactions.filter { $0.ownerType == "portfolio" || $0.crossEntryId == nil }
        try require(test.errors.isEmpty && test.skippedItems.isEmpty
            && result.errors.isEmpty && (result.skippedItems ?? []).isEmpty
            && result.source == "Sutor Bank GmbH / justTRADE" && financial.count == test.transactions.count,
            "SutorBank original preview \(test.file): \(result.errors)")
        count += 1
        for (transaction, original) in zip(financial, test.transactions) {
            let security = result.securities.first { $0.id == transaction.securityId }
            try require(original.failure == nil && transaction.type == original.type
                && transaction.date == SutorBankOracle.time(original.date) && transaction.currency == original.currency
                && transaction.amount == SutorBankOracle.unscale(original.amount, by: 100)
                && transaction.shares == SutorBankOracle.unscale(original.shares, by: 100_000_000)
                && transaction.note == original.note && transaction.exDate == original.exDate.map(SutorBankOracle.time)
                && transaction.units == original.units.map(\.native) && security?.isin == original.isin
                && security?.currency == original.securityCurrency && security?.wkn == original.wkn
                && security?.ticker == original.ticker
                && security?.name == original.securityName?.trimmingCharacters(in: .whitespaces),
                "SutorBank original row \(test.file) \(original.type) \(original.date)")
            if ["BUY", "SELL"].contains(original.type), let pair = transaction.crossEntryId {
                let peers = result.transactions.filter { $0.ownerType == "account" && $0.crossEntryId == pair }
                try require(peers.count == 1 && transaction.ownerId == portfolio.id && peers[0].ownerId == account.id
                    && peers[0].date == transaction.date && peers[0].type == transaction.type
                    && peers[0].amount == transaction.amount && peers[0].units.isEmpty
                    && peers[0].shares == "0" && peers[0].securityId == transaction.securityId,
                    "SutorBank buy/sell counter-entry")
            } else {
                let owner = original.type == "DELIVERY_INBOUND" ? portfolio.id : account.id
                try require(!["BUY", "SELL"].contains(original.type) && transaction.ownerId == owner
                    && transaction.crossEntryId == nil, "SutorBank standalone transaction")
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
            } && Set(read.securities.compactMap(\.isin)) == Set(result.securities.compactMap(\.isin))
            && Set(read.securities.compactMap(\.ticker)) == Set(result.securities.compactMap(\.ticker)),
            "SutorBank XML roundtrip \(test.file)")
        count += 1
    }

    let trade = try fixture("Kauf03.txt")
    try reject(trade.replacingOccurrences(of: "justTRADE", with: "anderer Broker")
        .replacingOccurrences(of: "Sutor", with: "Andere Bank")
        .replacingOccurrences(of: "SUTOR BANK", with: "ANDERE BANK"), "issuer")
    try reject(trade, "missing depot", in: ImportContext(accountId: account.id, accountCurrency: "EUR"))
    try reject(trade, "wrong cash currency", in: ImportContext(accountId: account.id, portfolioId: portfolio.id, accountCurrency: "USD"))
    try reject(trade, "wrong existing security currency", in: ImportContext(accountId: account.id,
        portfolioId: portfolio.id, existingSecurities: [Security(id: "usd", name: "FROSTA AG", currency: "USD",
            isin: "DE0006069008")], accountCurrency: "EUR"))

    let crypto = try fixture("CryptoVerkauf01.txt")
    try reject(crypto.replacingOccurrences(of: "Kennung: BTC", with: "Kennung: ETH"), "conflicting crypto identity")
    let bitcoin = parsePDFText(crypto, context: context).securities.first
    try require(bitcoin?.ticker == "BTC" && bitcoin?.feed == "COINGECKO"
        && bitcoin?.feedProperties?["COINGECKOCOINID"] == "bitcoin", "SutorBank crypto quote metadata")
    count += 1

    let statement = try fixture("Depotauszug02.txt")
    try reject(statement.replacingOccurrences(of: "12:46 OTC IE00BH04GL39", with: "12:46 OTC OHNEKENNUNG"),
        "statement security detail absent")
    try reject(statement.replacingOccurrences(of: "Kauf Kauf Vanguard", with: "Kauf Umtausch Vanguard"),
        "unrecognized statement row")
    try reject(statement.replacingOccurrences(of: "01.07.2020 01.07.2020 Kauf Kauf Vanguard",
        with: "01.07.2020 Kauf Kauf Vanguard"), "incomplete booking date")
    let dividend = try fixture("Dividende02.txt")
    try reject(dividend.replacingOccurrences(of: "Dividendengutschrift EUR 17,46",
        with: "Dividendengutschrift EUR 17,47"), "inconsistent dividend gross")
    let taxed = try fixture("Depotauszug06.txt")
    try reject(taxed.replacingOccurrences(of: "1.173,40 -31,69", with: "1.173,41 -31,69"), "inconsistent taxed gross")
    let adjustment = try fixture("Steuerausgleich01.txt")
    try reject(adjustment.replacingOccurrences(of: "€32,83 €0,00", with: "€0,00 €0,00"), "no tax pot reduction")
    print("SutorBank: \(count) Prüfungen")
    return count
}

struct SutorBankCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.sutorbank"
  static func run() async throws -> Int { try runSutorBankChecks() }
}
