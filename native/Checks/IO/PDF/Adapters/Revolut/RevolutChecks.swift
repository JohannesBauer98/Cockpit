import Foundation
import PortfolioCore
import PortfolioIO

func runRevolutChecks() throws -> Int {
    let folder = CheckPaths.repository.appendingPathComponent("reference/revolutltd")
    func load(_ file: String) throws -> String {
        try String(contentsOf: folder.appendingPathComponent(file), encoding: .utf8)
    }
    let data = try Data(contentsOf: folder.appendingPathComponent("original.pp-0.90.0.json"))
    let oracle = try JSONSerialization.jsonObject(with: data) as! [String: Any]
    let cases = oracle["cases"] as! [[String: Any]]
    let accounts = ["EUR", "USD"].map { Account(id: $0, name: $0, currency: $0) }
    let portfolio = Portfolio(id: "p", name: "Revolut", referenceAccountId: "EUR")
    let target = ImportContext(accountId: "EUR", portfolioId: portfolio.id, accountCurrency: "EUR",
                               currencyAccountIds: ["EUR": "EUR", "USD": "USD"])
    func scale(_ raw: String, by factor: Decimal) -> String {
        NSDecimalNumber(decimal: Decimal(string: raw, locale: Locale(identifier: "en_US_POSIX"))! * factor).stringValue
    }
    func exactUnits(_ units: [[String: Any]]) -> [[String?]] {
        units.map { row in
            ["type", "currency", "amount", "forexAmount", "forexCurrency", "exchangeRate"].map { row[$0] as? String }
        }
    }

    var count = 0
    var total = 0
    for test in cases {
        let file = test["file"] as! String
        let original = test["transactions"] as! [[String: Any]]
        let result = parsePDFText(try load(file), context: target)
        if file == "Sell01.txt" {
            try require(original.count == 1 && original[0]["amount"] as? String == "116612"
                && result.errors.count == 1 && result.errors[0].contains("Abrechnungsbetrag")
                && result.transactions.isEmpty && result.securities.isEmpty, "Revolut Stückpreis ist kein Gesamtbetrag")
            count += 1
            continue
        }
        let financial = result.transactions.filter { $0.ownerType == "portfolio" || $0.crossEntryId == nil }
        try require((test["errors"] as! [String]).isEmpty && result.source == "Revolut" && result.errors.isEmpty
            && financial.count == original.count, "Revolut Originalbeleg \(file): \(result.errors)")
        try require(result.warnings.count == (["AccountStatement02.txt", "AccountStatement03.txt"].contains(file) ? 1 : 0),
                    "Revolut Kassenbestandsabgleich \(file)")
        count += 2
        total += financial.count
        for (actual, row) in zip(financial, original) {
            let security = result.securities.first { $0.id == actual.securityId }
            let date = row["date"] as! String
            let ticker = row["ticker"] as? String
            try require(actual.type == row["type"] as? String && actual.currency == row["currency"] as? String
                && actual.date == (date.count == 16 ? date + ":00" : date)
                && scale(actual.amount, by: 100) == row["amount"] as? String
                && scale(actual.shares, by: 100_000_000) == row["shares"] as? String
                && actual.note == row["note"] as? String
                && exactUnits(originalScaleImportUnits(actual)) == exactUnits(row["units"] as! [[String: Any]])
                && security?.ticker == ticker && security?.isin == row["isin"] as? String
                && security?.name == ((row["securityName"] as? String) ?? ticker)
                && security?.currency == row["securityCurrency"] as? String, "Revolut Originalbuchung \(file) \(date)")
            if let pairID = actual.crossEntryId {
                let peer = result.transactions.filter { $0.crossEntryId == pairID && $0.ownerType == "account" }
                try require(actual.ownerId == portfolio.id && peer.count == 1 && peer[0].ownerId == actual.currency
                    && peer[0].type == actual.type && peer[0].amount == actual.amount && peer[0].date == actual.date
                    && peer[0].securityId == actual.securityId && peer[0].shares == "0" && peer[0].units.isEmpty,
                    "Revolut Gegenbuchung")
            } else {
                try require(actual.ownerType == "account" && actual.ownerId == actual.currency, "Revolut Einzelbuchung")
            }
            count += 2
        }
        var document = PortfolioDocument()
        document.accounts = accounts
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
        }, "Revolut XML-Rundlauf")
        count += 1
    }
    try require(cases.count == 5 && total == 72, "Revolut vollständiger öffentlicher Korpus")
    count += 1
    let modern = try load("AccountStatement03.txt")
    let legacy = try load("AccountStatement01.txt")
    let buy = try load("Buy01.txt")
    let mutations = [
        modern.replacingOccurrences(of: "€78.56 €0 €0", with: "€79.56 €0 €0"),
        modern.replacingOccurrences(of: "€0.05 €0 €0", with: "€0.05 €0.01 €0"),
        modern.replacingOccurrences(of: "€37.06 €0 €0", with: "€37.06 $0 €0"),
        legacy.replacingOccurrences(of: "Agency. 7 11.7095", with: "Agency. 6 11.7095"),
        buy.replacingOccurrences(of: "€38.19 €100 06", with: "€38.19 €200 06"),
    ]
    for (index, input) in mutations.enumerated() {
        let blocked = parsePDFText(input, context: target)
        try require(blocked.errors.count == 1 && blocked.transactions.isEmpty && blocked.securities.isEmpty,
                    "Revolut atomarer Schutzfall \(index)")
        count += 1
    }
    let wrong = parsePDFText(legacy, context: ImportContext(accountId: "EUR", portfolioId: "p", accountCurrency: "EUR"))
    try require(!wrong.errors.isEmpty && wrong.transactions.isEmpty, "Revolut Zielwährung")
    return count + 1
}

struct RevolutCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.revolut"
  static func run() async throws -> Int { try runRevolutChecks() }
}
