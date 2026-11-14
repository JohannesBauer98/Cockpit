import ReferenceCases
import Foundation
import PortfolioCore
import PortfolioIO

func runNativeImportChecks() throws -> Int {
    try require(pdfNormalizedLines("  A  B\n\n C  ") == ["A  B", "", "C"], "PDF trim preserves internal and blank lines")
    try require(pdfNormalizedLines("  A\t B\n\n C  ", collapsingWhitespace: true) == ["A B", "", "C"], "PDF collapse preserves line positions")
    try require(pdfNormalizedLines("Cafe\u{0301}") == ["Café"], "PDF normalization composes Unicode")
    let root = CheckPaths.repository
    let context = ImportContext(accountId: "a", portfolioId: "p", baseCurrency: "EUR", accountCurrency: "EUR")
    let csv = parseCSV("Datum;Typ;Wertpapier;Betrag;Währung;Stück;Notiz\r\n02.01.2025;Kauf;Test;1.001,25;EUR;10;\"Mehrzeilig\nmit \"\"Zitat\"\"\"", context: context)
    try require(csv.errors.isEmpty && csv.transactions.count == 2, "Native CSV: \(csv.errors)")
    try require(csv.transactions[0].amount == "1001.25" && csv.transactions[0].shares == "10", "Native CSV decimal scale")
    try require(csv.transactions[1].shares == "0" && csv.transactions[1].units.isEmpty && csv.transactions[0].crossEntryId == csv.transactions[1].crossEntryId, "Native import pair invariant")
    try require(!parseCSV("Datum;Typ;Betrag\n31.02.2025;Einzahlung;1", context: context).errors.isEmpty, "Native CSV invalid calendar date")
    try require(!parseCSV("Datum;Typ;Betrag\n\"offen", context: context).errors.isEmpty, "Native CSV malformed quotes")
    let foreignContext = ImportContext(accountId: "a", portfolioId: "p", existingSecurities: [Security(id: "foreign", name: "US Aktie", currency: "USD", isin: "US0378331005")], accountCurrency: "EUR")
    let unsupportedFX = parseCSV("Datum;Typ;ISIN;Betrag;Währung;Stück\n2025-01-01;BUY;US0378331005;100;EUR;1", context: foreignContext)
    try require(!unsupportedFX.errors.isEmpty && unsupportedFX.transactions.isEmpty, "Existing foreign security requires supported FX evidence")
    let excessiveShares = parseIBFlexXML("<FlexStatement><Trade assetCategory=\"OPT\" buySell=\"BUY\" currency=\"EUR\" netCash=\"10\" quantity=\"0.00000001\" multiplier=\"0.1\" tradeDate=\"20250101\" symbol=\"OPT\"/></FlexStatement>", context: context)
    try require(!excessiveShares.errors.isEmpty && excessiveShares.transactions.isEmpty, "IB multiplied shares retain supported precision")
    let unsupportedAction = parseIBFlexXML("<FlexStatement><CorporateAction type=\"SPLIT\"/></FlexStatement>", context: context)
    try require(!unsupportedAction.errors.isEmpty, "Unsupported IB corporate action blocks commit")
    for section in ["Transfer", "FxTransaction", "OptionEAE", "SLBActivity"] {
        let mixed = parseIBFlexXML("<FlexStatement><CashTransaction type=\"Deposits\" amount=\"100\" currency=\"EUR\" reportDate=\"20250101\"/><\(section) amount=\"10\"/></FlexStatement>", context: context)
        try require(mixed.transactions.count == 1 && mixed.errors.contains(where: { $0.contains(section) }), "Unsupported IB section cannot silently disappear beside valid cash: \(section)")
    }
    let mixedAccounts = parseIBFlexXML("<FlexStatement><CashTransaction accountId=\"A\" type=\"Deposits\" amount=\"100\" currency=\"EUR\" reportDate=\"20250101\"/><CorporateAction accountId=\"B\" assetCategory=\"STK\" quantity=\"1\" proceeds=\"0\" currency=\"EUR\" reportDate=\"20250101\" symbol=\"X\"/></FlexStatement>", context: context)
    try require(!mixedAccounts.errors.isEmpty && mixedAccounts.transactions.isEmpty, "Corporate action from a second IB account cannot be assigned silently")
    let flexDeposit = #"<CashTransaction type="Deposits" amount="100" currency="EUR" reportDate="20250101"/>"#
    let accountA = #"<FlexStatement accountId="A"><AccountInformation accountId="A"/>"# + flexDeposit + "</FlexStatement>"
    let multiAccountFlex = try String(contentsOf: ReferenceCase(id: "flex/synthetic-flex-multiple-accounts").file("input/synthetic-flex-multiple-accounts"), encoding: .utf8)
    let mixedStatements = parseIBFlexXML(multiAccountFlex, context: context)
    try require(!mixedStatements.errors.isEmpty && mixedStatements.transactions.isEmpty, "IB statements with different header accounts cannot be flattened into one destination")
    let sources = try inspectIBFlexSourceAccounts(multiAccountFlex)
    try require(sources.map(\.id) == ["TEST-A", "TEST-B"] && sources.map(\.currencies) == [["EUR"], ["EUR"]], "Flex inspection reads source IDs even when rows omit them")
    let destinations = ["TEST-A": IBFlexStatementDestination(accounts: ["EUR": Account(id: "a", name: "First", currency: "EUR")]),
                        "TEST-B": IBFlexStatementDestination(accounts: ["EUR": Account(id: "b", name: "Second", currency: "EUR")])]
    let multiple = parseIBFlexXML(multiAccountFlex, context: context, statementDestinations: destinations)
    let multiOracle = try JSONSerialization.jsonObject(with: Data(contentsOf: ReferenceCase(id: "flex/ibflex-multiple-accounts").file("oracle/ibflex-multiple-accounts"))) as! [String: Any]
    let originalDeposits = (multiOracle["cases"] as! [[String: Any]])[0]["transactions"] as! [[String: Any]]
    try require(multiple.errors.isEmpty && multiple.transactions.map(\.ownerId) == ["a", "b"]
        && multiple.transactions.map(\.type) == originalDeposits.compactMap { $0["type"] as? String }
        && multiple.transactions.map { NSDecimalNumber(decimal: Decimal(string: $0.amount)! * 100).stringValue } == originalDeposits.compactMap { $0["amount"] as? String }, "Explicit Flex mapping preserves original deposits under separate owners: \(multiple.errors)")
    let reused = parseIBFlexXML(multiAccountFlex, context: context, statementDestinations: ["TEST-A": destinations["TEST-A"]!, "TEST-B": destinations["TEST-A"]!])
    let partial = parseIBFlexXML(multiAccountFlex, context: context, statementDestinations: ["TEST-A": destinations["TEST-A"]!])
    try require([reused, partial].allSatisfy { !$0.errors.isEmpty && $0.transactions.isEmpty }, "IB Flex never guesses or shares destination accounts")
    let invalidSecond = parseIBFlexXML(multiAccountFlex.replacingOccurrences(of: "amount=\"200\"", with: "amount=\"invalid\""), context: context, statementDestinations: destinations)
    try require(!invalidSecond.errors.isEmpty && invalidSecond.transactions.isEmpty, "An invalid second statement blocks all mapped Flex bookings")
    let independentTax = multiAccountFlex
        .replacingOccurrences(of: "amount=\"100\" type=\"Deposits &amp; Withdrawals\"", with: "amount=\"100\" type=\"Dividends\" symbol=\"TEST\" isin=\"US0378331005\"")
        .replacingOccurrences(of: "amount=\"200\" type=\"Deposits &amp; Withdrawals\"", with: "amount=\"-25\" type=\"Withholding Tax\" symbol=\"TEST\" isin=\"US0378331005\"")
    let separate = parseIBFlexXML(independentTax, context: context, statementDestinations: destinations)
    try require(separate.errors.isEmpty && separate.transactions.map(\.type) == ["DIVIDENDS", "TAXES"]
        && separate.transactions.map(\.amount) == ["100", "25"] && separate.securities.count == 1, "Tax and dividend matching stays within each statement")
    let conflictingAccountInfo = parseIBFlexXML(accountA.replacingOccurrences(of: #"AccountInformation accountId="A""#, with: #"AccountInformation accountId="B""#), context: context)
    try require(!conflictingAccountInfo.errors.isEmpty && conflictingAccountInfo.transactions.isEmpty, "Conflicting IB account information blocks all bookings")
    let singleStatement = parseIBFlexXML(accountA, context: context)
    try require(singleStatement.errors.isEmpty && singleStatement.transactions.count == 1 && singleStatement.transactions[0].ownerId == "a", "A single IB header account can supply identity for a row without accountId")
    let negativeAction = parseIBFlexXML("<FlexStatement><CorporateAction assetCategory=\"STK\" quantity=\"-1\" proceeds=\"-10\" currency=\"EUR\" reportDate=\"20250101\" symbol=\"X\"/></FlexStatement>", context: context)
    try require(!negativeAction.errors.isEmpty && negativeAction.transactions.isEmpty, "Negative corporate proceeds need explicit semantics")
    let invalidSalesTax = parseIBFlexXML("<FlexStatement><SalesTax salesTax=\"bad\" currency=\"EUR\" date=\"20250101\"/></FlexStatement>", context: context)
    try require(!invalidSalesTax.errors.isEmpty && invalidSalesTax.transactions.isEmpty, "Invalid sales tax cannot silently disappear")
    let fxText = try String(contentsOf: ReferenceCase(id: "flex/synthetic-flex-fx").file("input/synthetic-flex-fx"), encoding: .utf8)
    let missingFXAccount = parseIBFlexXML(fxText, context: context)
    try require(!missingFXAccount.errors.isEmpty && missingFXAccount.transactions.isEmpty, "FX import requires explicit second-currency account")
    let wrongFXAccount = parseIBFlexXML(fxText, context: ImportContext(accountId: "a", accountCurrency: "EUR", currencyAccountIds: ["USD": "a"]))
    try require(!wrongFXAccount.errors.isEmpty && wrongFXAccount.transactions.isEmpty, "FX currencies cannot share one account")
    let mappedFX = parseIBFlexXML(fxText, context: ImportContext(accountId: "a", accountCurrency: "EUR", currencyAccountIds: ["USD": "usd"]))
    try require(mappedFX.errors.isEmpty && mappedFX.transactions.count == 7 && mappedFX.transactions.allSatisfy { $0.ownerId == ($0.currency == "EUR" ? "a" : "usd") }, "FX transfer and separate charges use explicit currency accounts")
    let pairs = Dictionary(grouping: mappedFX.transactions.filter { $0.crossEntryId != nil }, by: { $0.crossEntryId! })
    try require(pairs.count == 2 && pairs.values.allSatisfy { $0.count == 2 && Set($0.map(\.type)) == ["TRANSFER_IN", "TRANSFER_OUT"] }, "FX transfers form balanced cross-entry pairs")
    var fxDocument = PortfolioDocument()
    fxDocument.accounts = [Account(id: "a", name: "EUR", currency: "EUR"), Account(id: "usd", name: "USD", currency: "USD")]
    fxDocument.transactions = mappedFX.transactions
    let fxXML = try exportPortfolioXML(fxDocument), fxReload = try parsePortfolioXML(fxXML)
    try require(fxReload.transactions.count == 7 && fxReload.transactions.filter { $0.crossEntryId != nil }.count == 4 && fxReload.transactions.filter { $0.type == "TRANSFER_OUT" }.allSatisfy { $0.units.count == 1 }, "Imported FX cross-entry units survive XML exchange")
    fxDocument.exchangeRates = [ExchangeRate(date: "2025-01-01", baseCurrency: "EUR", currency: "USD", rate: "1.1")]
    let fxBalances = try calculateOverview(fxDocument, options: OverviewOptions(date: "2025-01-03")).balances
    let exportedOracle = try JSONSerialization.jsonObject(with: Data(contentsOf: ReferenceCase(id: "transfers/ibflex-transfer-export").file("oracle/ibflex-transfer-export"))) as! [String: Any]
    try require((exportedOracle["balances"] as! [[String: String]]).allSatisfy { expected in fxBalances.contains { $0.accountId == expected["accountId"] && Decimal(string: $0.balance)! * 100 == Decimal(string: expected["balance"]!)! } }, "Native imported FX balances match reloaded original PP XML")
    try fxXML.write(to: root.appendingPathComponent(".local/oracle/native-flex-fx.xml"), atomically: true, encoding: .utf8)
    let prices = parsePriceCSV("Datum;Kurs\n02.01.2025;1.234,56789123\n01.01.2025;0\n02.01.2025;1.234,56789123")
    try require(prices.errors.isEmpty && prices.prices.map(\.value) == ["0", "1234.56789123"] && prices.warnings.count == 1, "Native price CSV precision, sorting and duplicates")
    try require(parsePriceCSV(exportPriceCSV(prices.prices)).prices == prices.prices, "Price CSV roundtrip")
    try require(!parsePriceCSV("Datum;Kurs\n2025-02-30;1\n2025-02-01;-1\n2025-03-01;1.000000001").errors.isEmpty, "Invalid price date/sign/precision rejected")
    try require(!parsePriceCSV("Datum;Kurs\n2025-01-01;1\n2025-01-01;2").errors.isEmpty, "Conflicting duplicate price blocks import")
    let mapped = parsePriceCSV("Date,Close\n2025-01-01,\"1,234.50\"", mapping: PriceCSVMapping(dateColumn: "Date", closeColumn: "Close", decimalSeparator: "."))
    try require(mapped.errors.isEmpty && mapped.prices.first?.value == "1234.5", "Mapped English price CSV")
    var count = 37
    for bank in ["traderepublic", "scalablecapital", "baaderbank", "ingdiba", "dkb", "comdirect", "consorsbank", "sbroker", "commerzbank", "postbank", "fintechgroupbank", "ibflex"] {
        let oracle = try JSONSerialization.jsonObject(with: Data(contentsOf: ReferenceCase.resolve("reference/\(bank).pp-0.90.0.json"))) as! [String: Any]
        for item in oracle["cases"] as! [[String: Any]] {
            let expected = item["transactions"] as! [[String: Any]]
            let fixtureContext = ImportContext(accountId: "a", portfolioId: "p", baseCurrency: "EUR", accountCurrency: expected.first?["currency"] as? String, currencyAccountIds: ["EUR": "a", "USD": "usd"])
            let file = item["file"] as! String, input = String(decoding: try Data(contentsOf: ReferenceCase.resolve("reference/importers/" + file)), as: UTF8.self), result = bank == "ibflex" ? parseIBFlexXML(input, context: fixtureContext) : parsePDFText(input, context: fixtureContext)
            try require(result.errors.isEmpty, "Native PDF \(file): \(result.errors)")
            let actual = result.transactions.filter { $0.ownerType == "portfolio" || $0.crossEntryId == nil || $0.type.hasPrefix("TRANSFER_") }
            try require(actual.count == expected.count, "Native PDF transaction count \(file)")
            func decimal(_ s: String) -> Decimal { Decimal(string: s, locale: Locale(identifier: "en_US_POSIX"))! }
            for (tx, ref) in zip(actual, expected) {
                try require(tx.type == ref["type"] as? String && tx.currency == ref["currency"] as? String, "Native PDF type/currency \(file)")
                let expectedDate = ref["date"] as! String
                try require(tx.date == (expectedDate.count == 16 ? expectedDate + ":00" : expectedDate), "Native PDF date \(file)")
                try require(decimal(tx.amount) * 100 == decimal(ref["amount"] as! String), "Native PDF amount \(file)")
                try require(decimal(tx.shares) * 100000000 == decimal(ref["shares"] as! String), "Native PDF shares \(file)")
                for (type, field) in [("FEE", "fees"), ("TAX", "taxes")] { try require(tx.units.filter { $0.type == type }.reduce(Decimal.zero) { $0 + decimal($1.amount) } * 100 == decimal(ref[field] as! String), "Native PDF \(field) \(file)") }
                let sec = result.securities.first { $0.id == tx.securityId }; try require(sec?.isin == ref["isin"] as? String && sec?.currency == ref["securityCurrency"] as? String, "Native PDF security \(file)")
                if let wkn = ref["wkn"] as? String, ref["isin"] as? String == nil { try require(sec?.wkn == wkn, "WKN-only identity matches original PP") }
                if let units = ref["units"] as? [[String: Any]] { try require(canonicalImportUnits(originalScaleImportUnits(tx)) == canonicalImportUnits(units), "Native original unit fields \(file)") }
                if let gross = ref["grossValue"] as? String {
                    guard let unit = tx.units.first(where: { $0.type == "GROSS_VALUE" }) else { throw CheckFailure(description: "Missing native FX unit") }
                    try require(decimal(unit.amount) * 100 == decimal(gross) && decimal(unit.forexAmount!) * 100 == decimal(ref["forexGrossValue"] as! String) && decimal(unit.exchangeRate!) == decimal(ref["exchangeRate"] as! String) && unit.forexCurrency == ref["forexCurrency"] as? String, "Native PDF FX unit \(file)")
                }
            }
            count += 1
        }
    }
    let interestSource = try String(contentsOf: ReferenceCase(id: "pdf/traderepublic-complete").file("input/fixtures/Zinsabrechnung03"), encoding: .utf8)
    let wrongInterest = parsePDFText(interestSource.replacingOccurrences(of: "112,40", with: "112,41"), context: context)
    try require(!wrongInterest.errors.isEmpty, "Interest net amount cannot bypass basis/tax reconciliation")
    let multipleInterest = try String(contentsOf: ReferenceCase(id: "pdf/traderepublic-complete").file("input/fixtures/Zinsabrechnung08"), encoding: .utf8)
    let wrongSettlement = parsePDFText(multipleInterest.replacingOccurrences(of: "99,46", with: "99,47"), context: context)
    try require(!wrongSettlement.errors.isEmpty, "Separate interest sections must sum to bank settlement")
    let subscription = try String(contentsOf: ReferenceCase(id: "pdf/baaderbank").file("input/baaderbank-Kauf10"), encoding: .utf8)
    try require(!parsePDFText(subscription.replacingOccurrences(of: "EUR 22,00 p.STK", with: "EUR 23,00 p.STK"), context: context).errors.isEmpty, "Subscription cash and per-share subscription price must reconcile")
    count += 3
    for file in ["traderepublic-Dividende19.txt", "traderepublic-Verkauf11.txt"] {
        let input = try String(contentsOf: ReferenceCase.resolve("reference/import-rejections/" + file), encoding: .utf8)
        try require(!parsePDFText(input, context: context).errors.isEmpty, "Contradictory or original-rejected correction remains blocked: \(file)")
    }
    count += 2
    let sparkasse = try String(contentsOf: ReferenceCase(id: "pdf/sbroker").file("input/sbroker-Kauf08"), encoding: .utf8)
    try require(!parsePDFText(sparkasse.replacingOccurrences(of: "298,12", with: "298,13"), context: context).errors.isEmpty, "Sparkassen settlement mismatch prevents import")
    try require(!parsePDFText(sparkasse.replacingOccurrences(of: "Stadtsparkasse München", with: "Unbekanntes Institut"), context: context).errors.isEmpty, "Sparkassen layout alone does not identify an issuer")
    count += 2
    let unknown = parsePDFText("Unbekannte Bank", context: context); try require(!unknown.errors.isEmpty && unknown.transactions.isEmpty, "Unknown native PDF fails closed")
    return count + 1
}

struct NativeImportCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.nativeimport"
  static func run() async throws -> Int { try runNativeImportChecks() }
}
