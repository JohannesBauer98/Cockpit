import Foundation
import PortfolioCore
import PortfolioIO

func runTradeRepublicChecks() throws -> Int {
    let root = ProcessInfo.processInfo.environment["TR_REFERENCE_ROOT"].map { URL(fileURLWithPath:$0) } ?? CheckPaths.repository.appendingPathComponent("reference/traderepublic-complete")
    let oracle = try JSONSerialization.jsonObject(with: Data(contentsOf: root.appendingPathComponent("original.pp-0.90.0.json"))) as! [String: Any]
    let cases = oracle["cases"] as! [[String: Any]]
    let support = try JSONSerialization.jsonObject(with:Data(contentsOf:root.appendingPathComponent("baseline-support.json"))) as! [String:Any]
    let protected = Set(support["expectedProtectedOrUnsupported"] as! [String])
    let accepted = Set(support["expectedAccepted"] as! [String])
    let previouslyAccepted = Set(support["previouslyAccepted"] as! [String])
    let skippedOnly = Set(support["expectedSkippedOnly"] as! [String])
    let files = Set(cases.map{$0["file"] as! String})
    try require(cases.count == 248 && files.count == 248 && protected.isDisjoint(with: accepted) && files == accepted.union(protected)
                && previouslyAccepted.count == 119 && previouslyAccepted.isSubset(of: accepted.subtracting(skippedOnly))
                && accepted.count == 193 && skippedOnly.count == 5 && skippedOnly.isSubset(of: accepted),
                "Complete pinned Trade Republic inventory and prior successes")
    func input(_ name: String) throws -> String { String(decoding: try Data(contentsOf: root.appendingPathComponent("fixtures/" + name)), as: UTF8.self) }
    func value(_ s: String, _ scale: Decimal = 1) -> String { NSDecimalNumber(decimal: Decimal(string: s)! * scale).stringValue }
    func datetime(_ s: String?) -> String? { s.map { $0.count == 16 ? $0 + ":00" : $0 } }
    func units(_ rows: [[String: Any]]) -> [[String]] { rows.map { row in ["type","currency","amount","forexCurrency","forexAmount","exchangeRate"].map { key in let raw = row[key] as? String ?? ""; return key == "exchangeRate" && !raw.isEmpty ? value(raw) : raw } } }
    func trOriginalUnits(_ tx: Transaction) -> [[String: Any]] { tx.units.map { u in
        var row: [String: Any] = ["type": u.type, "currency": u.currency, "amount": value(u.amount,100)]
        if let x=u.forexCurrency { row["forexCurrency"]=x }; if let x=u.forexAmount { row["forexAmount"]=value(x,100) }; if let x=u.exchangeRate { row["exchangeRate"]=x }; return row
    } }
    func pairMembers(_ txs: [Transaction]) -> Set<Set<String>> {
        Set(Dictionary(grouping: txs.filter { $0.crossEntryId != nil }, by: { $0.crossEntryId! }).values.map { Set($0.map(\.id)) })
    }
    let context = ImportContext(accountId: "a", portfolioId: "p")
    var count = 0
    for c in cases {
        let name = c["file"] as! String, result = try parsePDFText(input(name), context: context)
        if protected.contains(name) {
            try require(!result.errors.isEmpty && result.transactions.isEmpty && result.securities.isEmpty
                        && result.warnings.isEmpty && (result.skippedItems ?? []).isEmpty,
                        "Trade Republic protected document \(name)"); count += 1; continue
        }
        let original = c["transactions"] as! [[String: Any]], originalSkips = c["skippedItems"] as! [[String: Any]]
        let txs = result.transactions.filter { $0.ownerType != "account" || $0.crossEntryId == nil }
        try require(result.errors.isEmpty && (c["errors"] as! [String]).isEmpty && original.allSatisfy { !($0["failure"] is String) }
                    && txs.count == original.count && (result.skippedItems ?? []).count == originalSkips.count
                    && txs.isEmpty == skippedOnly.contains(name), "Trade Republic counts/errors \(name): \(result.errors), \(txs.count)/\(original.count), skips\((result.skippedItems ?? []).count)/\(originalSkips.count)")
        for (tx,ref) in zip(txs,original) {
            try require(tx.type == ref["type"] as? String && tx.date == datetime(ref["date"] as? String) && tx.currency == ref["currency"] as? String && value(tx.amount,100) == ref["amount"] as? String && value(tx.shares,100000000) == ref["shares"] as? String, "Trade Republic exact original financial fields \(name)")
            try require(tx.note == ((ref["note"] as? String).flatMap { $0.isEmpty ? nil : $0 }) && tx.exDate == datetime(ref["exDate"] as? String) && units(trOriginalUnits(tx)) == units(ref["units"] as! [[String: Any]]), "Trade Republic exact ordered units/note/ex-date \(name)")
            let security = result.securities.first { $0.id == tx.securityId }
            try require(security?.isin == ref["isin"] as? String && security?.wkn == ref["wkn"] as? String
                        && security?.currency == ref["securityCurrency"] as? String
                        && security?.name == (ref["securityName"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                        && security?.ticker == ref["securityTicker"] as? String, "Trade Republic original security fields \(name)")
            if let pair = tx.crossEntryId {
                let cash = result.transactions.filter { $0.crossEntryId == pair && $0.ownerType == "account" }
                try require(cash.count == 1 && cash[0].amount == tx.amount && cash[0].currency == tx.currency && cash[0].date == tx.date
                            && cash[0].shares == "0" && cash[0].units.isEmpty && cash[0].securityId == tx.securityId
                            && cash[0].note == tx.note && cash[0].type == tx.type && cash[0].ownerId == context.accountId
                            && tx.ownerType == "portfolio" && tx.ownerId == context.portfolioId, "Trade Republic cash pair invariant \(name)")
            } else {
                try require(!["BUY", "SELL"].contains(tx.type) && tx.ownerType == "account" && tx.ownerId == context.accountId, "Trade Republic account movement invariant \(name)")
            }
        }
        for (skip,ref) in zip(result.skippedItems ?? [], originalSkips) {
            try require(skip.date == datetime(ref["date"] as? String) && value(skip.amount,100) == ref["amount"] as? String && value(skip.shares,100000000) == ref["shares"] as? String && skip.currency == ref["currency"] as? String && skip.isin == ref["isin"] as? String && skip.reason == ref["reason"] as? String && !result.warnings.isEmpty, "Trade Republic visible original skip fields \(name)")
        }
        var document = PortfolioDocument(); document.accounts = [Account(id: "a", name: "Test", currency: original.first?["currency"] as? String ?? "EUR")]; document.portfolios = [Portfolio(id: "p", name: "Test", referenceAccountId: "a")]; document.securities = result.securities; document.transactions = result.transactions
        let reread: PortfolioDocument
        do { reread = try parsePortfolioXML(exportPortfolioXML(document)) }
        catch { throw CheckFailure(description: "Trade Republic XML-Rundlauf \(name): \(error)") }
        try require(reread.transactions.count == result.transactions.count
                    && pairMembers(reread.transactions) == pairMembers(result.transactions)
                    && zip(reread.transactions.sorted { $0.id < $1.id }, result.transactions.sorted { $0.id < $1.id }).allSatisfy {
                        $0.id == $1.id && $0.ownerType == $1.ownerType && $0.ownerId == $1.ownerId && $0.type == $1.type && $0.date == $1.date
                        && $0.currency == $1.currency && value($0.amount) == value($1.amount) && value($0.shares) == value($1.shares)
                        && $0.securityId == $1.securityId
                        && $0.note == $1.note && $0.exDate == $1.exDate && units(trOriginalUnits($0)) == units(trOriginalUnits($1))
                    }, "Trade Republic XML booking/metadata/unit roundtrip \(name)")
        try require(reread.securities.count == result.securities.count
                    && zip(reread.securities.sorted { $0.id < $1.id }, result.securities.sorted { $0.id < $1.id }).allSatisfy {
                        $0.id == $1.id && $0.name == $1.name.trimmingCharacters(in: .whitespacesAndNewlines)
                        && $0.isin == $1.isin && $0.wkn == $1.wkn && $0.ticker == $1.ticker && $0.currency == $1.currency
                    }, "Trade Republic XML security identity roundtrip \(name)")
        count += 1
    }
    func reject(_ text:String,_ label:String,_ contextOverride:ImportContext?=nil)throws {
        let p=parsePDFText(text,context:contextOverride ?? context)
        try require(!p.errors.isEmpty && p.transactions.isEmpty && p.securities.isEmpty && (p.skippedItems ?? []).isEmpty,"Trade Republic atomic failure: "+label);count+=1
    }
    func change(_ text:String,_ before:String,_ after:String)throws->String{try require(text.contains(before),"TR mutation exists: "+before);return text.replacingOccurrences(of:before,with:after)}
    let english=try input("Dividend02.txt"),buy=try input("Kauf01.txt"),interest=try input("Zinsabrechnung08.txt"),advance=try input("Vorabpauschale03.txt")
    let corrections = [
        ("DividendeStorno01.txt", "Stornobeleg erkannt."),
        ("DividendeStorno02.txt", "Stornobeleg erkannt."),
        ("DividendeStorno03.txt", "Stornobeleg erkannt."),
        ("StornoSteuerkorrektur01.txt", "Stornobeleg erkannt."),
        ("Dividende32.txt", "Reklassifizierung erkannt."),
        ("Verkauf11.txt", "Belegkorrektur erkannt."),
        ("Zinsabrechnung11.txt", "Korrigierte Zinsabrechnung erkannt."),
    ]
    for (file, reason) in corrections {
        let preview = try parsePDFText(input(file), context: context)
        try require(preview.errors.count == 1 && preview.errors[0].contains(reason)
                    && preview.errors[0].contains("ursprünglichen Buchung")
                    && preview.errors[0].contains("Originalabrechnung")
                    && preview.errors[0].contains("keine automatische Korrektur"),
                    "Trade Republic correction names cause and review path \(file)"); count += 1
    }
    let conflicts = [
        ("Dividende12.txt", "in EUR ab, die Kontobuchung nennt GBP", "tatsächlichen Zahlungseingang"),
        ("Dividende19.txt", "Belastung und Erstattung", "gesonderte Steuerabrechnung"),
        ("Dividende25.txt", "Belastung und Erstattung", "gesonderte Steuerabrechnung"),
        ("AccountStatementSummary01.txt", "Der Saldo steigt", "Prüfe die Buchungsrichtung"),
        ("AccountStatementSummary02.txt", "enthält Zinsen", "separate Zinsabrechnung"),
        ("Vorabpauschale02.txt", "keine eindeutige Kontobelastung", "Prüfe im Kontoauszug"),
    ]
    for (file, reason, action) in conflicts {
        let preview = try parsePDFText(input(file), context: context)
        try require(preview.errors.count == 1 && preview.errors[0].contains(reason)
                    && preview.errors[0].contains(action), "Trade Republic explains rejection \(file)"); count += 1
    }
    let reviewBatch = try parsePDFBatch([
        PDFImportInput(id: "original", filename: "Anlage.pdf", text: buy),
        PDFImportInput(id: "correction", filename: "Korrektur.pdf", text: input("DividendeStorno02.txt")),
        PDFImportInput(id: "conflict", filename: "Auszug.pdf", text: input("AccountStatementSummary01.txt")),
    ], context: context)
    let reviewBlocked = assembleImportBatch(reviewBatch, including: ["original", "correction", "conflict"])
    let reviewValid = assembleImportBatch(reviewBatch, including: ["original"])
    try require(reviewBlocked.preview.errors.count == 2
                && reviewBlocked.preview.errors.contains { $0.hasPrefix("Korrektur.pdf: Trade Republic: Stornobeleg") }
                && reviewBlocked.preview.errors.contains { $0.hasPrefix("Auszug.pdf: Trade Republic: Der Saldo steigt") }
                && reviewValid.preview.errors.isEmpty && reviewValid.preview.transactions.count == 2
                && reviewValid.preview.securities.count == 1,
                "Trade Republic batch surfaces distinct file messages, allows other files after exclusion"); count += 1
    try reject(change(english,"Withholding Tax for US issuer","Unknown withholding tax"),"unknown withholding cannot disappear into gross correction")
    try reject(change(english,"Withholding Tax for US issuer -0.13 USD","Withholding Tax for US issuer -0.13 USD\nWithholding Tax for US issuer -0.13 USD"),"duplicate withholding")
    try reject(change(english,"Withholding Tax for US issuer -0.13 USD","Withholding Tax for US issuer -0.13 CHF"),"third withholding currency")
    try reject(change(english,"1.0855","0.0000"),"zero FX")
    try reject(english,"foreign account target",ImportContext(accountId:"a",portfolioId:"p",accountCurrency:"USD"))
    try reject(english,"existing mismatched security currency",ImportContext(accountId:"a",portfolioId:"p",existingSecurities:[Security(id:"s",name:"Existing",currency:"CHF",isin:"US6092071058")]))
    try reject(change(english,"TRADE REPUBLIC BANK GMBH","UNBEKANNTE BANK AG"),"counterparty/footer does not identify sender")
    try reject(change(buy,"Fremdkostenzuschlag","Unbekanntes Entgelt"),"unknown trade fee")
    try reject(buy,"missing portfolio rolls back new security",ImportContext(accountId:"a"))
    try reject(buy,"missing account rolls back new security",ImportContext(accountId:"",portfolioId:"p"))
    try reject(change(interest,"99,46","99,47"),"failure after several interest rows clears entire preview")
    try reject(change(advance,"-11.35","-11.36"),"advance tax component mismatch")
    try reject(change(advance,"-11,97 EUR","11,97 EUR"),"advance positive credit is not tax charge")
    try reject(change(advance,"24.01.2025 -11,97","31.02.2025 -11,97"),"invalid advance booking date")
    try reject(change(advance,"Solidaritätszuschlag -0.62 EUR","Unbekannte Steuer -0.62 EUR"),"unmapped advance component")
    try reject(advance+"\nDE01123456789 24.01.2025 -11,97 EUR\n","duplicate advance booking")
    try reject(change(advance,"Kapitalertragssteuer -11.35 EUR","Kapitalertragssteuer -11.35 USD"),"advance foreign tax component")
    try reject(advance+"\nISIN: US0378331005\n","advance second security identifier")
    let parsed=parsePDFText(english,context:context)
    try require(parsed.errors.isEmpty && parsed.transactions[0].units.map(\.type)==["GROSS_VALUE","TAX"] && parsed.transactions[0].units[0].forexAmount=="0.85" && parsed.transactions[0].units[1].forexAmount=="0.13" && parsed.transactions[0].exDate=="2024-06-28T00:00:00" && parsed.securities[0].name=="Mondelez","English dividend keeps source tax/gross/metadata");count+=1
    let zero=parsePDFText(try input("Zinsabrechnung01.txt"),context:context)
    try require(zero.errors.isEmpty && zero.transactions[0].units.count==2 && zero.transactions[0].units.allSatisfy{$0.type=="TAX" && $0.amount=="0"},"Original explicit zero tax units retained");count+=1
    let batch=parsePDFBatch([PDFImportInput(id:"good",filename:"dividend.pdf",text:english),PDFImportInput(id:"tax",filename:"advance.pdf",text:advance),PDFImportInput(id:"bad",filename:"bad.pdf",text:try change(english,"Withholding Tax for US issuer","Unknown withholding tax"))],context:context)
    let included=assembleImportBatch(batch,including:["good","tax","bad"]),excluded=assembleImportBatch(batch,including:["good","tax"])
    try require(!included.preview.errors.isEmpty && excluded.preview.errors.isEmpty && excluded.preview.transactions.count==2,"TR failed selected file blocks batch, explicit exclusion rebuilds");count+=1
    try require(excluded.transactionSourceFileIds.values.allSatisfy{$0.count==1} && Set(excluded.transactionSourceFileIds.values.flatMap{$0})==Set(["good","tax"]),"TR exact selected source provenance");count+=1
    let crypto = try input("CryptoKauf01.txt"), sale = try input("CryptoVerkauf01.txt"), statement = try input("Kontoauszug41.txt")
    let extendedCorrection = try change(crypto, "ABRECHNUNG CRYPTOGESCHÄFT", "ABRECHNUNG CRYPTOGESCHÄFT\nKorrektur des Belegs a1-b2")
    try reject(extendedCorrection, "correction marker in an extended layout blocks before booking")
    try require(parsePDFText(extendedCorrection, context: context).errors.first?.contains("Belegkorrektur erkannt") == true,
                "Trade Republic uses the same correction advice in extended layouts"); count += 1
    let foreign = try input("Achat02.txt"), corporate = try input("Fusion02.txt"), advisory = try input("ExAnte01.txt")
    let transfer = try input("Ueberweisungsdetails02.txt")
    try reject(change(crypto, "um 12:32 Uhr", "um 12:xx Uhr"), "crypto execution must not silently drop a damaged time")
    try reject(change(crypto, "Fremdkostenzuschlag", "Neue Gebühr"), "unknown crypto costs clear security and trades")
    try reject(crypto, "stock with same ticker is not a crypto", ImportContext(accountId: "a", portfolioId: "p",
                   existingSecurities: [Security(id: "stock", name: "Stock", currency: "EUR", isin: "US0378331005", ticker: "ETH")]))
    try reject(crypto, "duplicate active crypto ticker is ambiguous", ImportContext(accountId: "a", portfolioId: "p",
                   existingSecurities: [Security(id: "s1", name: "Crypto1", currency: "EUR", ticker: "ETH"),
                                        Security(id: "s2", name: "Crypto2", currency: "EUR", ticker: "ETH")]))
    try reject(change(foreign, "-157,18 EUR\nApple", "-157,19 EUR\nApple"), "international printed net must equal cash")
    try reject(change(statement, "Feb. SEPA-Lastschrift 10,00 €", "Feb. Unbekannter Abgang 10,00 €"), "unrecognized later statement row clears earlier row")
    try reject(change(try input("Kontoauszug33.txt"), "42,89 € 3.762,94 €", "42,89 € 3.848,72 €"), "FX card settlement must agree with debit direction")
    try reject(change(transfer, "0,00 € Ausgeführt", "1,00 € Ausgeführt"), "unallocated transfer fee is blocked")
    try reject(change(corporate, "1.126900 USD/EUR", "1.000000 USD/EUR"), "cash merger cannot fabricate forex gross")
    try reject(advisory + "\nWERTPAPIERABRECHNUNG\n", "advisory must not mask another settlement")
    let cryptoBatch = parsePDFBatch([PDFImportInput(id: "first", filename: "purchase.pdf", text: crypto),
                                     PDFImportInput(id: "second", filename: "sale.pdf", text: sale),
                                     PDFImportInput(id: "advice", filename: "costs.pdf", text: advisory)], context: context)
    let selection = assembleImportBatch(cryptoBatch, including: ["second", "advice"])
    try require(selection.preview.errors.isEmpty && selection.preview.transactions.count == 2
                && selection.preview.securities.count == 1 && selection.preview.securities[0].ticker == "ETH"
                && selection.preview.transactions.allSatisfy { $0.securityId == selection.preview.securities[0].id }
                && selection.preview.skippedItems?.first?.sourceFileId == "advice"
                && selection.preview.skippedItems?.first?.sourceFilename == "costs.pdf"
                && selection.transactionSourceFileIds.values.allSatisfy { $0 == ["second"] },
                "TR cryptocurrency identity survives cache reuse and advisory has its own provenance"); count += 1
    return count
}

struct TradeRepublicCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.traderepublic"
  static func run() async throws -> Int { try runTradeRepublicChecks() }
}
