import Foundation
import PortfolioCore
import PortfolioIO

func runCommerzbankBatchChecks() throws -> Int {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    func input(_ name: String, id: String? = nil) throws -> PDFImportInput {
        let filename = "commerzbank-\(name).txt"
        return PDFImportInput(id: id ?? name, filename: filename, text: try String(contentsOf: root.appendingPathComponent("reference/importers/" + filename), encoding: .utf8))
    }
    func expected(_ suffix: String) throws -> [[String: Any]] {
        let json = try JSONSerialization.jsonObject(with: Data(contentsOf: root.appendingPathComponent("reference/commerzbank-combined-\(suffix).pp-0.90.0.json"))) as! [String: Any]
        return (json["cases"] as! [[String: Any]])[0]["transactions"] as! [[String: Any]]
    }
    func compare(_ selection: ImportBatchSelection, _ rows: [[String: Any]], label: String, identity: Bool = true) throws {
        try require(selection.preview.errors.isEmpty, "Commerzbank combined \(label): \(selection.preview.errors)")
        let actual = selection.preview.transactions.filter { $0.ownerType == "portfolio" || $0.crossEntryId == nil }
        try require(actual.count == rows.count, "Combined original transaction count \(label)")
        for (tx, row) in zip(actual, rows) {
            try require(tx.type == row["type"] as? String && tx.currency == row["currency"] as? String, "Combined original type/currency \(label)")
            try require(Decimal(string: tx.amount)! * 100 == Decimal(string: row["amount"] as! String)! && Decimal(string: tx.shares)! * 100000000 == Decimal(string: row["shares"] as! String)!, "Combined original amount/shares \(label)")
            let date = row["date"] as! String
            try require(tx.date == (date.count == 16 ? date + ":00" : date), "Combined original date \(label)")
            try require(canonicalImportUnits(originalScaleImportUnits(tx)) == canonicalImportUnits(row["units"] as! [[String: Any]]), "Combined original every unit field \(label)")
            if identity {
                let sec = selection.preview.securities.first { $0.id == tx.securityId }
                try require(sec?.isin == row["isin"] as? String && sec?.wkn == row["wkn"] as? String && sec?.currency == row["securityCurrency"] as? String, "Combined original security identity \(label)")
            }
        }
    }
    let context = ImportContext(accountId: "a", portfolioId: "p", accountCurrency: "EUR")
    let sale = try input("Verkauf01"), saleTax = try input("SteuerbehandlungVonVerkauf01"), wrongDate = try input("SteuerbehandlungVonVerkauf02")
    let dividend = try input("Dividende08"), dividendTax = try input("SteuerbehandlungVonDividende08")
    var count = 0
    for (inputs, golden) in [([sale, saleTax], "trade"), ([dividend, dividendTax], "dividend"), ([sale, wrongDate], "mismatch")] {
        let batch = parsePDFBatch(inputs, context: context)
        let selection = assembleImportBatch(batch, including: Set(inputs.map(\.id)))
        try compare(selection, expected(golden), label: golden); count += 1
        if golden != "mismatch" {
            try require(selection.preview.transactions.allSatisfy { selection.transactionSourceFileIds[$0.id] == Set(inputs.map(\.id)) }, "Merged rows retain both source files"); count += 1
            try require(!selection.preview.warnings.contains { $0.contains("Vorsteuerbetrag") || $0.contains("nur zusätzlich") }, "Obsolete single-file warnings removed after complete reconciliation"); count += 1
            let primaryOnly = assembleImportBatch(batch, including: [inputs[0].id])
            try require(primaryOnly.preview.errors.isEmpty && primaryOnly.preview.transactions.map(\.amount) == batch.files[0].preview.transactions.map(\.amount) && primaryOnly.preview.warnings.contains { $0.contains("Vorsteuerbetrag") }, "Excluding tax rebuilds original gross preview"); count += 1
            let taxOnly = assembleImportBatch(batch, including: [inputs[1].id])
            try require(taxOnly.preview.errors.isEmpty && taxOnly.preview.transactions.count == 1 && taxOnly.preview.transactions[0].type == "TAXES" && taxOnly.preview.securities.count == 1, "Excluding primary retains standalone tax and referenced security"); count += 1
            let repeated = assembleImportBatch(batch, including: Set(inputs.map(\.id)))
            try require(repeated.preview.transactions == selection.preview.transactions, "Selection rebuild is idempotent and never applies tax twice"); count += 1
            let reversed = parsePDFBatch(inputs.reversed(), context: context)
            try compare(assembleImportBatch(reversed, including: Set(inputs.map(\.id))), expected(golden == "dividend" ? "dividend-reversed" : golden), label: golden + " reversed", identity: golden == "dividend"); count += 1
        }
    }
    let duplicate = try input("Verkauf01", id: "duplicate")
    let duplicates = parsePDFBatch([sale, duplicate, saleTax], context: context)
    let rejected = assembleImportBatch(duplicates, including: [sale.id, duplicate.id, saleTax.id])
    try require(!rejected.preview.errors.isEmpty && rejected.preview.transactions.count == 5, "Ambiguous duplicate files block instead of copying original first-match behavior"); count += 1
    let originalDuplicate = try expected("duplicate")
    try require(originalDuplicate.count == 2 && originalDuplicate.map { $0["amount"] as! String } == ["141182", "143913"], "Independent PP duplicate golden records the intentional difference"); count += 1
    try compare(assembleImportBatch(duplicates, including: [sale.id, saleTax.id]), expected("trade"), label: "duplicate excluded"); count += 1
    let unrelated = try input("SteuerbehandlungVonDividende07")
    let unrelatedBatch = parsePDFBatch([sale, unrelated], context: context)
    let separate = assembleImportBatch(unrelatedBatch, including: [sale.id, unrelated.id])
    try require(separate.preview.errors.isEmpty && separate.preview.transactions.count == 3 && separate.transactionSourceFileIds.values.allSatisfy { $0.count == 1 }, "Different security remains separately attributed"); count += 1
    let refundSale = try input("Verkauf04"), refund = try input("SteuermitteilungOhneVerkauf01")
    let refundBatch = parsePDFBatch([refundSale, refund], context: context)
    try require(!assembleImportBatch(refundBatch, including: [refundSale.id, refund.id]).preview.errors.isEmpty, "Tax refund is never treated as a positive tax deduction"); count += 1
    var sameFilename = try input("Kauf01"); sameFilename.filename = sale.filename
    let collidingLabels = parsePDFBatch([sale, saleTax, sameFilename], context: context)
    let labeled = assembleImportBatch(collidingLabels, including: [sale.id, saleTax.id, sameFilename.id])
    try require(labeled.preview.errors.isEmpty && labeled.preview.warnings.contains { $0.contains("Vorsteuerbetrag") }, "Equal display filenames cannot clear unmatched document warnings"); count += 1
    return count
}
