import ReferenceCases
import Foundation
import PortfolioCore
import PortfolioIO

func runComdirectChecks() throws -> Int {
    let root = CheckPaths.repository
    let context = ImportContext(accountId: "a", portfolioId: "p", accountCurrency: "EUR")
    func input(_ filename: String, id: String? = nil) throws -> PDFImportInput {
        PDFImportInput(id: id ?? filename, filename: filename, text: try String(contentsOf: ReferenceCase.resolve("reference/importers/" + filename), encoding: .utf8))
    }
    let report = try JSONSerialization.jsonObject(with: Data(contentsOf: ReferenceCase(id: "pdf/comdirect").file("oracle/comdirect-batches"))) as! [String: Any]
    var count = 0
    for scenario in report["scenarios"] as! [[String: Any]] {
        let names = scenario["inputs"] as! [String]
        let inputs = try names.map { try input($0) }, batch = parsePDFBatch(inputs, context: context)
        let selection = assembleImportBatch(batch, including: Set(inputs.map(\.id)))
        let original = scenario["original"] as! [String: Any], originalCase = (original["cases"] as! [[String: Any]])[0]
        try require((originalCase["errors"] as! [String]).isEmpty, "Independent Comdirect batch oracle succeeded")
        try require(selection.preview.errors.isEmpty, "Native Comdirect batch \(names): \(selection.preview.errors)")
        let expected = originalCase["transactions"] as! [[String: Any]]
        let transactions = selection.preview.transactions.filter { $0.ownerType == "portfolio" || $0.crossEntryId == nil }
        try require(transactions.count == expected.count, "Comdirect original multi-document transaction count \(names)")
        for (tx, row) in zip(transactions, expected) {
            try require(row["failure"] as? String == nil && tx.type == row["type"] as? String && tx.currency == row["currency"] as? String, "Comdirect combined type/currency \(names)")
            try require(Decimal(string: tx.amount)! * 100 == Decimal(string: row["amount"] as! String)! && Decimal(string: tx.shares)! * 100000000 == Decimal(string: row["shares"] as! String)!, "Comdirect combined financial amounts \(names)")
            let date = row["date"] as! String
            try require(tx.date == (date.count == 16 ? date + ":00" : date), "Comdirect combined original date \(names)")
            try require(canonicalImportUnits(originalScaleImportUnits(tx)) == canonicalImportUnits(row["units"] as! [[String: Any]]), "Comdirect combined original complete units \(names)")
            let security = selection.preview.securities.first { $0.id == tx.securityId }
            try require(security?.isin == row["isin"] as? String && security?.currency == row["securityCurrency"] as? String, "Comdirect combined security cache identity \(names)")
            try require(selection.transactionSourceFileIds[tx.id] == Set(inputs.map(\.id)), "Comdirect merged transaction retains both files")
        }
        count += 1
        let onlyFirst = assembleImportBatch(batch, including: [inputs[0].id])
        try require(onlyFirst.preview.errors.isEmpty && onlyFirst.preview.transactions == batch.files[0].preview.transactions, "Comdirect excluding partner restores exact original transaction")
        let repeated = assembleImportBatch(batch, including: Set(inputs.map(\.id)))
        try require(repeated.preview.transactions == selection.preview.transactions, "Comdirect reconciliation is selection-idempotent")
        count += 1
    }
    for name in ["Dividende22", "Dividende25", "Dividende27", "SteuerbehandlungVonDividende09", "Kauf05"] {
        let text = try String(contentsOf: ReferenceCase.resolve("reference/import-rejections/comdirect-\(name).txt"), encoding: .utf8)
        try require(!parsePDFText(text, context: context).errors.isEmpty, "Unsafe or zero-tax Comdirect statement remains rejected: \(name)"); count += 1
    }
    let dividend = try input("comdirect-Dividende11.txt"), tax = try input("comdirect-SteuerbehandlungVonDividende11.txt")
    let duplicate = try input(dividend.filename, id: "duplicate")
    let ambiguous = parsePDFBatch([dividend, duplicate, tax], context: context)
    try require(!assembleImportBatch(ambiguous, including: [dividend.id, duplicate.id, tax.id]).preview.errors.isEmpty, "Ambiguous Comdirect main documents block merging"); count += 1
    var mismatch = tax; mismatch.id = "wrong-date"; mismatch.text = tax.text!.replacingOccurrences(of: "19.05.2020", with: "20.05.2020")
    let separated = parsePDFBatch([dividend, mismatch], context: context)
    let notMerged = assembleImportBatch(separated, including: [dividend.id, mismatch.id])
    try require(notMerged.preview.errors.isEmpty && notMerged.preview.transactions.count == 2 && notMerged.transactionSourceFileIds.values.allSatisfy { $0.count == 1 }, "Different Comdirect tax date keeps standalone transactions"); count += 1
    var otherBank = parsePDFBatch([dividend, tax], context: context)
    otherBank.files[1].preview.source = "Commerzbank AG"
    otherBank.files[1].preview.commerzbank = otherBank.files[1].preview.comdirect
    otherBank.files[1].preview.comdirect = nil
    let bankSeparated = assembleImportBatch(otherBank, including: [dividend.id, tax.id])
    try require(bankSeparated.preview.errors.isEmpty && bankSeparated.preview.transactions.count == 2 && bankSeparated.transactionSourceFileIds.values.allSatisfy { $0.count == 1 }, "Matching security/day cannot merge documents from different banks"); count += 1
    for (filename, expectedCash) in [("Verkauf04", "-8.23"), ("VerkaufMitSteuerbehandlung05", "-8.86"), ("VerkaufMitSteuerbehandlung06", "-9.61")] {
        let document = try input("comdirect-" + filename + ".txt")
        let preview = parsePDFText(document.text!, context: context)
        let cash = preview.transactions.filter { $0.ownerType == "account" }.reduce(Decimal.zero) { $0 + Decimal(string: $1.amount)! * ($1.type == "SELL" ? 1 : -1) }
        try require(preview.errors.isEmpty && preview.transactions.count == 3 && cash == Decimal(string: expectedCash)!, "Negative Comdirect sale preserves signed bank debit " + filename); count += 1
    }
    let negative = try input("comdirect-Verkauf04.txt").text!
    let inconsistent = negative.replacingOccurrences(of: "8,23-", with: "8,24-")
    try require(!parsePDFText(inconsistent, context: context).errors.isEmpty, "Negative sale rejects unreconciled one-cent bank debit"); count += 1
    let wrongDirection = negative.replacingOccurrences(of: "Wertpapierverkauf", with: "Wertpapierkauf")
    try require(!parsePDFText(wrongDirection, context: context).errors.isEmpty, "Negative-net fee splitting cannot apply to BUY"); count += 1
    return count
}

struct ComdirectCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.comdirect"
  static func run() async throws -> Int { try runComdirectChecks() }
}
