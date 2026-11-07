import Foundation
import PortfolioCore
import PortfolioIO

func runFinTechChecks() throws -> Int {
    let root = CheckPaths.repository
    let context = ImportContext(accountId: "a", portfolioId: "p", accountCurrency: "EUR")
    func input(_ name: String) throws -> String {
        try String(contentsOf: root.appendingPathComponent("reference/importers/fintechgroupbank-" + name + ".txt"), encoding: .utf8).components(separatedBy: .newlines).map { $0.replacingOccurrences(of: "[ \\t]+$", with: "", options: .regularExpression).replacingOccurrences(of: "[ \\t]+", with: " ", options: .regularExpression) }.joined(separator: "\n")
    }
    var count = 0
    func rejects(_ text: String, _ reason: String, ctx: ImportContext? = nil) throws {
        let p = parsePDFText(text, context: ctx ?? context)
        try require(!p.errors.isEmpty && p.transactions.isEmpty && p.securities.isEmpty, reason); count += 1
    }
    func changed(_ text: String, _ before: String, _ after: String) throws -> String {
        try require(text.contains(before), "FinTech mutation must change fixture: " + before)
        return text.replacingOccurrences(of: before, with: after)
    }
    let buy = try input("FlatExKauf01"), sell = try input("FlatExVerkauf01"), income = try input("FlatExDividende01")
    try rejects(changed(buy, "flatex Bank AG", "Unbekanntes Institut"), "No Flatex adapter from shared layout alone")
    try rejects(changed(buy, "flatex Bank AG", "DEGIRO B.V."), "DEGIRO is not FinTechGroupBank by shared document wording")
    try rejects(changed(buy, "760,09", "760,10"), "Flatex gross/net must reconcile")
    try rejects(changed(buy, "-760,09", "760,09"), "Buy credit is not an ordinary purchase")
    try rejects(changed(sell, "9.529,81", "-9.529,81"), "Negative-net sale needs own fees rule")
    try rejects(changed(buy, "Provision : 5,90 EUR", "Unbekannte Kosten : 5,90 EUR"), "Unknown top-level fee rejects")
    try rejects(changed(buy, "Eigene Spesen : 0,00 EUR", "Unbekannte Kosten : 0,00 EUR"), "Unknown zero fee cannot silently alter original unit structure")
    try rejects(changed(buy, "25,920000 EUR", "25,920000 USD"), "Foreign price requires proven FX semantics")
    try rejects(changed(buy, "1,000000", "1,100000"), "Declared FX incompatible with bounded EUR scope")
    try rejects(changed(buy, "29 St.", "29 EUR"), "Bond nominal cannot be read as stock shares")
    try rejects(changed(buy, "**Einbeh. Steuer: 0,00 EUR", "**Einbeh. Steuer: -1,00 EUR"), "Negative tax requires separate refund rule")
    try rejects(changed(buy, "Provision : 5,90 EUR", "Provision : 5,90 USD"), "Foreign fee rejected even if net fits")
    try rejects(buy + "\nNr.123/1 Kauf Zweite Aktie (US0378331005/865985)\nWertpapierabrechnung Kauf\n", "Second trade rejects atomic single-document import")
    try rejects(changed(buy, "Wertpapierabrechnung Kauf Fonds/Zertifikate", "Storno Wertpapierabrechnung Kauf Fonds/Zertifikate"), "Cancellation remains protected")
    try rejects(changed(buy, "Wertpapierabrechnung Kauf Fonds/Zertifikate", "Sammelabrechnung (Wertpapierkauf/-verkauf)"), "Summary statements are not enabled through single-layout similarity")
    try rejects(changed(income, "Endbetrag : 36,07 EUR", "Endbetrag : -36,07 EUR"), "Negative income stays protected")
    try rejects(changed(income, "ausschüttender/teilthesaurierender", "thesaurierender transparenter"), "Accumulation tax has separate semantics")
    try rejects(changed(income, "Bruttoausschüttung : 36,07 EUR", "Bruttoausschüttung : 36,08 EUR"), "Dividend gross/net must reconcile")
    try rejects(changed(income, "Valuta : 10.04.2019", "Valuta : 30.02.2019"), "Invalid dividend date rejects")
    try rejects(buy, "Account currency must match", ctx: ImportContext(accountId: "usd", portfolioId: "p", accountCurrency: "USD"))
    let priorSecurity = Security(id: "old", name: "Existing", currency: "USD", isin: "IE00BKM4GZ66")
    try rejects(buy, "Existing security currency needs explicit original FX evidence", ctx: ImportContext(accountId: "a", portfolioId: "p", existingSecurities: [priorSecurity], accountCurrency: "EUR"))
    let pair = parsePDFText(buy, context: context).transactions
    try require(pair.count == 2 && pair[0].crossEntryId != nil && pair[0].crossEntryId == pair[1].crossEntryId && pair[1].shares == "0" && pair[1].units.isEmpty, "FinTech buy pair cash side has no duplicate units/shares"); count += 1
    try require(pair[0].units.map(\.amount) == ["0", "5.9", "0", "2.51"], "Explicit original zero TAX and FEE units are retained"); count += 1
    let dividend = parsePDFText(income, context: context).transactions.first
    try require(dividend?.date == "2019-04-10T00:00:00" && dividend?.exDate == "2019-03-28T00:00:00", "FinTech exDate is separate from cash date"); count += 1
    let fxIncome = try input("FinTechDividende04"), fxFee = try input("FlatExDegiroDividende03"), fxSell = try input("FlatExDegiroVerkauf01")
    try rejects(changed(fxIncome, "Devisenkurs : 1,180800", "Devisenkurs : 0,000000"), "FX zero rate rejects atomically")
    try rejects(changed(fxIncome, "Devisenkurs : 1,180800", "Devisenkurs : -1,180800"), "FX negative rate cannot disappear")
    try rejects(changed(fxIncome, "Devisenkurs : 1,180800", "Unbekannter Kurs : 1,180800"), "FX missing explicit rate rejects")
    try rejects(changed(fxIncome, "Devisenkurs : 1,180800", "Devisenkurs : ungültig"), "Malformed FX quote rejects")
    try rejects(changed(fxIncome, "Devisenkurs : 1,180800", "Devisenkurs : 1,180800\nDevisenkurs : 1,180800"), "Duplicate FX quotes reject even when equal")
    try rejects(changed(fxIncome, "1,180800", "0,8468834688"), "Inverted quoted rate cannot silently change EUR cash")
    try rejects(changed(fxIncome, "26,25 USD", "26,25 GBP"), "Third gross currency rejects")
    try rejects(changed(fxIncome, "7,88 USD", "7,88 GBP"), "Third tax currency rejects")
    try rejects(changed(fxIncome, "7,88 USD", "-7,88 USD"), "Foreign tax refund remains separate")
    try rejects(changed(fxIncome, "14,45 EUR", "14,46 EUR"), "FX cent inconsistency is not auto-corrected")
    try rejects(changed(fxIncome, "14,45 EUR", "-14,45 EUR"), "Negative foreign income remains protected")
    try rejects(changed(fxFee, "Gesamtgebühr : 0,10 USD", "Gesamtgebühr : 0,10 GBP"), "Third fee currency rejects")
    try rejects(changed(fxFee, "Gesamtgebühr : 0,10 USD", "Unbekannte Gebühr : 0,10 USD"), "Foreign fee cannot be silently dropped")
    try rejects(changed(fxIncome, "1,180800", "1,18080000001"), "Excess quote precision is not rounded silently")
    try rejects(changed(fxIncome, "1,180800", "0,0000000001"), "Bounded tiny FX rate rejects")
    try rejects(changed(fxIncome, "26,25 USD", "1.000.000.000.001,00 USD"), "FX money precision bound rejects")
    for currency in ["EUR", "GBP"] {
        try rejects(fxIncome, "Existing foreign security currency requires own original matrix", ctx: ImportContext(accountId: "a", portfolioId: "p", existingSecurities: [Security(id: "old", name: "Existing", currency: currency, isin: "US8552441094")], accountCurrency: "EUR"))
    }
    let existingUSD = parsePDFText(fxIncome, context: ImportContext(accountId: "a", portfolioId: "p", existingSecurities: [Security(id: "old", name: "Existing", currency: "USD", isin: "US8552441094")], accountCurrency: "EUR"))
    try require(existingUSD.errors.isEmpty && existingUSD.securities.isEmpty && existingUSD.transactions.first?.securityId == "old", "Matching USD security reused without changing currency"); count += 1
    try rejects(changed(fxSell, "Kurs : 55,080000 USD", "Kurs : 55,080000 GBP"), "FX sale third security currency rejects")
    try rejects(changed(fxSell, "80 St.", "80 USD"), "FX nominal trade still protected")
    try rejects(changed(fxSell, "4.199,73 EUR", "-4.199,73 EUR"), "FX sale negative proceeds still protected")
    try rejects(fxSell.replacingOccurrences(of: "Verkauf", with: "Kauf"), "FX buy not enabled through sell grammar")
    try rejects(changed(fxSell, "*Fremde Spesen : 0,00 EUR", "*Fremde Spesen : 0,01 EUR"), "Original omitted nonzero fee cannot silently disappear")
    try require(!parsePDFText(fxSell, context: context).warnings.isEmpty, "Original zero-fee omission is visible"); count += 1
    let fxPair = parsePDFText(fxSell, context: context).transactions
    try require(fxPair.count == 2 && fxPair[0].units.map(\.type) == ["GROSS_VALUE", "TAX", "FEE", "FEE"] && fxPair[1].units.isEmpty && fxPair[1].shares == "0" && fxPair[0].crossEntryId == fxPair[1].crossEntryId, "FX sale units only on portfolio; explicit zero fees retained"); count += 1
    let oracle = try JSONSerialization.jsonObject(with: Data(contentsOf: root.appendingPathComponent("reference/fintechgroupbank.pp-0.90.0.json"))) as! [String: Any]
    func exactUnits(_ units: [[String: Any]]) -> [[String]] { units.map { unit in ["type", "currency", "amount", "forexCurrency", "forexAmount", "exchangeRate"].map { unit[$0] as? String ?? "" } } }
    let existingOracle = try JSONSerialization.jsonObject(with: Data(contentsOf: root.appendingPathComponent("reference/fintechgroupbank-existing-fx.pp-0.90.0.json"))) as! [String: Any]
    let existingScenarios = existingOracle["scenarios"] as! [[String: Any]]
    let existingReference = ((existingScenarios[0]["cases"] as! [[String: Any]])[0]["transactions"] as! [[String: Any]])[0]
    try require(exactUnits(originalScaleImportUnits(existingUSD.transactions[0])) == exactUnits(existingReference["units"] as! [[String: Any]]), "Existing USD security has independently checked original FX units"); count += 1
    let roundingOracle = try JSONSerialization.jsonObject(with: Data(contentsOf: root.appendingPathComponent("reference/fintechgroupbank-fx-rounding.pp-0.90.0.json"))) as! [String: Any]
    let allCases = (oracle["cases"] as! [[String: Any]]) + (roundingOracle["cases"] as! [[String: Any]])
    for item in allCases {
        let raw = String(decoding: try Data(contentsOf: root.appendingPathComponent("reference/importers/" + (item["file"] as! String))), as: UTF8.self)
        let native = parsePDFText(raw, context: context).transactions.filter { $0.ownerType == "portfolio" || $0.crossEntryId == nil }
        let expected = item["transactions"] as! [[String: Any]]
        try require(native.count == expected.count, "FinTech exact original row count: " + (item["file"] as! String))
        for (tx, ref) in zip(native, expected) {
            let ex = ref["exDate"] as? String
            try require(NSDecimalNumber(decimal: Decimal(string: tx.amount)! * 100).stringValue == ref["amount"] as? String && tx.currency == ref["currency"] as? String, "FinTech original cash including synthetic rounding")
            try require(tx.note == ref["note"] as? String && tx.exDate == ex.map { $0.count == 16 ? $0 + ":00" : $0 } && exactUnits(originalScaleImportUnits(tx)) == exactUnits(ref["units"] as! [[String: Any]]), "FinTech exact original notes/exDate/all units including zero: " + (item["file"] as! String) + " actual=" + String(describing: exactUnits(originalScaleImportUnits(tx))) + " expected=" + String(describing: exactUnits(ref["units"] as! [[String: Any]])))
        }
    }
    count += 4
    let batch = parsePDFBatch([PDFImportInput(id: "buy", filename: "buy.pdf", text: buy), PDFImportInput(id: "bad", filename: "bad.pdf", text: try changed(buy, "760,09", "760,10"))], context: context)
    try require(!assembleImportBatch(batch, including: ["buy", "bad"]).preview.errors.isEmpty && assembleImportBatch(batch, including: ["buy"]).preview.transactions.count == 2, "FinTech batch failure blocks selected document; explicit exclusion rebuilds valid pair"); count += 1
    return count + (try checkFinTechCashStatements()) + (try checkFinTechPurchaseRefund()) + (try checkFinTechSummaries()) + (try checkFinTechSaleRefunds()) + (try runFinTechRedemptionChecks()) + (try runFinTechCryptoChecks()) + (try runFinTechFundTaxChecks()) + (try runFinTechFractionalSaleChecks()) + (try runFinTechForeignCashIncomeChecks()) + (try runFinTechNegativeDistributionChecks()) + (try runFinTechNominalPurchaseChecks()) + (try runFinTechCorporateIncomeChecks())
}

private func checkFinTechSummaries() throws -> Int {
    let folder = CheckPaths.repository.appendingPathComponent("reference/fintechgroupbank-summary")
    let oracle = try JSONSerialization.jsonObject(with: Data(contentsOf: folder.appendingPathComponent("original.pp-0.90.0.json"))) as! [String: Any]
    let context = ImportContext(accountId: "cash", portfolioId: "depot", accountCurrency: "EUR")
    let unitKeys = ["type", "currency", "amount", "forexCurrency", "forexAmount", "exchangeRate"]
    func units(_ source: [[String: Any]]) -> [[String?]] { source.map { unit in unitKeys.map { unit[$0] as? String } } }
    func input(_ file: String) throws -> String {
        String(decoding: try Data(contentsOf: folder.appendingPathComponent(file)), as: UTF8.self)
    }
    var count = 0
    for example in oracle["cases"] as! [[String: Any]] {
        let file = example["file"] as! String
        let original = example["transactions"] as! [[String: Any]]
        var target = context
        target.accountCurrency = original.first?["currency"] as? String
        let preview = parsePDFText(try input(file), context: target)
        if file == "FlatExDegiroSammelabrechnung11.txt" {
            try require(!original.isEmpty && !preview.errors.isEmpty && preview.transactions.isEmpty && preview.securities.isEmpty,
                        "A rate printed for the purchase cannot supply the missing rate for the separate sale")
            count += 1
            continue
        }
        let native = preview.transactions.filter { $0.ownerType == "portfolio" || $0.crossEntryId == nil }
        try require(preview.errors.isEmpty && native.count == original.count, "Flatex summary \(file): \(preview.errors)")
        count += 1
        for (booking, expected) in zip(native, original) {
            let security = preview.securities.first { $0.id == booking.securityId }
            try require(booking.type == expected["type"] as? String && booking.note == expected["note"] as? String
                && booking.date == (expected["date"] as! String) + ":00" && booking.currency == expected["currency"] as? String
                && Decimal(string: booking.amount).map { $0 * 100 } == Decimal(string: expected["amount"] as! String)
                && Decimal(string: booking.shares).map { $0 * 100_000_000 } == Decimal(string: expected["shares"] as! String)
                && security?.isin == expected["isin"] as? String && security?.wkn == expected["wkn"] as? String
                && security?.currency == expected["securityCurrency"] as? String
                && units(originalScaleImportUnits(booking)) == units(expected["units"] as! [[String: Any]]),
                "Flatex summary ordered financial fields match the original: \(file)")
            count += 1
            if booking.type == "FEES" || booking.type == "TAX_REFUND" {
                let linked = preview.linkedBookingIds(including: [booking.id])
                try require(linked.count == 3 && preview.transactions.filter { linked.contains($0.id) }.map(\.type).sorted() == ["SELL", "SELL", booking.type].sorted(),
                            "The separate summary booking stays linked only to its sale and cash counterpart")
                count += 1
            }
        }
    }
    let sample = try input("FinTechSammelabrechnung01.txt")
    for (printed, changed) in [("6.043,00", "6.043,01"), ("59,4890", "59,5000"), ("Eigene Spesen", "Unknown Charge")] {
        let mutated = sample.replacingOccurrences(of: printed, with: changed)
        let preview = parsePDFText(mutated, context: context)
        try require(mutated != sample && !preview.errors.isEmpty && preview.transactions.isEmpty && preview.securities.isEmpty && preview.atomicBookingGroups == nil,
                    "An inconsistent or unknown position blocks the entire Flatex summary")
        count += 1
    }
    return count
}

private func checkFinTechSaleRefunds() throws -> Int {
    let folder = CheckPaths.repository.appendingPathComponent("reference/fintechgroupbank-sale-refund")
    let oracle = try JSONSerialization.jsonObject(with: Data(contentsOf: folder.appendingPathComponent("original.pp-0.90.0.json"))) as! [String: Any]
    let context = ImportContext(accountId: "cash", portfolioId: "depot", accountCurrency: "EUR")
    var count = 0
    for example in oracle["cases"] as! [[String: Any]] {
        let file = example["file"] as! String
        let raw = String(decoding: try Data(contentsOf: folder.appendingPathComponent(file)), as: UTF8.self)
        let batch = parsePDFBatch([PDFImportInput(id: "sale", filename: file, text: raw)], context: context)
        let preview = assembleImportBatch(batch, including: ["sale"]).preview
        let original = example["transactions"] as! [[String: Any]]
        let rows = preview.transactions.filter { $0.ownerType == "portfolio" || $0.crossEntryId == nil }
        try require(preview.errors.isEmpty && rows.count == original.count && preview.transactions.count == original.count + 1,
                    "Flatex single sale with refund \(file): \(preview.errors)")
        count += 1
        for (booking, expected) in zip(rows, original) {
            let security = preview.securities.first { $0.id == booking.securityId }
            let nativeUnits = originalScaleImportUnits(booking).map { [$0["type"], $0["currency"], $0["amount"]].map { $0 as? String } }
            let originalUnits = (expected["units"] as! [[String: Any]]).map { [$0["type"], $0["currency"], $0["amount"]].map { $0 as? String } }
            try require(booking.type == expected["type"] as? String && booking.date == (expected["date"] as! String) + ":00"
                        && booking.note == expected["note"] as? String && booking.currency == expected["currency"] as? String
                        && Decimal(string: booking.amount).map { $0 * 100 } == Decimal(string: expected["amount"] as! String)
                        && Decimal(string: booking.shares).map { $0 * 100_000_000 } == Decimal(string: expected["shares"] as! String)
                        && security?.isin == expected["isin"] as? String && nativeUnits == originalUnits && booking.units.allSatisfy { $0.forexCurrency == nil },
                        "Flatex single sale matches original financial fields \(file)")
            count += 1
        }
        guard let adjustment = rows.first(where: { $0.type == "TAX_REFUND" || $0.type == "FEES" }) else {
            throw CheckFailure(description: "Missing separate sale adjustment in \(file)")
        }
        try require(preview.linkedBookingIds(including: [adjustment.id]) == Set(preview.transactions.map(\.id)),
                    "Single sale, cash counterpart, refund and any separate fee are selected together")
        count += 1
        if file == "FlatExDegiroVerkauf02.txt" {
            let cash = preview.transactions.filter { $0.ownerType == "account" }
            try require(cash.count == 2 && cash.allSatisfy { $0.units.isEmpty }
                        && cash.reduce(Decimal.zero, { $0 + ($1.type == "SELL" ? 1 : -1) * Decimal(string: $1.amount)! }) == Decimal(string: "-2.42"),
                        "The sale cash less its separate fee reproduces the printed debit without duplicating tax units")
            count += 1
            for (before, after) in [("-2,42 EUR", "-2,43 EUR"), ("9,108000", "9,208000"),
                                    ("0,385884", "0,485884"), ("0,03 EUR", "0,04 EUR")] {
                let malformed = raw.replacingOccurrences(of: before, with: after)
                let rejected = parsePDFText(malformed, context: context)
                try require(malformed != raw && !rejected.errors.isEmpty && rejected.transactions.isEmpty && rejected.securities.isEmpty,
                            "A negative sale settlement requires reconciled price, quantity, tax and net cash")
                count += 1
            }
        }
        if file == "FlatExDegiroVerkauf04.txt" {
            for (before, after) in [("-1,66 EUR", "-1,65 EUR"), ("8,382000", "8,482000"), ("-0,09 EUR", "-0,08 EUR")] {
                let malformed = raw.replacingOccurrences(of: before, with: after)
                let rejected = parsePDFText(malformed, context: context)
                try require(malformed != raw && !rejected.errors.isEmpty && rejected.transactions.isEmpty && rejected.securities.isEmpty,
                            "An inconsistent price, settlement or tax breakdown blocks the entire sale")
                count += 1
            }
        }
    }
    return count
}

private func checkFinTechPurchaseRefund() throws -> Int {
    let folder = CheckPaths.repository.appendingPathComponent("reference/fintechgroupbank-refund")
    let oracle = try JSONSerialization.jsonObject(with: Data(contentsOf: folder.appendingPathComponent("original.pp-0.90.0.json"))) as! [String: Any]
    let raw = try String(contentsOf: folder.appendingPathComponent("FinTechKauf10.txt"), encoding: .utf8)
    let context = ImportContext(accountId: "cash", portfolioId: "depot", accountCurrency: "EUR")
    let batch = parsePDFBatch([PDFImportInput(id: "refund", filename: "purchase.pdf", text: raw)], context: context)
    let preview = assembleImportBatch(batch, including: ["refund"]).preview
    let original = (oracle["cases"] as! [[String: Any]])[0]["transactions"] as! [[String: Any]]
    let rows = preview.transactions.filter { $0.ownerType == "portfolio" || $0.crossEntryId == nil }
    try require(preview.errors.isEmpty && rows.count == original.count && preview.transactions.count == 3, "Flatex purchase and tax refund import together: \(preview.errors)")
    for (tx, expected) in zip(rows, original) {
        try require(tx.type == expected["type"] as? String && tx.date == (expected["date"] as! String) + ":00"
            && tx.currency == expected["currency"] as? String && tx.note == expected["note"] as? String
            && Decimal(string: tx.amount).map { $0 * 100 } == Decimal(string: expected["amount"] as! String)
            && Decimal(string: tx.shares).map { $0 * 100_000_000 } == Decimal(string: expected["shares"] as! String)
            && preview.securities.first(where: { $0.id == tx.securityId })?.isin == expected["isin"] as? String
            && tx.units.isEmpty, "Flatex purchase refund matches original financial and security fields")
    }
    let refund = rows[1]
    try require(preview.linkedBookingIds(including: [refund.id]) == Set(preview.transactions.map(\.id)), "Flatex refund, purchase and cash counterpart are selected as one group")
    let malformed = raw.replacingOccurrences(of: "-399,99", with: "-399,98")
    let bad = parsePDFText(malformed, context: context)
    try require(malformed != raw && !bad.errors.isEmpty && bad.transactions.isEmpty, "Flatex rejects refund with inconsistent settlement")
    let wrongComponent = raw.replacingOccurrences(of: "Kapitalertragsteuer  EUR                -0,01", with: "Kapitalertragsteuer  EUR                -0,02")
    let badTax = parsePDFText(wrongComponent, context: context)
    try require(wrongComponent != raw && !badTax.errors.isEmpty && badTax.transactions.isEmpty, "Flatex rejects refund whose tax components disagree")
    return 4 + rows.count
}

private func checkFinTechCashStatements() throws -> Int {
    let folder = CheckPaths.repository.appendingPathComponent("reference/fintechgroupbank-cash")
    let original = try JSONSerialization.jsonObject(with: Data(contentsOf: folder.appendingPathComponent("original.pp-0.90.0.json"))) as! [String: Any]
    let biw = try JSONSerialization.jsonObject(with: Data(contentsOf: folder.appendingPathComponent("biw.pp-0.90.0.json"))) as! [String: Any]
    let context = ImportContext(accountId: "cash", accountCurrency: "EUR")
    let reconciled: Set<String> = ["FinTechKontoauszug02.txt", "FinTechKontoauszug04.txt", "FinTechKontoauszug05.txt", "FinTechKontoauszug06.txt", "FlatExDegiroKontoauszug09.txt", "FlatExDegiroKontoauszug10.txt", "FlatExDegiroKontoauszug11.txt", "biwAGKontoauszug02.txt"]
    var count = 0
    for item in (original["cases"] as! [[String: Any]]) + (biw["cases"] as! [[String: Any]]) {
        let name = item["file"] as! String
        let raw = String(decoding: try Data(contentsOf: folder.appendingPathComponent(name)), as: UTF8.self)
        let preview = parsePDFText(raw, context: context)
        if !reconciled.contains(name) {
            try require(preview.transactions.isEmpty && preview.errors.contains(where: { $0.contains("do not reconcile") }), "Flatex rejects contradictory statement balances: \(name) \(preview.errors)")
            count += 1; continue
        }
        let rows = item["transactions"] as! [[String: Any]], skips = item["skippedItems"] as! [[String: Any]]
        try require(preview.errors.isEmpty && preview.transactions.count == rows.count && (preview.skippedItems?.count ?? 0) == skips.count, "Flatex cash statement count: \(name) \(preview.errors)")
        for (tx, reference) in zip(preview.transactions, rows) {
            try require(tx.ownerId == "cash" && tx.ownerType == "account" && tx.securityId == nil && tx.units.isEmpty && tx.shares == "0"
                && tx.type == reference["type"] as? String && tx.currency == reference["currency"] as? String
                && tx.date == (reference["date"] as! String) + ":00" && tx.note == reference["note"] as? String
                && Decimal(string: tx.amount).map { $0 * 100 } == Decimal(string: reference["amount"] as! String), "Flatex cash booking equals independent PP result: \(name)")
            count += 1
        }
        for (skip, reference) in zip(preview.skippedItems ?? [], skips) {
            try require(skip.amount == "0" && skip.currency == reference["currency"] as? String
                && skip.date == (reference["date"] as! String) + ":00", "Flatex cash skip retains original values: \(name)")
            count += 1
        }
        try require(preview.warnings.contains(where: { $0.contains("separate securities documents") }), "Flatex cash previews disclose separate trade documents")
        count += 2
    }
    let raw = try String(contentsOf: folder.appendingPathComponent("FinTechKontoauszug02.txt"), encoding: .utf8)
    let variants = [raw.replacingOccurrences(of: "Überweisung", with: "Unknown booking"),
                    raw.replacingOccurrences(of: "15.000,00-", with: "15.000,01-"),
                    raw.replacingOccurrences(of: "15.000,00-", with: "15.000,00+"),
                    raw.replacingOccurrences(of: "Seite 2 von 2", with: "Seite 1 von 2")]
    for broken in variants {
        let p = parsePDFText(broken, context: context)
        try require(broken != raw && !p.errors.isEmpty && p.transactions.isEmpty, "Flatex cash rejects an unknown row, an inconsistent balance/sign, or a repeated page")
        count += 1
    }
    let wrapped = try String(contentsOf: folder.appendingPathComponent("FlatExDegiroKontoauszug09.txt"), encoding: .utf8)
    for (before, after) in [("4.899,04+", "4.899,05+"), ("Seite 2 von 2", "Seite 1 von 2"),
                            ("Lastschrift", "Unknown payment type"), ("150,00+", "150,00-"),
                            ("03.10. 03.10.", "03.09. 03.10.")] {
        let changed = wrapped.replacingOccurrences(of: before, with: after)
        let preview = parsePDFText(changed, context: context)
        try require(changed != wrapped && !preview.errors.isEmpty && preview.transactions.isEmpty && preview.securities.isEmpty,
                    "Wrapped Flatex statement rejects a balance, page, type, sign or period conflict")
        count += 1
    }
    let wrongCurrency = parsePDFText(raw, context: ImportContext(accountId: "cash", accountCurrency: "USD"))
    try require(!wrongCurrency.errors.isEmpty && wrongCurrency.transactions.isEmpty, "Flatex cash rejects a non-EUR destination")
    count += 1
    let legacy = try String(contentsOf: folder.appendingPathComponent("biwAGKontoauszug02.txt"), encoding: .utf8)
    for (before, after) in [("CASH / 0/377366", "Unknown / 0/377366"), ("1.300,00+", "1.300,00-"),
                            ("153,00+", "153,01+"), ("1.147,00-", "1.147,01-"), ("Seite     2 von     2", "Seite     1 von     2")] {
        let changed = legacy.replacingOccurrences(of: before, with: after)
        let rejected = parsePDFText(changed, context: context)
        try require(changed != legacy && !rejected.errors.isEmpty && rejected.transactions.isEmpty && rejected.securities.isEmpty,
                    "The biw cash deposit requires a recognized type, complete pages and reconciled deposit and trade settlement")
        count += 1
    }
    return count
}

struct FinTechCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.fintech"
  static func run() async throws -> Int { try runFinTechChecks() }
}
