import Foundation
import PortfolioCore
import PortfolioIO

private struct DekaBankOracle: Decodable {
    struct Unit: Decodable {
        let type: String
        let currency: String
        let amount: String
        let forexCurrency: String?
        let forexAmount: String?
        let exchangeRate: String?

        var native: TransactionUnit {
            TransactionUnit(type: type, amount: DekaBankOracle.unscale(amount, by: 100), currency: currency,
                forexAmount: forexAmount.map { DekaBankOracle.unscale($0, by: 100) }, forexCurrency: forexCurrency,
                exchangeRate: exchangeRate.map { DekaBankOracle.unscale($0, by: 1) })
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
    let derivedCases: [Case]?

    static func unscale(_ value: String, by divisor: Decimal) -> String {
        let decimal = Decimal(string: value, locale: Locale(identifier: "en_US_POSIX"))! / divisor
        return NSDecimalNumber(decimal: decimal).stringValue
    }

    static func time(_ date: String) -> String { date.count == 16 ? date + ":00" : date }
}

private struct DekaBankCoverage: Decodable {
    let oracleMatched: [String]
    let sourceCorrected: [String]
    let protected: [String]
}

func runDekaBankChecks() throws -> Int {
    let root = CheckPaths.repository.appendingPathComponent("reference/dekabank")
    let account = Account(id: "a", name: "Deka-Konto", currency: "EUR")
    let portfolio = Portfolio(id: "p", name: "Deka-Depot", referenceAccountId: account.id)
    let context = ImportContext(accountId: account.id, portfolioId: portfolio.id, accountCurrency: account.currency)
    let oracle = try JSONDecoder().decode(DekaBankOracle.self,
        from: Data(contentsOf: root.appendingPathComponent("original.pp-0.90.0.json")))
    let coverage = try JSONDecoder().decode(DekaBankCoverage.self,
        from: Data(contentsOf: root.appendingPathComponent("coverage.json")))
    let corrected = try JSONDecoder().decode(DekaBankOracle.self,
        from: Data(contentsOf: root.appendingPathComponent("corrected.contracts.json")))
    let classified = coverage.oracleMatched + coverage.sourceCorrected + coverage.protected
    try require(Set(classified).count == classified.count && classified.count == 53
        && Set(classified) == Set(oracle.cases.map(\.file)), "DekaBank complete public corpus inventory")

    var count = 1
    func fixture(_ name: String) throws -> String {
        String(decoding: try Data(contentsOf: root.appendingPathComponent(name)), as: UTF8.self)
    }
    func reject(_ raw: String, _ label: String, in destination: ImportContext? = nil) throws {
        let result = parsePDFText(raw, context: destination ?? context)
        try require(result.errors.count == 1 && result.transactions.isEmpty && result.securities.isEmpty,
            "DekaBank protects \(label): \(result.errors)")
        count += 1
    }

    try require(corrected.cases.map(\.file) == coverage.sourceCorrected,
                "Deka source-qualified contract reference inventory")
    count += 1
    try require(corrected.derivedCases?.map(\.file) == ["probes/Q3_PDFKit.txt"],
                "Deka PDFKit reflow is a separately identified derived input")
    count += 1
    for originalCase in oracle.cases + (corrected.derivedCases ?? []) {
        let test = corrected.cases.first { $0.file == originalCase.file } ?? originalCase
        let raw = try fixture(test.file)
        if coverage.protected.contains(test.file) {
            try reject(raw, test.file)
            continue
        }
        let result = parsePDFText(raw, context: context)
        let financial = result.transactions.filter { $0.ownerType == "portfolio" || $0.crossEntryId == nil }
        try require(test.errors.isEmpty && test.skippedItems.isEmpty
            && result.errors.isEmpty && (result.skippedItems ?? []).isEmpty
            && result.source == "DekaBank Deutsche Girozentrale" && financial.count == test.transactions.count,
            "DekaBank original preview \(test.file): \(result.errors)")
        count += 1
        for (transaction, original) in zip(financial, test.transactions) {
            let security = result.securities.first { $0.id == transaction.securityId }
            try require(original.failure == nil && transaction.type == original.type
                && transaction.date == DekaBankOracle.time(original.date) && transaction.currency == original.currency
                && transaction.amount == DekaBankOracle.unscale(original.amount, by: 100)
                && transaction.shares == DekaBankOracle.unscale(original.shares, by: 100_000_000)
                && transaction.note == original.note && transaction.exDate == original.exDate.map(DekaBankOracle.time)
                && transaction.units == original.units.map(\.native) && security?.isin == original.isin
                && security?.currency == original.securityCurrency && security?.wkn == original.wkn
                && security?.name == original.securityName?.trimmingCharacters(in: .whitespaces),
                "DekaBank original row \(test.file) \(original.type) \(original.date)")
            if ["BUY", "SELL"].contains(original.type), let pair = transaction.crossEntryId {
                let peers = result.transactions.filter { $0.ownerType == "account" && $0.crossEntryId == pair }
                try require(peers.count == 1 && transaction.ownerId == portfolio.id && peers[0].ownerId == account.id
                    && peers[0].date == transaction.date && peers[0].type == transaction.type
                    && peers[0].amount == transaction.amount && peers[0].units.isEmpty
                    && peers[0].shares == "0" && peers[0].securityId == transaction.securityId,
                    "DekaBank buy/sell counter-entry")
            } else {
                let owner = ["DELIVERY_INBOUND", "DELIVERY_OUTBOUND"].contains(original.type) ? portfolio.id : account.id
                try require(!["BUY", "SELL"].contains(original.type) && transaction.ownerId == owner
                    && transaction.crossEntryId == nil, "DekaBank standalone transaction")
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
            } && Set(read.securities.compactMap(\.isin)) == Set(result.securities.compactMap(\.isin)),
            "DekaBank XML roundtrip \(test.file)")
        count += 1
        if coverage.sourceCorrected.contains(test.file) || test.file.hasPrefix("probes/") {
            let groups = result.atomicBookingGroups ?? []
            try require(!groups.isEmpty && groups.allSatisfy { ids in
                let grouped = result.transactions.filter { ids.contains($0.id) }
                let complete = grouped.allSatisfy { $0.amount == grouped[0].amount }
                    && result.linkedBookingIds(including: [ids[0]]) == Set(ids)
                if grouped.count == 4 {
                    return complete && grouped.filter { $0.ownerType == "portfolio" }.count == 2
                        && Set(grouped.map(\.type)) == ["BUY", "SELL"]
                        && Set(grouped.compactMap(\.securityId)).count == 2
                        && Set(grouped.compactMap(\.crossEntryId)).count == 2
                }
                return complete && grouped.count == 3 && grouped.filter { $0.ownerType == "portfolio" }.count == 1
                    && grouped.filter { $0.type == "FEES" || $0.type == "DIVIDENDS" }.count == 1
            }, "Deka switches, funded reinvestments and fee sales keep every linked ledger row selected together")
            count += 1
        }
    }

    let contract = try fixture("Quartalsbericht19.txt")
    for (before, after) in [("91,980000 21,100", "91,980000 21,101"),
                            ("47,670000 35,626", "48,670000 35,626"),
                            ("682,17 91,740000 +7,436", "682,17 91,740000 +7,437"),
                            ("Verkauf / Tausch Deka-Renten konservativ 340,80", "Verkauf / Tausch Deka-Renten konservativ 340,81"),
                            ("Seite 2", "Seite 3"),
                            ("Dieser Report besteht aus 2 Seiten.", "Dieser Report besteht aus 999999999 Seiten."),
                            ("Deka-RentenStrategie Global CF DE000DK2J6P1 GiroSammel", "Missing fund table row"),
                            ("10.06.2020 10.06.2020", "22.05.2020 22.05.2020")] {
        let changed = contract.replacingOccurrences(of: before, with: after)
        try require(changed != contract, "The contract mutation changes source evidence")
        count += 1
        try reject(changed, "inconsistent contract holdings, switches, pages or same-day entitlement")
    }
    let dissolution = try fixture("Quartalsbericht20.txt")
    try reject(dissolution.replacingOccurrences(of: "-0,287 24.08.2020", with: "+0,287 24.08.2020"),
               "incoming sign on a valued outgoing repayment")
    try reject(dissolution.replacingOccurrences(of: "Vertragspreis Deka-DividendenStrategi 1,95", with: "Vertragspreis Deka-DividendenStrategi 2,95"),
               "a contract fee exceeding its printed share and unit-price rounding interval")
    let zeroMovement = parsePDFText(try fixture("Quartalsbericht23.txt"), context: context)
    try require(zeroMovement.errors.contains { $0.contains("rounded zero shares cannot be invented") },
                "A printed nonzero switch with zero rounded shares needs exact broker quantities")
    count += 1

    let daily = try fixture("Tagesauszug03.txt")
    try reject(daily.replacingOccurrences(of: "DekaBank", with: "Fremde Bank"), "issuer")
    try reject(daily.replacingOccurrences(of: "Anteilumsatz: -28,939", with: "Anteilumsatz: 28,939"), "sale sign")
    try reject(daily.replacingOccurrences(of: "VERKAUF erteilt", with: "RÜCKGABE erteilt"), "unrecognized day booking")
    try reject(daily, "missing depot", in: ImportContext(accountId: account.id, accountCurrency: "EUR"))
    try reject(daily, "wrong cash currency", in: ImportContext(accountId: account.id, portfolioId: portfolio.id, accountCurrency: "USD"))
    try reject(daily, "wrong existing security currency", in: ImportContext(accountId: account.id,
        portfolioId: portfolio.id, existingSecurities: [Security(id: "usd", name: "DekaLux-GlobalResources TF",
            currency: "USD", isin: "LU0349172725")], accountCurrency: "EUR"))
    let fx = try fixture("Tagesauszug06.txt")
    try reject(fx.replacingOccurrences(of: "USD 6,88", with: "USD 7,88"), "conflicting FX amounts")
    let report = try fixture("Quartalsbericht03.txt")
    try reject(report.replacingOccurrences(of: "Kauf 36,00 216,100000", with: "Storno Kauf 36,00 216,100000"),
        "unrecognized report row")
    try reject(report.replacingOccurrences(of: "+0,167 18.07.2022 18.07.2022", with: "+0,167 18.07.2022"),
        "missing report date")
    let fee = try fixture("Quartalsbericht22.txt")
    try reject(fee.replacingOccurrences(of: "10,00 EUR belastet im Depot", with: "11,00 EUR belastet im Depot"),
        "conflicting depot fee")
    let dividend = try fixture("Quartalsbericht08.txt")
    try reject(dividend.replacingOccurrences(of: "255,360000 10,931", with: "255,360000 10,932"),
        "contradictory dividend balance")
    print("DekaBank: \(count) Prüfungen")
    return count
}

struct DekaBankCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.dekabank"
  static func run() async throws -> Int { try runDekaBankChecks() }
}
