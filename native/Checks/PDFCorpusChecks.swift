import Foundation
import PortfolioCore
import PortfolioIO

func runNativePDFCorpusChecks() throws -> Int {
    guard ProcessInfo.processInfo.environment["PP_PDF_CORPUS"] == "1" else { return 0 }
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let reports = try JSONSerialization.jsonObject(with: Data(contentsOf: root.appendingPathComponent(".local/oracle/native-pdf-corpus-values.json"))) as! [[String: Any]]
    let context = ImportContext(accountId: "a", portfolioId: "p", baseCurrency: "EUR")
    var checked = 0, skipped = 0, total = 0, mismatches: [String] = [], results: [[String: Any]] = []
    func decimal(_ s: String) -> Decimal { Decimal(string: s, locale: Locale(identifier: "en_US_POSIX"))! }
    func str(_ n: Decimal) -> String { NSDecimalNumber(decimal: n).stringValue }
    func normalized(_ row: [String: Any], strict: Bool = false) -> [String: String] {
        var value: [String: String] = [:]
        for key in ["type", "currency", "amount", "shares", "fees", "taxes", "isin", "securityCurrency", "grossValue", "forexGrossValue", "forexCurrency", "exchangeRate"] { value[key] = row[key] as? String ?? "" }
        if value["isin"] == "" { value["wkn"] = row["wkn"] as? String ?? "" }
        if let rate = value["exchangeRate"], !rate.isEmpty { value["exchangeRate"] = str(decimal(rate)) }
        if let units = row["units"] as? [[String: Any]] { value["units"] = canonicalImportUnits(units) }
        if strict {
            value["note"] = row["note"] as? String ?? ""
            let ex = row["exDate"] as? String ?? ""; value["exDate"] = ex.count == 16 ? ex + ":00" : ex
            if let units = row["units"] as? [[String: Any]] {
                value["units"] = units.map { unit in
                    ["type", "currency", "amount", "forexCurrency", "forexAmount", "exchangeRate"].map { key in
                        let raw = unit[key] as? String ?? ""
                        return key == "exchangeRate" && !raw.isEmpty ? str(decimal(raw)) : raw
                    }.joined(separator: "|")
                }.joined(separator: "/")
            }
        }
        let date = row["date"] as? String ?? ""; value["date"] = date.count == 16 ? date + ":00" : date
        return value
    }
    for report in reports {
        let bank = report["bank"] as! String; var cases: [[String: Any]] = [], matched = 0
        for item in report["cases"] as! [[String: Any]] {
            total += 1
            let file = item["file"] as! String, input = String(decoding: try Data(contentsOf: root.appendingPathComponent("work/pp-0.90.0/name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/\(bank)/\(file)")), as: UTF8.self)
            var fixtureContext = context
            if ["orangebank", "nordaxbankab"].contains(bank) {
                fixtureContext.accountCurrency = "EUR"
                fixtureContext.pdfTransferAccount = Account(id: "b", name: "Gegenkonto", currency: "EUR")
            }
            if ["robinhood", "fidelityinternational", "schwab", "etrade", "firstradesecuritiesinc", "computershare"].contains(bank) { fixtureContext.accountCurrency = "USD" }
            if ["relai", "freiburgerkantonalbank", "thurgauerkantonalbank", "basellandschaftlichekantonalbank", "swisscardaecs", "vzvermoegenszentrumag"].contains(bank) { fixtureContext.accountCurrency = "CHF" }
            if ["avivaplc", "hargreaveslansdownplc", "ajbellsecuritieslimited"].contains(bank) { fixtureContext.accountCurrency = "GBP" }
            if bank == "wealthsimpleInvestmentsInc" { fixtureContext.accountCurrency = "CAD" }
            if ["stakeshopptyltd", "selfwealth", "commsec"].contains(bank) { fixtureContext.accountCurrency = "AUD" }
            if bank == "kfintech" { fixtureContext.accountCurrency = "INR" }
            if ["dekabank", "dzbankgruppe", "sutorbankgmbh"].contains(bank) { fixtureContext.accountCurrency = "EUR" }
            if bank == "sydbankas" { fixtureContext.accountCurrency = "DKK" }
            if bank == "ebase" {
                fixtureContext.accountCurrency = "EUR"
                fixtureContext.currencyAccountIds = ["GBP": "cash-gbp", "USD": "cash-usd"]
            }
            if bank == "raiffeisenbankgruppe" {
                fixtureContext.accountCurrency = ["Dividende13.txt", "Gebuehrenbelastung01.txt", "Kauf07.txt", "Kauf10.txt"].contains(file) ? "CHF" : "EUR"
            }
            if bank == "easybankag" { fixtureContext.accountCurrency = file == "Kauf35.txt" ? "USD" : "EUR" }
            let result = parsePDFText(input, context: fixtureContext)
            if !result.errors.isEmpty { cases.append(["file": file, "status": "unsupported", "errors": result.errors]); continue }
            let strict = ["fintechgroupbank", "deutschebank", "traderepublic"].contains(bank)
            let expected = (item["transactions"] as! [[String: Any]]).map { normalized($0, strict: strict) }
            let actual = result.transactions.filter {
                $0.ownerType == "portfolio" || $0.crossEntryId == nil
                    || $0.type == "TRANSFER_IN" || $0.type == "TRANSFER_OUT"
            }.map { tx -> [String: String] in
                let sec = result.securities.first { $0.id == tx.securityId }, gross = tx.units.first { $0.type == "GROSS_VALUE" }
                var row: [String: Any] = ["type": tx.type, "date": tx.date, "currency": tx.currency, "amount": str(decimal(tx.amount) * 100), "shares": str(decimal(tx.shares) * 100000000), "isin": sec?.isin ?? "", "wkn": sec?.wkn ?? "", "securityCurrency": sec?.currency ?? "", "fees": str(tx.units.filter { $0.type == "FEE" }.reduce(Decimal.zero) { $0 + decimal($1.amount) } * 100), "taxes": str(tx.units.filter { $0.type == "TAX" }.reduce(Decimal.zero) { $0 + decimal($1.amount) } * 100)]
                row["units"] = originalScaleImportUnits(tx); row["note"] = tx.note; row["exDate"] = tx.exDate
                if let gross { row["grossValue"] = str(decimal(gross.amount) * 100); row["forexGrossValue"] = gross.forexAmount.map { str(decimal($0) * 100) }; row["forexCurrency"] = gross.forexCurrency; row["exchangeRate"] = gross.exchangeRate }
                return normalized(row, strict: strict)
            }
            let originalErrors = item["errors"] as! [String], failed = (item["transactions"] as! [[String: Any]]).contains { $0["failure"] as? String != nil }
            if actual != expected || !originalErrors.isEmpty || failed { mismatches.append(bank + "/" + file); cases.append(["file": file, "status": "mismatch", "actual": actual, "expected": expected]); continue }
            let originalSkips = item["skippedItems"] as? [[String: Any]] ?? []
            let nativeSkips = result.skippedItems ?? []
            if !originalSkips.isEmpty || !nativeSkips.isEmpty {
                let sameSkips = originalSkips.count == nativeSkips.count && zip(originalSkips, nativeSkips).allSatisfy { original, native in
                    let date = original["date"] as? String ?? ""
                    return native.date == (date.count == 16 ? date + ":00" : date)
                        && native.currency == original["currency"] as? String
                        && native.isin == original["isin"] as? String
                        && str(decimal(native.amount) * 100) == original["amount"] as? String
                        && str(decimal(native.shares) * 100000000) == original["shares"] as? String
                }
                guard sameSkips, !nativeSkips.isEmpty, !result.warnings.isEmpty else {
                    mismatches.append(bank + "/" + file); cases.append(["file": file, "status": "mismatch", "reason": "Explicit original skipped items differ"]); continue
                }
                if actual.isEmpty {
                    skipped += 1; cases.append(["file": file, "status": "skipped", "reason": nativeSkips[0].reason]); continue
                }
            }
            matched += 1; checked += 1
            var matchedCase: [String: Any] = ["file": file, "status": "matched"]
            if !nativeSkips.isEmpty { matchedCase["skippedItems"] = nativeSkips.count }
            cases.append(matchedCase)
        }
        results.append(["bank": bank, "matched": matched, "skipped": cases.filter { $0["status"] as? String == "skipped" }.count, "total": cases.count, "cases": cases, "originalProvenance": report["provenance"]!])
    }
    let prior = try JSONSerialization.jsonObject(with: Data(contentsOf: root.appendingPathComponent("reference/native-pdf-corpus.comparison.json"))) as! [String: Any]
    let supported = Set(results.flatMap { report -> [String] in let bank = report["bank"] as! String; return (report["cases"] as! [[String: Any]]).filter { ["matched", "skipped"].contains($0["status"] as? String ?? "") }.map { bank + "/" + ($0["file"] as! String) } })
    let previouslySupported = Set((prior["reports"] as! [[String: Any]]).flatMap { report -> [String] in let bank = report["bank"] as! String; return (report["cases"] as! [[String: Any]]).filter { ["matched", "skipped"].contains($0["status"] as? String ?? "") }.map { bank + "/" + ($0["file"] as! String) } })
    let regressions = previouslySupported.subtracting(supported).sorted()
    let summary: [String: Any] = ["passed": mismatches.isEmpty && regressions.isEmpty, "regressions": regressions, "implementation": "Native Swift PortfolioIO", "sourceCommit": "789cbb149c2d891d9c353dbac467a15f91e5890b", "total": total, "matched": checked, "skipped": skipped, "unsupported": total - checked - skipped - mismatches.count, "mismatches": mismatches, "reports": results, "checkedAt": ISO8601DateFormatter().string(from: Date())]
    let data = try JSONSerialization.data(withJSONObject: summary, options: [.prettyPrinted, .sortedKeys])
    try data.write(to: root.appendingPathComponent(".local/oracle/native-pdf-corpus.comparison.json"), options: .atomic)
    try require(mismatches.isEmpty, "Native PDF original mismatches: \(mismatches)")
    try require(regressions.isEmpty, "Native PDF accepted-case regression: \(regressions)")
    try require(checked >= 280, "Native PDF coverage regression: \(checked)/\(total)")
    return checked + skipped
}
