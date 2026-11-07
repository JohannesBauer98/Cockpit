import ReferenceCases
import Foundation
import PortfolioCore
import PortfolioIO

func runCSVTransferChecks() throws -> Int {
    let fixtures = try JSONSerialization.jsonObject(with: Data(contentsOf: ReferenceCase(id: "csv/csv-transfer-fixtures").file("metadata/csv-transfer-fixtures.json"))) as! [[String: Any]]
    let golden = try JSONSerialization.jsonObject(with: Data(contentsOf: ReferenceCase(id: "csv/csv-transfer-fixtures").file("oracle/csv-transfer-fixtures"))) as! [String: Any]
    let results = Dictionary(uniqueKeysWithValues: (golden["cases"] as! [[String: Any]]).map { ($0["id"] as! String, $0) })
    let columns = [("date", "Datum"), ("type", "Typ"), ("value", "Betrag"), ("currency", "Währung"), ("shares", "Stück"), ("name", "Wertpapier"), ("isin", "ISIN"), ("note", "Notiz"), ("fees", "Gebühren"), ("taxes", "Steuern"), ("gross", "Bruttobetrag"), ("currencyGross", "Währung Bruttobetrag"), ("exchangeRate", "Wechselkurs")]
    func csv(_ values: [String: String]) -> String { columns.map(\.1).joined(separator: ";") + "\n" + columns.map { values[$0.0] ?? "" }.joined(separator: ";") }
    func scaled(_ value: String, _ factor: Decimal) -> String { NSDecimalNumber(decimal: Decimal(string: value)! * factor).stringValue }
    func canonical(_ x: String) -> String { NSDecimalNumber(decimal: Decimal(string: x)!).stringValue }
    var count = try runCSVNamedTargetChecks()
    for scenario in fixtures {
        let id = scenario["id"] as! String, original = results[id]!, values = scenario["values"] as! [String: String]
        let account = scenario["extractor"] as! String == "account"
        let primaryAccount = Account(id: "account-primary", name: "Primary", currency: scenario["primaryCurrency"] as! String)
        let secondaryAccount = Account(id: "account-secondary", name: "Secondary", currency: scenario["secondaryCurrency"] as! String)
        let primaryPortfolio = Portfolio(id: "portfolio-primary", name: "Primary portfolio")
        let secondaryPortfolio = Portfolio(id: "portfolio-secondary", name: "Secondary portfolio")
        let security = (scenario["existingCurrency"] as? String).map { [Security(id: "security-existing", name: "Existing", currency: $0, isin: "US0378331005")] } ?? []
        let context = ImportContext(accountId: primaryAccount.id, portfolioId: primaryPortfolio.id, existingSecurities: security)
        let targets: CSVTransferTargets = account ? .accounts(primary: primaryAccount, secondary: secondaryAccount) : .portfolios(primary: primaryPortfolio, secondary: secondaryPortfolio)
        let mapping = CSVMapping(decimalSeparator: ".", transferTargets: targets)
        let result = parseCSV(csv(values), context: context, mapping: mapping)
        let expectedReject = !(original["errors"] as! [String]).isEmpty || (account && values["gross"] != nil && values["value"] != "99.00")
        if expectedReject {
            try require(!result.errors.isEmpty && result.transactions.isEmpty && result.securities.isEmpty, "CSV transfer must reject atomically \(id)")
            count += 1; continue
        }
        let rows = original["transactions"] as! [[String: Any]]
        try require(result.errors.isEmpty && result.transactions.count == 2 && rows.count == 2, "CSV transfer rows \(id): \(result.errors)")
        count += 1
        for row in rows {
            guard let tx = result.transactions.first(where: { $0.ownerId == row["ownerId"] as? String }) else { throw NSError(domain: "Missing owner: \(id)", code: 1) }
            let date = row["date"] as! String
            let originalDate = date.count == 16 ? date + ":00" : date
            let sec = (security + result.securities).first { $0.id == tx.securityId }
            let expectedUnits = row["units"] as! [[String: Any]]
            try require(tx.type == row["type"] as? String && tx.date == originalDate && tx.currency == row["currency"] as? String && scaled(tx.amount, 100) == row["amount"] as? String && scaled(tx.shares, 100_000_000) == row["shares"] as? String && tx.note == row["note"] as? String && sec?.isin == row["isin"] as? String && sec?.currency == row["securityCurrency"] as? String && tx.units.count == expectedUnits.count, "CSV transfer values \(id) \(tx.ownerId)")
            count += 1
            for (actual, original) in zip(tx.units, expectedUnits) {
                try require(actual.type == original["type"] as? String && actual.currency == original["currency"] as? String && scaled(actual.amount, 100) == original["amount"] as? String && actual.forexCurrency == original["forexCurrency"] as? String && actual.forexAmount.map { scaled($0, 100) } == original["forexAmount"] as? String && actual.exchangeRate.map(canonical) == (original["exchangeRate"] as? String).map(canonical), "CSV transfer FX unit \(id)")
                count += 1
            }
        }
        try require(result.transactions[0].crossEntryId != nil && result.transactions[0].crossEntryId == result.transactions[1].crossEntryId, "CSV paired identity \(id)")
        count += 1
        var document = PortfolioDocument(securities: security + result.securities, accounts: [primaryAccount, secondaryAccount], portfolios: [primaryPortfolio, secondaryPortfolio], transactions: result.transactions)
        document.rawXml = nil
        let restored = try parsePortfolioXML(exportPortfolioXML(document))
        let restoredPair = restored.transactions.filter { $0.crossEntryId != nil }
        try require(restoredPair.count == 2 && Set(restoredPair.map(\.ownerId)) == Set(result.transactions.map(\.ownerId)) && Set(restoredPair.map(\.type)) == Set(["TRANSFER_IN", "TRANSFER_OUT"]) && restoredPair[0].crossEntryId == restoredPair[1].crossEntryId, "CSV transfer XML pair round trip \(id)")
        count += 1
        if values["fees"] != nil || values["taxes"] != nil || (account && values["isin"] != nil) || (!account && values["type"] == "TRANSFER_IN") { try require(!result.warnings.isEmpty, "CSV transfer ignored fields warned \(id)"); count += 1 }
    }
    let primary = Account(id: "primary", name: "Hauptkonto", currency: "EUR")
    let secondary = Account(id: "secondary", name: "Nebenkonto", currency: "EUR")
    let context = ImportContext(accountId: primary.id)
    let targets = CSVMapping(decimalSeparator: ".", transferTargets: .accounts(primary: primary, secondary: secondary))
    var base: [String: String] = ["date":"2025-01-15", "type":"TRANSFER_OUT", "value":"10", "currency":"EUR"]
    let missing = parseCSV(csv(base), context: context)
    try require(!missing.errors.isEmpty && missing.transactions.isEmpty, "CSV transfer missing targets rejected"); count += 1
    let same = parseCSV(csv(base), context: context, mapping: CSVMapping(decimalSeparator: ".", transferTargets: .accounts(primary: primary, secondary: primary)))
    try require(!same.errors.isEmpty && same.transactions.isEmpty, "CSV transfer identical targets rejected"); count += 1
    let mismatch = parseCSV(csv(base), context: ImportContext(accountId: "other"), mapping: targets)
    try require(!mismatch.errors.isEmpty && mismatch.transactions.isEmpty, "CSV transfer mismatched primary rejected"); count += 1
    base["type"] = "DEPOSIT"
    let transferRow = csv(["date":"2025-01-16", "type":"TRANSFER_OUT", "value":"10", "currency":"EUR"]).components(separatedBy: "\n")[1]
    let mixed = csv(base) + "\n" + transferRow
    let mixedResult = parseCSV(mixed, context: context, mapping: targets)
    try require(mixedResult.errors.isEmpty && mixedResult.transactions.count == 3, "CSV regular and transfer rows coexist"); count += 1
    let wrongTarget = "Datum;Typ;Betrag;Währung;Gegenkonto\n2025-01-15;TRANSFER_OUT;10;EUR;Falsches Konto"
    let denied = parseCSV(wrongTarget, context: context, mapping: targets)
    try require(!denied.errors.isEmpty && denied.transactions.isEmpty, "CSV filled wrong secondary name rejected"); count += 1
    let english = "Datum;Typ;Betrag;Währung;Offset Account\n2025-01-15;TRANSFER_OUT;10;EUR;Falsches Konto"
    let englishDenied = parseCSV(english, context: context, mapping: targets)
    try require(!englishDenied.errors.isEmpty && englishDenied.transactions.isEmpty, "CSV English target name cannot be ignored"); count += 1
    let zeros = "Datum;Typ;Betrag;Währung;Gebühren;Steuern\n2025-01-15;TRANSFER_OUT;10;EUR;0;0"
    let zeroCosts = parseCSV(zeros, context: context, mapping: targets)
    try require(zeroCosts.errors.isEmpty && !zeroCosts.warnings.isEmpty, "CSV explicitly supplied zero costs are disclosed"); count += 1
    let emptyTarget = Account(id: "", name: "Fehlt", currency: "EUR")
    let empty = parseCSV(csv(["date":"2025-01-15", "type":"TRANSFER_OUT", "value":"10", "currency":"EUR"]), context: context, mapping: CSVMapping(decimalSeparator: ".", transferTargets: .accounts(primary: primary, secondary: emptyTarget)))
    try require(!empty.errors.isEmpty && empty.transactions.isEmpty, "CSV empty target rejected"); count += 1
    let mixedNames = "Datum;Typ;Betrag;Währung;Konto;Gegenkonto\n2025-01-15;TRANSFER_OUT;10;EUR;Hauptkonto;Nebenkonto\n2025-01-16;DEPOSIT;10;EUR;Nebenkonto;"
    let mixedNamedResult = parseCSV(mixedNames, context: context, mapping: targets)
    try require(!mixedNamedResult.errors.isEmpty && mixedNamedResult.transactions.count == 2 && mixedNamedResult.transactions.allSatisfy { $0.type.hasPrefix("TRANSFER_") }, "Regular secondary-account row rejected without misrouting"); count += 1
    let goodNames = mixedNames.replacingOccurrences(of: "DEPOSIT;10;EUR;Nebenkonto;", with: "DEPOSIT;10;EUR;Hauptkonto;")
    let goodNamedResult = parseCSV(goodNames, context: context, mapping: targets)
    try require(goodNamedResult.errors.isEmpty && goodNamedResult.transactions.count == 3 && goodNamedResult.transactions.last?.ownerId == primary.id, "Regular primary-account row uses explicit target"); count += 1
    let duplicateName = Account(id: "secondary", name: primary.name, currency: "EUR")
    let ambiguous = parseCSV("Datum;Typ;Betrag;Währung;Konto\n2025-01-16;DEPOSIT;10;EUR;Hauptkonto", context: context, mapping: CSVMapping(decimalSeparator: ".", transferTargets: .accounts(primary: primary, secondary: duplicateName), accountTarget: primary))
    try require(!ambiguous.errors.isEmpty && ambiguous.transactions.isEmpty, "Equal account names do not select a hidden owner"); count += 1
    let unresolved = parseCSV("Datum;Typ;Betrag;Währung;Konto\n2025-01-16;DEPOSIT;10;EUR;Hauptkonto", context: context)
    try require(!unresolved.errors.isEmpty && unresolved.transactions.isEmpty, "Named account requires actual selected target"); count += 1
    let hiddenSecondary = parseCSV("Datum;Typ;Betrag;Währung;Gegenkonto\n2025-01-16;DEPOSIT;10;EUR;Nebenkonto", context: context, mapping: targets)
    try require(!hiddenSecondary.errors.isEmpty && hiddenSecondary.transactions.isEmpty, "Ordinary booking cannot ignore offset account"); count += 1
    let hiddenMapped = parseCSV("Datum;Typ;Betrag;Währung;Gegenkonto;Other\n2025-01-16;DEPOSIT;10;EUR;Nebenkonto;", context: context, mapping: CSVMapping(columns: ["account2nd":"Other"], decimalSeparator: ".", accountTarget: primary))
    try require(!hiddenMapped.errors.isEmpty && hiddenMapped.transactions.isEmpty, "Mapped-away target field rejected on ordinary booking"); count += 1
    let wrongID = parseCSV("Datum;Typ;Betrag;Währung;Konto\n2025-01-16;DEPOSIT;10;EUR;Hauptkonto", context: context, mapping: CSVMapping(decimalSeparator: ".", accountTarget: secondary))
    try require(!wrongID.errors.isEmpty && wrongID.transactions.isEmpty, "Target object ID must match import context"); count += 1
    let selectedPortfolio = Portfolio(id: "portfolio-primary", name: "Depot A")
    let otherPortfolio = Portfolio(id: "portfolio-secondary", name: "Depot B")
    let portfolioContext = ImportContext(accountId: primary.id, portfolioId: selectedPortfolio.id)
    let portfolioMapping = CSVMapping(decimalSeparator: ".", transferTargets: .portfolios(primary: selectedPortfolio, secondary: otherPortfolio), accountTarget: primary, portfolioTarget: selectedPortfolio)
    let portfolioCSV = "Datum;Typ;Betrag;Währung;Stück;ISIN;Depot;Konto\n2025-01-15;DELIVERY_INBOUND;10;EUR;1;US0378331005;Depot A;Hauptkonto"
    let matchedPortfolio = parseCSV(portfolioCSV, context: portfolioContext, mapping: portfolioMapping)
    try require(matchedPortfolio.errors.isEmpty && matchedPortfolio.transactions.first?.ownerId == selectedPortfolio.id, "Named portfolio row targets selected portfolio"); count += 1
    let wrongPortfolio = parseCSV(portfolioCSV.replacingOccurrences(of: ";Depot A;", with: ";Depot B;"), context: portfolioContext, mapping: portfolioMapping)
    try require(!wrongPortfolio.errors.isEmpty && wrongPortfolio.transactions.isEmpty && wrongPortfolio.securities.isEmpty, "Secondary portfolio name cannot silently route primary"); count += 1
    return count
}

private func runCSVNamedTargetChecks() throws -> Int {
    let accounts = [Account(id: "a", name: "Alpha", currency: "EUR"), Account(id: "b", name: "Beta", currency: "EUR"),
                    Account(id: "c", name: "Archived", currency: "EUR", retired: true)]
    let portfolios = [Portfolio(id: "p", name: "Growth", referenceAccountId: "a"),
                      Portfolio(id: "q", name: "Income", referenceAccountId: "b")]
    let header = "Datum;Typ;Betrag;Währung;Konto;Gegenkonto;Depot;Gegendepot;ISIN;Stück\n"
    let mapping = CSVMapping(namedTargets: CSVNamedTargets(accounts: accounts, portfolios: portfolios))
    let context = ImportContext(accountId: "")
    let valid = parseCSV(header + """
        2025-01-01;DEPOSIT;10;EUR;Beta;;;;;
        2025-01-02;BUY;20;EUR;Alpha;;Growth;;US0378331005;2
        2025-01-03;TRANSFER_OUT;7;EUR;Beta;Alpha;;;;
        2025-01-04;TRANSFER_OUT;0;EUR;;;Growth;Income;US0378331005;1
        """, context: context, mapping: mapping)
    try require(valid.errors.isEmpty && valid.transactions.map(\.ownerId) == ["b", "p", "a", "b", "a", "p", "q"], "Named CSV rows resolve cash and securities destinations: \(valid.errors)")
    let pairCounts = Dictionary(grouping: valid.transactions.compactMap(\.crossEntryId), by: { $0 }).values.map(\.count)
    try require(pairCounts.sorted() == [2, 2, 2], "Named CSV routes preserve buy and transfer pairs")
    let document = PortfolioDocument(securities: valid.securities, accounts: accounts, portfolios: portfolios, transactions: valid.transactions)
    let restored = try parsePortfolioXML(exportPortfolioXML(document))
    try require(restored.transactions.count == 7 && Set(restored.transactions.map(\.ownerId)) == ["a", "b", "p", "q"], "Named CSV destinations survive XML exchange")
    let rejectedRows = ["2025-01-01;DEPOSIT;10;EUR;Growth;;;;;", "2025-01-01;DEPOSIT;10;EUR;Archived;;;;;",
                        "2025-01-01;DEPOSIT;10;EUR;Beta;;Growth;;;", "2025-01-01;TRANSFER_OUT;10;EUR;Beta;Beta;;;;",
                        "2025-01-01;BUY;10;EUR;;;Growth;;US0378331005;1"]
    for row in rejectedRows {
        let denied = parseCSV(header + row, context: context, mapping: mapping)
        try require(!denied.errors.isEmpty && denied.transactions.isEmpty && denied.securities.isEmpty, "Named CSV never guesses missing, retired or incompatible destinations")
    }
    let ambiguous = CSVMapping(namedTargets: CSVNamedTargets(accounts: accounts + [Account(id: "d", name: "Beta", currency: "EUR")], portfolios: portfolios))
    let denied = parseCSV(header + "2025-01-01;DEPOSIT;10;EUR;Beta;;;;;", context: context, mapping: ambiguous)
    try require(!denied.errors.isEmpty && denied.transactions.isEmpty, "Named CSV rejects ambiguous exact names")
    return 4 + rejectedRows.count
}

struct CSVTransferCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.csv.csvtransfer"
  static func run() async throws -> Int { try runCSVTransferChecks() }
}
