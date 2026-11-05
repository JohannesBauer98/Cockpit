import Foundation
import PortfolioCore
import PortfolioIO

func runNativePDFCorpusChecks() throws -> Int {
    guard ProcessInfo.processInfo.environment["PP_PDF_CORPUS"] == "1" else { return 0 }
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let reports = try JSONSerialization.jsonObject(with: Data(contentsOf: root.appendingPathComponent(".local/oracle/native-pdf-corpus-values.json"))) as! [[String: Any]]
    let context = ImportContext(accountId: "a", portfolioId: "p", baseCurrency: "EUR")
    var checked = 0, total = 0, mismatches: [String] = [], results: [[String: Any]] = []
    func decimal(_ s: String) -> Decimal { Decimal(string: s, locale: Locale(identifier: "en_US_POSIX"))! }
    func str(_ n: Decimal) -> String { NSDecimalNumber(decimal: n).stringValue }
    func normalized(_ row: [String: Any]) -> [String: String] {
        var value: [String: String] = [:]
        for key in ["type", "currency", "amount", "shares", "fees", "taxes", "isin", "securityCurrency", "grossValue", "forexGrossValue", "forexCurrency", "exchangeRate"] { value[key] = row[key] as? String ?? "" }
        if value["isin"] == "" { value["wkn"] = row["wkn"] as? String ?? "" }
        if let rate = value["exchangeRate"], !rate.isEmpty { value["exchangeRate"] = str(decimal(rate)) }
        if let units = row["units"] as? [[String: Any]] { value["units"] = canonicalImportUnits(units) }
        let date = row["date"] as? String ?? ""; value["date"] = date.count == 16 ? date + ":00" : date
        return value
    }
    for report in reports {
        let bank = report["bank"] as! String; var cases: [[String: Any]] = [], matched = 0
        for item in report["cases"] as! [[String: Any]] {
            total += 1
            let file = item["file"] as! String, input = String(decoding: try Data(contentsOf: root.appendingPathComponent("work/pp-0.90.0/name.abuchen.portfolio.tests/src/name/abuchen/portfolio/datatransfer/pdf/\(bank)/\(file)")), as: UTF8.self)
            let result = parsePDFText(input, context: context)
            if !result.errors.isEmpty { cases.append(["file": file, "status": "unsupported", "errors": result.errors]); continue }
            let expected = (item["transactions"] as! [[String: Any]]).map(normalized)
            let actual = result.transactions.filter { $0.ownerType == "portfolio" || $0.crossEntryId == nil }.map { tx -> [String: String] in
                let sec = result.securities.first { $0.id == tx.securityId }, gross = tx.units.first { $0.type == "GROSS_VALUE" }
                var row: [String: Any] = ["type": tx.type, "date": tx.date, "currency": tx.currency, "amount": str(decimal(tx.amount) * 100), "shares": str(decimal(tx.shares) * 100000000), "isin": sec?.isin ?? "", "wkn": sec?.wkn ?? "", "securityCurrency": sec?.currency ?? "", "fees": str(tx.units.filter { $0.type == "FEE" }.reduce(Decimal.zero) { $0 + decimal($1.amount) } * 100), "taxes": str(tx.units.filter { $0.type == "TAX" }.reduce(Decimal.zero) { $0 + decimal($1.amount) } * 100)]
                row["units"] = originalScaleImportUnits(tx)
                if let gross { row["grossValue"] = str(decimal(gross.amount) * 100); row["forexGrossValue"] = gross.forexAmount.map { str(decimal($0) * 100) }; row["forexCurrency"] = gross.forexCurrency; row["exchangeRate"] = gross.exchangeRate }
                return normalized(row)
            }
            let originalErrors = item["errors"] as! [String], failed = (item["transactions"] as! [[String: Any]]).contains { $0["failure"] as? String != nil }
            if actual != expected || !originalErrors.isEmpty || failed { mismatches.append(bank + "/" + file); cases.append(["file": file, "status": "mismatch", "actual": actual, "expected": expected]); continue }
            matched += 1; checked += 1; cases.append(["file": file, "status": "matched"])
        }
        results.append(["bank": bank, "matched": matched, "total": cases.count, "cases": cases, "originalProvenance": report["provenance"]!])
    }
    let prior = try JSONSerialization.jsonObject(with: Data(contentsOf: root.appendingPathComponent("reference/native-pdf-corpus.comparison.json"))) as! [String: Any]
    let supported = Set(results.flatMap { report -> [String] in let bank = report["bank"] as! String; return (report["cases"] as! [[String: Any]]).filter { $0["status"] as? String == "matched" }.map { bank + "/" + ($0["file"] as! String) } })
    let previouslySupported = Set((prior["reports"] as! [[String: Any]]).flatMap { report -> [String] in let bank = report["bank"] as! String; return (report["cases"] as! [[String: Any]]).filter { $0["status"] as? String == "matched" }.map { bank + "/" + ($0["file"] as! String) } })
    let regressions = previouslySupported.subtracting(supported).sorted()
    let summary: [String: Any] = ["passed": mismatches.isEmpty && regressions.isEmpty, "regressions": regressions, "implementation": "Native Swift PortfolioIO", "sourceCommit": "789cbb149c2d891d9c353dbac467a15f91e5890b", "total": total, "matched": checked, "unsupported": total - checked - mismatches.count, "mismatches": mismatches, "reports": results, "checkedAt": ISO8601DateFormatter().string(from: Date())]
    let data = try JSONSerialization.data(withJSONObject: summary, options: [.prettyPrinted, .sortedKeys])
    try data.write(to: root.appendingPathComponent(".local/oracle/native-pdf-corpus.comparison.json"), options: .atomic)
    try require(mismatches.isEmpty, "Native PDF original mismatches: \(mismatches)")
    try require(regressions.isEmpty, "Native PDF accepted-case regression: \(regressions)")
    try require(checked >= 280, "Native PDF coverage regression: \(checked)/\(total)")
    return checked
}
