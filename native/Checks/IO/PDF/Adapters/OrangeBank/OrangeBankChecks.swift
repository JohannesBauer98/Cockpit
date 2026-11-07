import Foundation
import PortfolioCore
import PortfolioIO

func runOrangeBankChecks() throws -> Int {
    struct Oracle: Decodable {
        struct Fixture: Decodable {
            struct Entry: Decodable {
                let type: String
                let currency: String
                let amount: String
                let shares: String
                let date: String
                let note: String?
                let failure: String?
            }
            let file: String
            let transactions: [Entry]
            let errors: [String]
        }
        let cases: [Fixture]
    }
    let directory = CheckPaths.repository
        .appendingPathComponent("reference/orangebank")
    let expected = try JSONDecoder().decode(
        Oracle.self, from: Data(contentsOf: directory.appendingPathComponent("original.pp-0.90.0.json")))
    try require(expected.cases.count == 1 && expected.cases[0].file == "Kontoauszug01.txt",
                "Orange Bank: Öffentliches Originalinventar")
    let fixture = expected.cases[0]
    let input = String(decoding: try Data(contentsOf: directory.appendingPathComponent(fixture.file)), as: UTF8.self)
    let investment = Account(id: "term", name: "Anlagekonto", currency: "EUR")
    let settlement = Account(id: "cash", name: "Gegenkonto", currency: "EUR")
    let context = ImportContext(accountId: investment.id, accountCurrency: "EUR", pdfTransferAccount: settlement)
    let locale = Locale(identifier: "en_US_POSIX")
    func cents(_ amount: String) -> String? {
        Decimal(string: amount, locale: locale).map { NSDecimalNumber(decimal: $0 * 100).stringValue }
    }
    let preview = parsePDFText(input, context: context)
    try require(
        preview.source == "Orange Bank" && preview.errors.isEmpty && fixture.errors.isEmpty
            && preview.warnings.isEmpty && preview.securities.isEmpty && (preview.skippedItems ?? []).isEmpty
            && preview.transactions.count == 5 && fixture.transactions.count == 5,
        "Orange Bank: Ein Originalzins und zwei Überträge: \(preview.errors)")
    var count = 2
    for (actual, original) in zip(preview.transactions, fixture.transactions) {
        let date = original.date.count == 16 ? original.date + ":00" : original.date
        let destination = original.type == "TRANSFER_IN"
        try require(
            original.failure == nil && actual.date == date && actual.type == original.type
                && cents(actual.amount) == original.amount && actual.currency == original.currency
                && actual.shares == original.shares && actual.note == original.note
                && actual.securityId == nil && actual.exDate == nil && actual.units.isEmpty
                && actual.ownerType == "account" && actual.ownerId == (destination ? settlement.id : investment.id)
                && (actual.crossEntryId == nil) == (actual.type == "INTEREST"),
            "Orange Bank: Originalbuchung \(date) \(original.type)")
        count += 1
    }
    let pairGroups = Dictionary(grouping: preview.transactions.compactMap { transaction in
        transaction.crossEntryId.map { (cross: $0, transaction: transaction) }
    }) { $0.cross }
    try require(
        pairGroups.count == 2 && pairGroups.values.allSatisfy { pair in
            pair.map(\.transaction.type) == ["TRANSFER_OUT", "TRANSFER_IN"]
                && pair[0].transaction.amount == pair[1].transaction.amount
        }, "Orange Bank: Gegenbuchungen gehören zu genau zwei verschiedenen Überträgen")
    count += 1
    let document = PortfolioDocument(accounts: [investment, settlement], transactions: preview.transactions)
    let reread = try parsePortfolioXML(exportPortfolioXML(document))
    let byID = Dictionary(uniqueKeysWithValues: reread.transactions.map { ($0.id, $0) })
    try require(
        byID.count == 5 && preview.transactions.allSatisfy { previous in
            guard let current = byID[previous.id] else { return false }
            return current.type == previous.type && current.date == previous.date
                && current.ownerId == previous.ownerId && current.currency == previous.currency
                && cents(current.amount) == cents(previous.amount)
        } && pairGroups.values.allSatisfy { group in
            let ids = group.compactMap { byID[$0.transaction.id]?.crossEntryId }
            return ids.count == 2 && ids[0] == ids[1]
        }, "Orange Bank: Beide Überträge bleiben im XML-Rundlauf verbunden")
    count += 1

    let rejectedTargets = [
        ImportContext(accountId: investment.id, accountCurrency: "EUR"),
        ImportContext(accountId: investment.id, accountCurrency: "EUR", pdfTransferAccount: investment),
        ImportContext(
            accountId: investment.id, accountCurrency: "EUR",
            pdfTransferAccount: Account(id: "usd", name: "USD", currency: "USD")),
        ImportContext(accountId: investment.id, pdfTransferAccount: settlement),
        ImportContext(accountId: investment.id, accountCurrency: "USD", pdfTransferAccount: settlement),
    ]
    for target in rejectedTargets {
        let bad = parsePDFText(input, context: target)
        try require(
            bad.source == "Orange Bank" && bad.errors.count == 1 && bad.transactions.isEmpty
                && bad.securities.isEmpty && bad.errors[0].contains("konto"),
            "Orange Bank: Fehlendes, gleiches oder falsch lautendes Konto sperrt den ganzen Beleg")
        count += 1
    }
    for (search, replacement) in [
        ("Zinsbuchung 150,83 5.150,83", "Zinsbuchung 150,82 5.150,83"),
        ("Summe Auszahlungen 5.150,83", "Summe Auszahlungen 5.150,84"),
        ("Summe gebuchter Zinsertrag 150,83", "Summe gebuchter Zinsertrag 150,84"),
        ("12.03.2024 Rückzahlung des", "12.03.2024 Unbekannte Buchung"),
        ("Summe ausländische 0,00", "Summe ausländische 1,00"),
        ("Seite 1 von 1", "Seite 1 von 2"),
    ] {
        try require(input.contains(search), "Orange Bank: Mutationsgrundlage \(search)")
        let changed = parsePDFText(input.replacingOccurrences(of: search, with: replacement), context: context)
        try require(
            changed.source == "Orange Bank" && changed.errors.count == 1 && changed.transactions.isEmpty,
            "Orange Bank: Widersprüchlicher Beleg bleibt vollständig ungebucht")
        count += 2
    }
    let batch = parsePDFBatch([
        PDFImportInput(id: "original", filename: "Auszug.pdf", text: input),
        PDFImportInput(id: "broken", filename: "Fehler.pdf", text: input.replacingOccurrences(of: "Seite 1 von 1", with: "Seite 1 von 2")),
    ], context: context)
    let blocked = assembleImportBatch(batch, including: ["original", "broken"])
    let selected = assembleImportBatch(batch, including: ["original"])
    try require(
        blocked.preview.errors.count == 1 && blocked.preview.errors[0].hasPrefix("Fehler.pdf:")
            && selected.preview.errors.isEmpty && selected.preview.transactions.count == 5
            && Set(selected.transactionFileIds.values) == ["original"],
        "Orange Bank: Dateiauswahl erhält die beiden Übertragspaare")
    return count + 1
}

struct OrangeBankCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.orangebank"
  static func run() async throws -> Int { try runOrangeBankChecks() }
}
