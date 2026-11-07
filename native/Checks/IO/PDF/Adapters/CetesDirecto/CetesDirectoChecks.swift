import Foundation
import PortfolioCore
import PortfolioIO

func runCetesDirectoChecks() throws -> Int {
    let root = CheckPaths.repository.appendingPathComponent("reference/cetesdirecto")
    func rows(_ file: String) throws -> [[String: Any]] {
        let data = try Data(contentsOf: root.appendingPathComponent(file))
        let report = try JSONSerialization.jsonObject(with: data) as! [String: Any]
        let cases = report["cases"] as! [[String: Any]]
        try require(cases.count == 1 && (cases[0]["errors"] as! [String]).isEmpty, "Cetesdirecto Referenzumfang")
        return cases[0]["transactions"] as! [[String: Any]]
    }
    let raw = try String(contentsOf: root.appendingPathComponent("EdoCta01.txt"), encoding: .utf8)
    let original = try rows("original.pp-0.90.0.json")
    let corrected = try rows("corrected.upstream.json")
    try require(original.count == 12 && original[0]["shares"] as? String == "608000000"
        && original[1]["taxes"] as? String == "620" && original[8]["type"] as? String == "DIVIDENDS",
        "Cetesdirecto bekannte Abweichungen des unveränderten Original-JAR")

    let account = Account(id: "mxn", name: "Cetesdirecto", currency: "MXN")
    let portfolio = Portfolio(id: "p", name: "Cetesdirecto", referenceAccountId: account.id)
    let context = ImportContext(accountId: account.id, portfolioId: portfolio.id, accountCurrency: account.currency)
    let result = parsePDFText(raw, context: context)
    let securities = Dictionary(uniqueKeysWithValues: result.securities.map { ($0.id, $0) })
    let trades = result.transactions.filter { $0.ownerType == "portfolio" }
    try require(result.source == "Cetesdirecto" && result.errors.isEmpty && trades.count == 12
        && corrected.count == 12 && result.transactions.count == 24 && securities.count == 9,
        "Cetesdirecto Originalbeleg: \(result.errors)")
    func decimal(_ raw: String) -> Decimal { Decimal(string: raw, locale: Locale(identifier: "en_US_POSIX"))! }
    func scale(_ raw: String, by factor: Decimal) -> String {
        NSDecimalNumber(decimal: decimal(raw) * factor).stringValue
    }
    var count = 4
    var accountChange = Decimal.zero
    for (trade, row) in zip(trades, corrected) {
        let sec = securities[trade.securityId ?? ""]
        let date = row["date"] as! String
        try require(trade.type == row["type"] as? String && trade.date == (date.count == 16 ? date + ":00" : date)
            && trade.currency == row["currency"] as? String && scale(trade.amount, by: 100) == row["amount"] as? String
            && scale(trade.shares, by: 100_000_000) == row["shares"] as? String && trade.note == row["note"] as? String
            && sec?.name == row["securityName"] as? String && sec?.wkn == nil && sec?.currency == "MXN"
            && canonicalImportUnits(originalScaleImportUnits(trade)) == canonicalImportUnits(row["units"] as! [[String: Any]]),
            "Cetesdirecto korrigierte Originalbuchung \(date)")
        let peer = result.transactions.filter { $0.ownerType == "account" && $0.crossEntryId == trade.crossEntryId }
        try require(trade.crossEntryId != nil && peer.count == 1 && peer[0].ownerId == account.id
            && peer[0].securityId == trade.securityId && peer[0].type == trade.type && peer[0].date == trade.date
            && peer[0].amount == trade.amount && peer[0].shares == "0" && peer[0].units.isEmpty,
            "Cetesdirecto Gegenbuchung")
        accountChange += (trade.type == "BUY" ? -1 : 1) * decimal(peer[0].amount)
        count += 2
    }
    try require(accountChange == decimal("0.52"), "Cetesdirecto ausgewiesene Änderung des Kassenbestands")
    count += 1

    var document = PortfolioDocument()
    document.accounts = [account]
    document.portfolios = [portfolio]
    document.securities = result.securities
    document.transactions = result.transactions
    let xml = try parsePortfolioXML(exportPortfolioXML(document))
    let byID = Dictionary(uniqueKeysWithValues: xml.transactions.map { ($0.id, $0) })
    try require(xml.transactions.count == result.transactions.count && result.transactions.allSatisfy {
        guard let tx = byID[$0.id] else { return false }
        return tx.amount == $0.amount && tx.shares == $0.shares && tx.units == $0.units
            && tx.note == $0.note && tx.securityId == $0.securityId && tx.type == $0.type
    }, "Cetesdirecto XML-Rundlauf")
    count += 1

    let mutations = [
        raw.replacingOccurrences(of: "Saldo final 0.80", with: "Saldo final 0.81"),
        raw.replacingOccurrences(of: "6,080 9.95730000 2", with: "6.080 9.95730000 2"),
        raw.replacingOccurrences(of: "SVD147779466ISR", with: "SVD147779467ISR"),
        raw.replacingOccurrences(of: "6,055 0 0.00 60,550.00", with: "6,055 0 0.00 60,551.00"),
        raw.replacingOccurrences(of: "SVD148097667COMPSI", with: "SVD148097667SONSTIGES"),
    ]
    for (index, input) in mutations.enumerated() {
        let blocked = parsePDFText(input, context: context)
        try require(blocked.errors.count == 1 && blocked.transactions.isEmpty && blocked.securities.isEmpty,
                    "Cetesdirecto atomarer Schutzfall \(index)")
        count += 1
    }
    let existing = Security(id: "fund", name: "BONDDIA (PF2)", currency: "MXN")
    var existingContext = context
    existingContext.existingSecurities = [existing]
    let reused = parsePDFText(raw, context: existingContext)
    try require(reused.errors.isEmpty && reused.securities.count == 8
        && reused.transactions.filter { $0.securityId == existing.id }.count == 8,
        "Cetesdirecto wiederverwendetes Fonds-Wertpapier")
    return count + 1
}

struct CetesDirectoCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.cetesdirecto"
  static func run() async throws -> Int { try runCetesDirectoChecks() }
}
