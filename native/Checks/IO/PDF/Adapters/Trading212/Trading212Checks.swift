import Foundation
import PortfolioCore
import PortfolioIO

func runTrading212Checks() throws -> Int {
    let folder = CheckPaths.repository.appendingPathComponent("reference/trading212")
    let data = try Data(contentsOf: folder.appendingPathComponent("original.pp-0.90.0.json"))
    let oracle = try JSONSerialization.jsonObject(with: data) as! [String: Any]
    let cases = oracle["cases"] as! [[String: Any]]
    let account = Account(id: "eur", name: "Trading 212", currency: "EUR")
    let portfolio = Portfolio(id: "p", name: "Trading 212", referenceAccountId: account.id)
    let context = ImportContext(accountId: account.id, portfolioId: portfolio.id, accountCurrency: account.currency)
    func fixture(_ filename: String) throws -> String {
        try String(contentsOf: folder.appendingPathComponent(filename), encoding: .utf8)
    }
    func scale(_ raw: String, by factor: Decimal) -> String {
        NSDecimalNumber(decimal: Decimal(string: raw, locale: Locale(identifier: "en_US_POSIX"))! * factor).stringValue
    }

    var count = 0
    var total = 0
    for test in cases {
        let file = test["file"] as! String
        let expected = test["transactions"] as! [[String: Any]]
        let result = parsePDFText(try fixture(file), context: context)
        let transactions = result.transactions.filter { $0.ownerType == "portfolio" || $0.crossEntryId == nil }
        try require(result.source == "Trading 212" && result.errors.isEmpty && transactions.count == expected.count
            && (test["errors"] as! [String]).isEmpty && result.warnings.count == (file == "Aktivitaetsauszug03.txt" ? 1 : 0),
            "Trading 212 Originalbeleg \(file): \(result.errors)")
        count += 1
        total += transactions.count
        for (actual, original) in zip(transactions, expected) {
            let security = result.securities.first { $0.id == actual.securityId }
            let date = original["date"] as! String
            try require(actual.type == original["type"] as? String
                && actual.date == (date.count == 16 ? date + ":00" : date)
                && actual.currency == original["currency"] as? String
                && scale(actual.amount, by: 100) == original["amount"] as? String
                && scale(actual.shares, by: 100_000_000) == original["shares"] as? String
                && actual.note == original["note"] as? String
                && security?.isin == original["isin"] as? String && security?.ticker == original["ticker"] as? String
                && security?.currency == original["securityCurrency"] as? String
                && canonicalImportUnits(originalScaleImportUnits(actual)) == canonicalImportUnits(original["units"] as! [[String: Any]]),
                "Trading 212 Originalbuchung \(file) \(actual.type) \(date)")
            if let pairID = actual.crossEntryId {
                let peer = result.transactions.filter { $0.crossEntryId == pairID && $0.ownerType == "account" }
                try require(actual.ownerId == portfolio.id && peer.count == 1 && peer[0].ownerId == account.id
                    && peer[0].type == actual.type && peer[0].amount == actual.amount && peer[0].date == actual.date
                    && peer[0].securityId == actual.securityId && peer[0].shares == "0" && peer[0].units.isEmpty,
                    "Trading 212 Gegenbuchung")
            } else {
                try require(actual.ownerType == "account" && actual.ownerId == account.id, "Trading 212 Einzelbuchung")
            }
            count += 2
        }

        var document = PortfolioDocument()
        document.accounts = [account]
        document.portfolios = [portfolio]
        document.securities = result.securities
        document.transactions = result.transactions
        let xml = try parsePortfolioXML(exportPortfolioXML(document))
        let byID = Dictionary(uniqueKeysWithValues: xml.transactions.map { ($0.id, $0) })
        try require(xml.transactions.count == result.transactions.count && result.transactions.allSatisfy {
            guard let tx = byID[$0.id] else { return false }
            return tx.note == $0.note && tx.amount == $0.amount && tx.shares == $0.shares && tx.units == $0.units
                && tx.securityId == $0.securityId && tx.type == $0.type && tx.ownerId == $0.ownerId
                && tx.date == $0.date && tx.currency == $0.currency
        }, "Trading 212 XML-Rundlauf")
        count += 1
    }
    try require(cases.count == 3 && total == 50, "Trading 212 vollständiger öffentlicher Korpus")
    count += 1

    let first = try fixture("Aktivitaetsauszug01.txt")
    let third = try fixture("Aktivitaetsauszug03.txt")
    let mutations = [
        first.replacingOccurrences(of: "225.13 -", with: "226.13 -"),
        first.replacingOccurrences(of: "1.83 -0.48", with: "1.84 -0.48"),
        first.replacingOccurrences(of: "1 EUR - - -0.07", with: "1 EUR 0.01 - -0.07"),
        first.replacingOccurrences(of: "44501432006", with: "44501431724"),
        third.replacingOccurrences(of: "Währungsumtauschgebühr EUR 0 €0.00", with: "Währungsumtauschgebühr EUR -1 €-1.00"),
        first.replacingOccurrences(of: "Keine Daten verfügbar\n4/10", with: "Unbekannte Dividende\n4/10"),
    ]
    for (index, mutation) in mutations.enumerated() {
        let blocked = parsePDFText(mutation, context: context)
        try require(blocked.errors.count == 1 && blocked.transactions.isEmpty && blocked.securities.isEmpty,
                    "Trading 212 atomarer Schutzfall \(index)")
        count += 1
    }
    let wrongCurrency = parsePDFText(first, context: ImportContext(accountId: account.id, portfolioId: portfolio.id, accountCurrency: "USD"))
    try require(!wrongCurrency.errors.isEmpty && wrongCurrency.transactions.isEmpty, "Trading 212 Zielwährung")
    return count + 1
}

struct Trading212CheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.trading212"
  static func run() async throws -> Int { try runTrading212Checks() }
}
