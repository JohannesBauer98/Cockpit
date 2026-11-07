import Foundation
import PortfolioCore
import PortfolioIO

func runBBVAChecks() throws -> Int {
    let root = CheckPaths.repository.appendingPathComponent("reference/bancobilbaovizcayaargentaria")
    let account = Account(id: "eur", name: "BBVA", currency: "EUR")
    let depot = Portfolio(id: "p", name: "BBVA", referenceAccountId: account.id)
    let context = ImportContext(accountId: account.id, portfolioId: depot.id, accountCurrency: account.currency)
    let existing = Security(id: "local", name: "Existing reference security", currency: "EUR", isin: "US02079K3059")
    var count = 0
    var originalCases = 0
    var originalBookings = 0
    func input(_ file: String) throws -> String {
        try String(contentsOf: root.appendingPathComponent(file), encoding: .utf8)
    }
    func scale(_ raw: String, by factor: Decimal) -> String {
        NSDecimalNumber(decimal: Decimal(string: raw, locale: Locale(identifier: "en_US_POSIX"))! * factor).stringValue
    }

    for report in ["original.pp-0.90.0.json", "derived.pp-0.90.0.json", "existing-eur.pp-0.90.0.json"] {
        let data = try Data(contentsOf: root.appendingPathComponent(report))
        let oracle = try JSONSerialization.jsonObject(with: data) as! [String: Any]
        let cases = oracle["cases"] as! [[String: Any]]
        var target = context
        if report.hasPrefix("existing") { target.existingSecurities = [existing] }
        for test in cases {
            let file = test["file"] as! String
            let relative = report.hasPrefix("derived") ? "derived/" + file : file
            let expected = test["transactions"] as! [[String: Any]]
            let result = parsePDFText(try input(relative), context: target)
            if report.hasPrefix("original") { originalCases += 1 }
            if ["Compra01.txt", "Venta01.txt"].contains(file) {
                try require(result.errors.count == 1 && result.errors[0].contains("Nettobetrag")
                    && result.transactions.isEmpty && result.securities.isEmpty, "BBVA widersprüchliche Kosten \(file): \(result.errors)")
                count += 1
                continue
            }
            let rows = result.transactions.filter { $0.ownerType == "portfolio" || $0.crossEntryId == nil }
            try require(result.source == "Banco Bilbao Vizcaya Argentaria" && result.errors.isEmpty
                && (test["errors"] as! [String]).isEmpty && rows.count == expected.count,
                "BBVA Originalbeleg \(file): \(result.errors)")
            if report.hasPrefix("original") { originalBookings += rows.count }
            count += 1
            for (actual, original) in zip(rows, expected) {
                let security = (target.existingSecurities + result.securities).first { $0.id == actual.securityId }
                let date = original["date"] as! String
                try require(actual.type == original["type"] as? String
                    && actual.date == (date.count == 16 ? date + ":00" : date)
                    && actual.currency == original["currency"] as? String
                    && scale(actual.amount, by: 100) == original["amount"] as? String
                    && scale(actual.shares, by: 100_000_000) == original["shares"] as? String
                    && security?.isin == original["isin"] as? String
                    && security?.name == original["securityName"] as? String
                    && security?.currency == original["securityCurrency"] as? String
                    && canonicalImportUnits(originalScaleImportUnits(actual)) == canonicalImportUnits(original["units"] as! [[String: Any]]),
                    "BBVA Originalbuchung \(file) \(actual.type) \(date)")
                if let pair = actual.crossEntryId {
                    let peers = result.transactions.filter { $0.ownerType == "account" && $0.crossEntryId == pair }
                    try require(actual.ownerId == depot.id && peers.count == 1 && peers[0].ownerId == account.id
                        && peers[0].amount == actual.amount && peers[0].date == actual.date
                        && peers[0].type == actual.type && peers[0].securityId == actual.securityId && peers[0].units.isEmpty,
                        "BBVA Gegenbuchung")
                } else {
                    try require(actual.ownerId == account.id && actual.ownerType == "account", "BBVA Kontobuchung")
                }
                count += 2
            }

            var document = PortfolioDocument()
            document.accounts = [account]
            document.portfolios = [depot]
            document.securities = target.existingSecurities + result.securities
            document.transactions = result.transactions
            let xml = try parsePortfolioXML(exportPortfolioXML(document))
            let byID = Dictionary(uniqueKeysWithValues: xml.transactions.map { ($0.id, $0) })
            try require(xml.transactions.count == result.transactions.count && result.transactions.allSatisfy {
                guard let tx = byID[$0.id] else { return false }
                return tx.amount == $0.amount && tx.shares == $0.shares && tx.units == $0.units
                    && tx.type == $0.type && tx.ownerId == $0.ownerId && tx.securityId == $0.securityId
            }, "BBVA XML-Rundlauf")
            count += 1
        }
    }
    try require(originalCases == 7 && originalBookings == 8, "BBVA vollständige öffentliche Referenz")
    count += 1
    let fund = try input("Compra02.txt")
    let dividend = try input("Dividendos01.txt")
    let custody = try input("Comisiones01.txt")
    let mutations = [
        fund.replacingOccurrences(of: "451,5550246", with: "450,5550246"),
        dividend.replacingOccurrences(of: "RETENCION EN ORIGEN USD -1,34", with: "RETENCION EN ORIGEN USD -1,24"),
        custody.replacingOccurrences(of: "IMPORTE TOTAL 134,16", with: "IMPORTE TOTAL 134,17"),
        fund + "\n" + dividend,
    ]
    for (index, raw) in mutations.enumerated() {
        let blocked = parsePDFText(raw, context: context)
        try require(blocked.errors.count == 1 && blocked.transactions.isEmpty && blocked.securities.isEmpty,
                    "BBVA atomarer Schutzfall \(index)")
        count += 1
    }
    let wrong = parsePDFText(fund, context: ImportContext(accountId: "usd", portfolioId: depot.id, accountCurrency: "USD"))
    try require(!wrong.errors.isEmpty && wrong.transactions.isEmpty, "BBVA Zielwährung")
    return count + 1
}

struct BBVACheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.bbva"
  static func run() async throws -> Int { try runBBVAChecks() }
}
