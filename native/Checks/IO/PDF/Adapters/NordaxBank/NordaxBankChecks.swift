import Foundation
import PortfolioCore
import PortfolioIO

func runNordaxBankChecks() throws -> Int {
    struct Oracle: Decodable {
        struct Fixture: Decodable {
            struct Row: Decodable {
                let type: String
                let date: String
                let amount: String
                let currency: String
                let shares: String
                let note: String?
                let failure: String?
            }
            let file: String
            let transactions: [Row]
            let errors: [String]
        }
        let cases: [Fixture]
    }
    let reference = CheckPaths.repository
        .appendingPathComponent("reference/nordaxbankab")
    let original = try JSONDecoder().decode(
        Oracle.self, from: Data(contentsOf: reference.appendingPathComponent("original.pp-0.90.0.json")))
    let investment = Account(id: "nordax", name: "Anlagekonto", currency: "EUR")
    let counter = Account(id: "counter", name: "Gegenkonto", currency: "EUR")
    let single = ImportContext(accountId: investment.id, accountCurrency: "EUR")
    let linked = ImportContext(accountId: investment.id, accountCurrency: "EUR", pdfTransferAccount: counter)
    let locale = Locale(identifier: "en_US_POSIX")
    func cents(_ amount: String) -> String? {
        Decimal(string: amount, locale: locale).map { NSDecimalNumber(decimal: $0 * 100).stringValue }
    }
    func input(_ file: String) throws -> String {
        String(decoding: try Data(contentsOf: reference.appendingPathComponent(file)), as: UTF8.self)
    }
    try require(original.cases.map(\.file).sorted() == [
        "AccountStatement01.txt", "AccountStatement02.txt", "AccountStatement03.txt", "AccountStatement04.txt",
    ], "Nordax Bank: vollständiges öffentliches Originalinventar")
    var count = 1
    var transferPairs = 0
    for fixture in original.cases {
        let fixed = fixture.file == "AccountStatement01.txt"
        let native = try parsePDFText(input(fixture.file), context: fixed ? linked : single)
        try require(
            native.source == "Nordax Bank AB" && native.errors.isEmpty && fixture.errors.isEmpty
                && native.securities.isEmpty && (native.skippedItems ?? []).isEmpty
                && native.transactions.count == fixture.transactions.count,
            "Nordax Bank: Originalbeleg \(fixture.file): \(native.errors)")
        count += 1
        for (actual, expected) in zip(native.transactions, fixture.transactions) {
            let date = expected.date.count == 16 ? expected.date + ":00" : expected.date
            let direction = expected.type == "TRANSFER_IN"
            try require(
                expected.failure == nil && actual.type == expected.type && actual.date == date
                    && cents(actual.amount) == expected.amount && actual.currency == expected.currency
                    && actual.shares == expected.shares && actual.note == expected.note
                    && actual.securityId == nil && actual.exDate == nil && actual.units.isEmpty
                    && actual.ownerType == "account" && actual.ownerId == (direction ? counter.id : investment.id),
                "Nordax Bank: Originalbuchung mit Valutadatum und Notiz \(fixture.file), \(date)")
            count += 1
        }
        let pairs = Dictionary(grouping: native.transactions.compactMap { transaction in
            transaction.crossEntryId.map { (cross: $0, transaction: transaction) }
        }) { $0.cross }
        try require(
            pairs.count == (fixed ? 2 : 0) && pairs.values.allSatisfy { group in
                group.map { $0.transaction.type } == ["TRANSFER_OUT", "TRANSFER_IN"]
                    && group[0].transaction.amount == group[1].transaction.amount
            }, "Nordax Bank: Gerichtete, eindeutige Übertragspaare \(fixture.file)")
        count += 1
        transferPairs += pairs.count
        let document = PortfolioDocument(
            accounts: fixed ? [investment, counter] : [investment], transactions: native.transactions)
        let restored = try parsePortfolioXML(exportPortfolioXML(document))
        let reread = Dictionary(uniqueKeysWithValues: restored.transactions.map { ($0.id, $0) })
        try require(
            reread.count == native.transactions.count && native.transactions.allSatisfy { previous in
                guard let next = reread[previous.id] else { return false }
                return previous.ownerId == next.ownerId && previous.type == next.type
                    && cents(previous.amount) == cents(next.amount) && previous.date == next.date
                    && previous.note == next.note
            } && pairs.values.allSatisfy { group in
                let linkIDs = group.compactMap { reread[$0.transaction.id]?.crossEntryId }
                return linkIDs.count == 2 && linkIDs[0] == linkIDs[1]
            }, "Nordax Bank: XML-Rundlauf \(fixture.file)")
        count += 1
        if fixture.file == "AccountStatement04.txt" {
            try require(
                native.warnings.count == 1 && native.warnings[0].contains("Notizzeilen"),
                "Bank Norwegian: PP-Grenze für die dritte Notizzeile ist sichtbar")
            count += 1
        }
    }
    try require(transferPairs == 2, "Nordax Bank: Beide Festgeldüberträge wurden verglichen")
    count += 1

    let fixed = try input("AccountStatement01.txt")
    let norwegian = try input("AccountStatement02.txt")
    let malformed: [(String, String, String, ImportContext)] = [
        (fixed, "403,39 10.403,39", "403,38 10.403,39", linked),
        (fixed, "Seite 2 von 2", "", linked),
        (fixed, "Summe ausländische 0,00", "Summe ausländische 0,01", linked),
        (norwegian, "Zahlung an 2.000,00", "Unbekannte Buchung 2.000,00", single),
        (norwegian, "01.01.2025 Interest", "31.02.2025 Interest", single),
        (norwegian, "Euro (EUR)", "CHF (CHF)", single),
    ]
    for (text, from, to, context) in malformed {
        try require(text.contains(from), "Nordax Bank: Mutationsgrundlage \(from)")
        let rejected = parsePDFText(text.replacingOccurrences(of: from, with: to), context: context)
        try require(
            rejected.source == "Nordax Bank AB" && rejected.errors.count == 1
                && rejected.transactions.isEmpty && rejected.securities.isEmpty,
            "Nordax Bank: Unvollständiger oder widersprüchlicher Beleg bleibt ungebucht")
        count += 2
    }
    for context in [
        single,
        ImportContext(accountId: investment.id, accountCurrency: "EUR", pdfTransferAccount: investment),
        ImportContext(
            accountId: investment.id, accountCurrency: "EUR",
            pdfTransferAccount: Account(id: "usd", name: "USD", currency: "USD")),
    ] {
        let rejected = parsePDFText(fixed, context: context)
        try require(
            rejected.errors.count == 1 && rejected.errors[0].contains("Gegenkonto") && rejected.transactions.isEmpty,
            "Nordax Bank: Fehlendes oder ungültiges Gegenkonto sperrt den ganzen Festgeldbeleg")
        count += 1
    }
    let batch = parsePDFBatch([
        PDFImportInput(id: "fixed", filename: "Festgeld.pdf", text: fixed),
        PDFImportInput(id: "broken", filename: "Fehler.pdf", text: norwegian.replacingOccurrences(of: "Interest 24,40", with: "Unbekannt 24,40")),
    ], context: linked)
    let all = assembleImportBatch(batch, including: ["fixed", "broken"])
    let selected = assembleImportBatch(batch, including: ["fixed"])
    try require(
        all.preview.errors.count == 1 && selected.preview.errors.isEmpty
            && selected.preview.transactions.count == 5
            && Set(selected.transactionFileIds.values) == ["fixed"],
        "Nordax Bank: Stapelauswahl erhält beide Überträge")
    return count + 1
}

struct NordaxBankCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.nordaxbank"
  static func run() async throws -> Int { try runNordaxBankChecks() }
}
