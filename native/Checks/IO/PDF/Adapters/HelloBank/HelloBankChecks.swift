import Foundation
import PortfolioCore
import PortfolioIO

private struct HelloBankOracle: Decodable {
    struct Unit: Decodable {
        let type: String
        let currency: String
        let amount: String
        let forexCurrency: String?
        let forexAmount: String?
        let exchangeRate: String?

        var native: TransactionUnit {
            TransactionUnit(type: type, amount: HelloBankOracle.unscale(amount, by: 100), currency: currency,
                forexAmount: forexAmount.map { HelloBankOracle.unscale($0, by: 100) }, forexCurrency: forexCurrency,
                exchangeRate: exchangeRate.map { HelloBankOracle.unscale($0, by: 1) })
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

private struct HelloBankCoverage: Decodable {
    let oracleMatched: [String]
    let protected: [String]
}

func runHelloBankChecks() throws -> Int {
    let root = CheckPaths.repository.appendingPathComponent("reference/hellobank")
    let account = Account(id: "eur", name: "EUR", currency: "EUR")
    let portfolio = Portfolio(id: "p", name: "Hello Bank", referenceAccountId: account.id)
    let context = ImportContext(accountId: account.id, portfolioId: portfolio.id, accountCurrency: account.currency)
    func oracle(from folder: URL) throws -> HelloBankOracle {
        try JSONDecoder().decode(HelloBankOracle.self,
            from: Data(contentsOf: folder.appendingPathComponent("original.pp-0.90.0.json")))
    }
    let original = try oracle(from: root)
    let derived = root.appendingPathComponent("derived")
    let extra = try oracle(from: derived)
    let coverage = try JSONDecoder().decode(HelloBankCoverage.self,
        from: Data(contentsOf: root.appendingPathComponent("coverage.json")))
    let accepted = original.cases.filter { coverage.oracleMatched.contains($0.file) }
    let protected = original.cases.filter { coverage.protected.contains($0.file) }
    try require(Set(original.cases.map(\.file)) == Set(coverage.oracleMatched + coverage.protected)
        && accepted.count == 12 && accepted.allSatisfy { $0.transactions.count == 1 }
        && protected.map(\.file) == ["Dividende05.txt"] && protected.first?.transactions.count == 1
        && original.cases.allSatisfy { $0.errors.isEmpty && $0.skippedItems.isEmpty },
        "Hello Bank complete public corpus")
    try require(extra.cases.count == 1 && extra.cases.first?.transactions.first?.amount == "4277"
        && extra.cases.first?.transactions.first?.units.first?.forexAmount == "6816",
        "Hello Bank derived foreign income coverage")

    var count = 2
    func fixture(_ name: String, in folder: URL? = nil) throws -> String {
        String(decoding: try Data(contentsOf: (folder ?? root).appendingPathComponent(name)), as: UTF8.self)
    }
    func reject(_ raw: String, _ label: String, in destination: ImportContext? = nil) throws {
        let result = parsePDFText(raw, context: destination ?? context)
        try require(result.errors.count == 1 && result.transactions.isEmpty && result.securities.isEmpty,
            "Hello Bank protects \(label): \(result.errors)")
        count += 1
    }

    func check(_ test: HelloBankOracle.Case, raw: String) throws {
        let result = parsePDFText(raw, context: context)
        let financial = result.transactions.filter { $0.ownerType == "portfolio" || $0.crossEntryId == nil }
        try require(test.errors.isEmpty && result.errors.isEmpty
            && result.source == "Hello Bank" && financial.count == test.transactions.count,
            "HelloBank original preview \(test.file): \(result.errors)")
        count += 1
        try require(test.skippedItems.isEmpty && result.skippedItems?.isEmpty != false, "Hello Bank has no omitted rows")
        count += 1
        for (transaction, original) in zip(financial, test.transactions) {
            let security = result.securities.first { $0.id == transaction.securityId }
            try require(original.failure == nil && transaction.type == original.type
                && transaction.date == HelloBankOracle.time(original.date) && transaction.currency == original.currency
                && transaction.amount == HelloBankOracle.unscale(original.amount, by: 100)
                && transaction.shares == HelloBankOracle.unscale(original.shares, by: 100_000_000)
                && transaction.note == original.note && transaction.exDate == original.exDate.map(HelloBankOracle.time)
                && transaction.units == original.units.map(\.native) && security?.isin == original.isin
                && security?.currency == original.securityCurrency && security?.wkn == original.wkn
                && security?.ticker == original.ticker
                && security?.name == original.securityName,
                "HelloBank original row \(test.file) \(original.type) \(original.date)")
            if ["BUY", "SELL"].contains(original.type), let pair = transaction.crossEntryId {
                let peers = result.transactions.filter { $0.ownerType == "account" && $0.crossEntryId == pair }
                try require(peers.count == 1 && transaction.ownerId == portfolio.id && peers[0].ownerId == account.id
                    && peers[0].date == transaction.date && peers[0].type == transaction.type
                    && peers[0].amount == transaction.amount && peers[0].units.isEmpty
                    && peers[0].shares == "0" && peers[0].securityId == transaction.securityId,
                    "HelloBank buy/sell counter-entry")
            } else {
                let owner = original.type == "DELIVERY_INBOUND" ? portfolio.id : account.id
                try require(!["BUY", "SELL"].contains(original.type) && transaction.ownerId == owner
                    && transaction.crossEntryId == nil, "HelloBank standalone transaction")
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
            "HelloBank XML roundtrip \(test.file)")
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
    let buy = try fixture("Kauf01.txt")
    let alternate = try fixture("Kauf02.txt")
    let dividend = try fixture("Dividende04.txt")
    let delivery = try fixture("InboundDelivery02.txt")
    try reject(buy.replacingOccurrences(of: "Hellobank BNP Paribas Austria", with: "Andere Bank")
        .replacingOccurrences(of: "Hello bank!", with: "Andere Bank"), "issuer")
    try reject(buy.replacingOccurrences(of: "Zugang: 74 Stk", with: "Zugang: 75 Stk"), "unreconciled shares")
    try reject(buy.replacingOccurrences(of: "-1.118,80 EUR", with: "-1.118,81 EUR"), "unreconciled net")
    try reject(buy.replacingOccurrences(of: "Zu Lasten", with: "Zu Gunsten"), "wrong buy direction")
    try reject(buy, "missing depot", in: ImportContext(accountId: account.id, accountCurrency: account.currency))
    try reject(buy, "wrong cash currency", in: ImportContext(accountId: "usd", portfolioId: portfolio.id, accountCurrency: "USD"))
    try reject(alternate.replacingOccurrences(of: "Devisenkurs: ,8423", with: "Devisenkurs: ,8413"),
        "contradictory FX reference")
    try reject(dividend.replacingOccurrences(of: "130,65 EUR", with: "130,64 EUR"), "unreconciled intermediate amount")
    try reject(dividend.replacingOccurrences(of: "1,1805 (18.8.2017) 117,10", with: "1,1805 (19.8.2017) 117,10"),
        "inconsistent nested FX date")
    try reject(dividend.replacingOccurrences(of: "Extag: 19.7.2017", with: "Extag: 22.8.2017"), "invalid ex-date")
    try reject(dividend.replacingOccurrences(of: "Fremde Spesen: -16,-- USD", with: "Fremde Spesen: -16,-- EUR"),
        "charge currency inconsistent with balance")
    try reject(delivery, "valuation currency conflicts with existing security", in: ImportContext(accountId: account.id,
        portfolioId: portfolio.id, existingSecurities: [Security(id: "existing-usd", name: "Main Street Capital",
            currency: "USD", isin: "US56035L1044")], accountCurrency: account.currency))
    let onlyDepot = parsePDFText(delivery, context: ImportContext(accountId: "", portfolioId: portfolio.id))
    try require(onlyDepot.errors.isEmpty && onlyDepot.transactions.count == 1
        && onlyDepot.transactions.first?.type == "DELIVERY_INBOUND", "Hello Bank free delivery does not require a cash account")
    count += 1
    print("Hello Bank: \(count) Prüfungen")
    return count
}

struct HelloBankCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.hellobank"
  static func run() async throws -> Int { try runHelloBankChecks() }
}
