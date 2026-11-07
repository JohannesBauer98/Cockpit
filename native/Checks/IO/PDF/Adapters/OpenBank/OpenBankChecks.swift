import Foundation
import PortfolioCore
import PortfolioIO

func runOpenBankChecks() throws -> Int {
    struct Original: Decodable {
        struct Fixture: Decodable {
            struct Entry: Decodable {
                let type: String
                let date: String
                let currency: String
                let amount: String
                let shares: String
                let note: String?
                let isin: String
                let securityCurrency: String
                let securityName: String
                let units: [Unit]
                let failure: String?
            }
            struct Unit: Decodable {}
            let file: String
            let errors: [String]
            let transactions: [Entry]
        }
        let cases: [Fixture]
    }

    let directory = CheckPaths.repository
        .appendingPathComponent("reference/openbanksa")
    let original = try JSONDecoder().decode(
        Original.self, from: Data(contentsOf: directory.appendingPathComponent("original.pp-0.90.0.json")))
    let context = ImportContext(accountId: "cash", portfolioId: "portfolio", accountCurrency: "EUR")
    let locale = Locale(identifier: "en_US_POSIX")
    func scaled(_ value: String, _ factor: Decimal) -> String? {
        Decimal(string: value, locale: locale).map { NSDecimalNumber(decimal: $0 * factor).stringValue }
    }
    func input(_ filename: String) throws -> String {
        String(decoding: try Data(contentsOf: directory.appendingPathComponent(filename)), as: UTF8.self)
    }

    try require(original.cases.map(\.file).sorted() == [
        "Kauf01.txt", "Kauf02.txt", "Verkauf01.txt", "Verkauf02.txt",
    ], "Open Bank: Vollständiges öffentliches Originalinventar")
    var assertions = 1
    for fixture in original.cases {
        let preview = try parsePDFText(input(fixture.file), context: context)
        let trades = preview.transactions.filter { $0.ownerType == "portfolio" }
        let payments = preview.transactions.filter { $0.ownerType == "account" }
        try require(
            fixture.errors.isEmpty && preview.errors.isEmpty && preview.warnings.isEmpty
                && (preview.skippedItems ?? []).isEmpty && preview.source == "Open Bank S.A."
                && trades.count == 1 && payments.count == 1 && preview.securities.count == 1
                && fixture.transactions.count == 1,
            "Open Bank: Originalbeleg \(fixture.file): \(preview.errors)")
        let trade = trades[0], payment = payments[0]
        let security = preview.securities[0], expected = fixture.transactions[0]
        let expectedDate = expected.date.count == 16 ? expected.date + ":00" : expected.date
        try require(
            expected.failure == nil && trade.type == expected.type && trade.date == expectedDate
                && trade.currency == expected.currency && scaled(trade.amount, 100) == expected.amount
                && scaled(trade.shares, 100_000_000) == expected.shares && trade.note == expected.note
                && trade.units.isEmpty && expected.units.isEmpty && trade.exDate == nil
                && security.isin == expected.isin && security.name == expected.securityName
                && security.currency == expected.securityCurrency && trade.securityId == security.id,
            "Open Bank: Originalbuchung, Wertpapier und Nummer \(fixture.file)")
        try require(
            trade.crossEntryId != nil && payment.crossEntryId == trade.crossEntryId
                && trade.ownerId == context.portfolioId && payment.ownerId == context.accountId
                && payment.type == trade.type && payment.amount == trade.amount
                && payment.date == trade.date && payment.currency == trade.currency
                && payment.note == trade.note && payment.securityId == trade.securityId
                && payment.shares == "0" && payment.units.isEmpty,
            "Open Bank: Verbundene Konto-/Depotbuchung \(fixture.file)")

        let document = PortfolioDocument(
            securities: [security], accounts: [Account(id: "cash", name: "Test", currency: "EUR")],
            portfolios: [Portfolio(id: "portfolio", name: "Test", referenceAccountId: "cash")],
            transactions: preview.transactions)
        let restored = try parsePortfolioXML(exportPortfolioXML(document))
        let transactions = restored.transactions
        let originalByID = Dictionary(uniqueKeysWithValues: preview.transactions.map { ($0.id, $0) })
        try require(
            restored.securities.count == 1 && restored.securities[0].name == security.name
                && restored.securities[0].id == security.id && restored.securities[0].isin == security.isin
                && transactions.count == 2 && transactions[0].crossEntryId != nil
                && transactions[0].crossEntryId == transactions[1].crossEntryId
                && transactions.allSatisfy { reread in
                    guard let previous = originalByID[reread.id] else { return false }
                    return reread.ownerId == previous.ownerId && reread.type == previous.type
                        && reread.date == previous.date && scaled(reread.amount, 100) == scaled(previous.amount, 100)
                        && scaled(reread.shares, 100_000_000) == scaled(previous.shares, 100_000_000)
                        && reread.currency == previous.currency && reread.note == previous.note
                        && reread.securityId == previous.securityId
                }, "Open Bank: XML-Rundlauf \(fixture.file)")
        assertions += 4
    }

    let buy = try input("Kauf01.txt")
    let sell = try input("Verkauf01.txt")
    func mutate(_ input: String, _ search: String, _ replacement: String) throws -> String {
        try require(input.contains(search), "Open Bank: Mutationsgrundlage \(search)")
        assertions += 1
        return input.replacingOccurrences(of: search, with: replacement)
    }
    let wrongFee = try mutate(buy, "GESAMTKOSTEN                                  EUR", "GESAMTKOSTEN 0,10 EUR")
    let wrongNet = try mutate(buy, "NETTOBETRAG                             10,00 EUR", "NETTOBETRAG 10,10 EUR")
    let wrongDirection = try mutate(sell, "RÜCKERSTATTUNG", "STORNO")
    let wrongRate = try mutate(buy, "R S :        1,00", "R S :        0,90")
    let otherCurrency = try mutate(buy, "NETTOBETRAG                             10,00 EUR", "NETTOBETRAG 10,00 USD")
    let missingDepot = ImportContext(accountId: "cash", accountCurrency: "EUR")
    let existingUSD = ImportContext(
        accountId: "cash", portfolioId: "portfolio",
        existingSecurities: [Security(id: "existing", name: "Existing", currency: "USD", isin: "IE00BD0NC144")])
    let rejectionCases: [(String, ImportContext)] = [
        (wrongFee, context), (wrongNet, context), (wrongDirection, context),
        (wrongRate, context), (otherCurrency, context), (buy + "\n" + sell, context),
        (buy, missingDepot), (buy, existingUSD),
    ]
    for (raw, target) in rejectionCases {
        let preview = parsePDFText(raw, context: target)
        try require(
            preview.source == "Open Bank S.A." && preview.errors.count == 1
                && preview.transactions.isEmpty && preview.securities.isEmpty,
            "Open Bank: Widersprüchlicher oder unvollständiger Beleg bleibt ungebucht")
        assertions += 1
    }
    let unrelated = try mutate(buy, "VERTRIEBSGESELLSCH. : OPEN BANK, S.A.", "VERTRIEBSGESELLSCH. : ANDERE BANK, S.A.")
    let unidentified = parsePDFText(unrelated + "\nGegenpartei: OPEN BANK, S.A.\n", context: context)
    try require(
        unidentified.source != "Open Bank S.A." && unidentified.transactions.isEmpty,
        "Open Bank: Gegenpartei ohne Absenderzeile reicht für die Erkennung nicht")
    assertions += 1
    let crlf = parsePDFText(buy.replacingOccurrences(of: "\n", with: "\r\n"), context: context)
    try require(crlf.errors.isEmpty && crlf.transactions.count == 2, "Open Bank: CRLF-Beleg")
    assertions += 1
    let batch = parsePDFBatch([
        PDFImportInput(id: "good", filename: "Kauf.pdf", text: buy),
        PDFImportInput(id: "bad", filename: "Fehler.pdf", text: wrongFee),
    ], context: context)
    let withError = assembleImportBatch(batch, including: ["good", "bad"])
    let valid = assembleImportBatch(batch, including: ["good"])
    try require(
        withError.preview.errors.count == 1 && withError.preview.errors[0].hasPrefix("Fehler.pdf:")
            && valid.preview.errors.isEmpty && valid.preview.transactions.count == 2
            && Set(valid.transactionFileIds.values) == ["good"],
        "Open Bank: Fehlerhafte Datei kann im Stapel ausdrücklich abgewählt werden")
    assertions += 1
    return assertions
}

struct OpenBankCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.openbank"
  static func run() async throws -> Int { try runOpenBankChecks() }
}
