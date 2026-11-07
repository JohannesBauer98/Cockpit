import Foundation
import PortfolioCore
import PortfolioIO

func runFinTechFundTaxChecks() throws -> Int {
    let folder = CheckPaths.repository.appendingPathComponent("reference/fintechgroupbank-fund-tax")
    func input(_ name: String) throws -> String { String(decoding: try Data(contentsOf: folder.appendingPathComponent(name)), as: UTF8.self) }
    func json(_ name: String) throws -> [String: Any] {
        try JSONSerialization.jsonObject(with: Data(contentsOf: folder.appendingPathComponent(name))) as! [String: Any]
    }
    let context = ImportContext(accountId: "cash", portfolioId: "depot", accountCurrency: "EUR")
    let keys = ["type", "currency", "amount", "forexCurrency", "forexAmount", "exchangeRate"]
    func units(_ values: [[String: Any]]) -> [[String?]] { values.map { value in keys.map { value[$0] as? String } } }
    let original = try json("original.pp-0.90.0.json")
    var count = 0
    for example in original["cases"] as! [[String: Any]] {
        let file = example["file"] as! String
        let preview = parsePDFText(try input(file), context: context)
        let expected = example["transactions"] as! [[String: Any]]
        try require(preview.errors.isEmpty && preview.transactions.count == expected.count, "Flatex fund tax original count: \(file) \(preview.errors)")
        count += 1
        for (booking, recorded) in zip(preview.transactions, expected) {
            let security = preview.securities.first { $0.id == booking.securityId }
            try require(booking.type == recorded["type"] as? String && booking.currency == recorded["currency"] as? String
                && booking.date == (recorded["date"] as! String) + ":00" && booking.note == recorded["note"] as? String
                && booking.exDate == nil
                && Decimal(string: booking.amount).map { $0 * 100 } == Decimal(string: recorded["amount"] as! String)
                && Decimal(string: booking.shares).map { $0 * 100_000_000 } == Decimal(string: recorded["shares"] as! String)
                && security?.isin == recorded["isin"] as? String && security?.wkn == recorded["wkn"] as? String
                && security?.currency == recorded["securityCurrency"] as? String
                && units(originalScaleImportUnits(booking)) == units(recorded["units"] as! [[String: Any]]),
                "Flatex fund tax exact original fields and units: \(file)")
            count += 1
        }
        if ["FlatExDegiroDividende05.txt", "FlatExDegiroDividende06.txt"].contains(file) {
            try require(preview.warnings.contains { $0.contains("non-cash accumulation gross of -") },
                        "The printed negative accumulation gross is visible alongside the original note magnitude")
            count += 1
        }
    }
    let existing = try json("existing.pp-0.90.0.json")
    for scenario in existing["scenarios"] as! [[String: Any]] {
        let identity = (scenario["provenance"] as! [String: Any])["existingSecurity"] as! [String: String]
        var target = context
        target.existingSecurities = [Security(id: "existing", name: "Keep existing", currency: identity["currency"]!, isin: identity["isin"])]
        for example in scenario["cases"] as! [[String: Any]] {
            let preview = parsePDFText(try input(example["file"] as! String), context: target)
            let recorded = (example["transactions"] as! [[String: Any]])[0]
            try require(preview.errors.isEmpty && preview.securities.isEmpty && preview.transactions.count == 1
                        && preview.transactions[0].securityId == "existing"
                        && units(originalScaleImportUnits(preview.transactions[0])) == units(recorded["units"] as! [[String: Any]]),
                        "The accumulation tax preserves the original existing-security currency behavior")
            count += 1
        }
    }
    let accumulation = try input("FlatExDegiroDividende01.txt")
    for (before, after) in [("-15,24 EUR", "-15,25 EUR"), ("0,4666 USD", "0,5666 USD"),
                            ("1,156200", "0,000000"), ("*Einbeh. Steuer", "Unknown charge"),
                            ("08.10.2021", "30.02.2021")] {
        let changed = accumulation.replacingOccurrences(of: before, with: after)
        let preview = parsePDFText(changed, context: context)
        try require(changed != accumulation && !preview.errors.isEmpty && preview.transactions.isEmpty && preview.securities.isEmpty,
                    "Accumulation tax rejects contradictory amounts, quantities, rates, labels or dates")
        count += 1
    }
    let advance = try input("FlatExVorabpauschale01.txt")
    for (before, after) in [("4,69 EUR", "4,70 EUR"), ("4,45 EUR", "4,46 EUR"),
                            ("0,24 EUR", "0,25 EUR"), ("Buchungsdatum", "Unknown date"),
                            ("Kirchensteuer", "Missing component")] {
        let changed = advance.replacingOccurrences(of: before, with: after)
        let preview = parsePDFText(changed, context: context)
        try require(changed != advance && !preview.errors.isEmpty && preview.transactions.isEmpty && preview.securities.isEmpty,
                    "Advance tax requires its dated cash debit and full tax breakdown")
        count += 1
    }
    for source in [accumulation, advance] {
        let preview = parsePDFText(source + "\nUnknown charge 1,00 EUR\n", context: context)
        try require(!preview.errors.isEmpty && preview.transactions.isEmpty && preview.securities.isEmpty,
                    "Fund tax imports reject an additional unrecognized monetary field atomically")
        count += 1
    }
    for example in try json("zero.pp-0.90.0.json")["cases"] as! [[String: Any]] {
        let file = example["file"] as! String
        let source = try input(file)
        let recorded = (example["skippedItems"] as! [[String: Any]])[0]
        let preview = parsePDFText(source, context: context)
        let skip = preview.skippedItems?.first
        try require(preview.errors.isEmpty && preview.transactions.isEmpty && preview.securities.isEmpty
                    && preview.skippedItems?.count == 1 && !preview.warnings.isEmpty
                    && skip?.date == (recorded["date"] as! String) + ":00"
                    && skip?.isin == recorded["isin"] as? String && skip?.currency == recorded["currency"] as? String
                    && skip?.amount == "0" && Decimal(string: skip!.shares).map { $0 * 100_000_000 } == Decimal(string: recorded["shares"] as! String),
                    "Zero Flatex advance tax retains the exact original skip without creating a security: \(file)")
        count += 1
        for (before, after) in [("Kapitalertragsteuer                  0,00 EUR", "Kapitalertragsteuer                  0,01 EUR"),
                                ("Kirchensteuer", "Missing component"),
                                ("Buchungsdatum", "Unknown date")] {
            let changed = source.replacingOccurrences(of: before, with: after)
            let rejected = parsePDFText(changed, context: context)
            try require(changed != source && !rejected.errors.isEmpty && rejected.transactions.isEmpty
                        && rejected.securities.isEmpty && (rejected.skippedItems ?? []).isEmpty,
                        "Zero tax does not bypass missing or contradictory tax evidence")
            count += 1
        }
        let batch = parsePDFBatch([PDFImportInput(id: "zero", filename: file, text: source),
                                   PDFImportInput(id: "paid", filename: "advance.txt", text: advance)], context: context)
        let selected = assembleImportBatch(batch, including: ["zero", "paid"]).preview
        try require(selected.errors.isEmpty && selected.transactions.count == 1 && selected.securities.count == 1
                    && selected.skippedItems?.count == 1 && selected.skippedItems?[0].sourceFileId == "zero"
                    && selected.transactions[0].type == "TAXES" && selected.transactions[0].amount == "4.69",
                    "An explicitly skipped zero-tax document does not block or add orphan securities to a paid-tax batch")
        count += 1
    }
    return count
}
