import ReferenceCases
import Foundation
import PortfolioCore
import PortfolioIO

func runC24Checks() throws -> Int {
    struct Oracle: Decodable {
        struct Sample: Decodable {
            struct Entry: Decodable {
                struct Unit: Decodable {
                    let type: String
                    let currency: String
                    let amount: String
                }
                let type: String
                let date: String
                let currency: String
                let amount: String
                let shares: String
                let note: String?
                let units: [Unit]
            }
            let file: String
            let transactions: [Entry]
            let errors: [String]
        }
        let cases: [Sample]
    }
    let folder = ReferenceCase.resolve("reference/c24", isDirectory: true)
    let data = try Data(contentsOf: folder.appendingPathComponent("original.pp-0.90.0.json"))
    let oracle = try JSONDecoder().decode(Oracle.self, from: data)
    let context = ImportContext(accountId: "c24", accountCurrency: "EUR")
    let locale = Locale(identifier: "en_US_POSIX")
    func text(_ name: String) throws -> String {
        String(decoding: try Data(contentsOf: folder.appendingPathComponent(name)), as: UTF8.self)
    }
    func cents(_ amount: String) -> String? {
        Decimal(string: amount, locale: locale).map { NSDecimalNumber(decimal: $0 * 100).stringValue }
    }
    var count = 0
    for sample in oracle.cases {
        let preview = try parsePDFText(text(sample.file), context: context)
        try require(
            sample.errors.isEmpty && preview.errors.isEmpty && preview.warnings.isEmpty
                && preview.source == "C24 Bank GmbH" && preview.securities.isEmpty
                && (preview.skippedItems ?? []).isEmpty
                && preview.transactions.count == sample.transactions.count,
            "C24 Originalbuchungsanzahl \(sample.file): \(preview.errors)")
        count += 1
        for (actual, expected) in zip(preview.transactions, sample.transactions) {
            let date = expected.date.count == 16 ? expected.date + ":00" : expected.date
            let units = zip(actual.units, expected.units).allSatisfy {
                $0.type == $1.type && $0.currency == $1.currency && cents($0.amount) == $1.amount
                    && $0.forexCurrency == nil && $0.forexAmount == nil && $0.exchangeRate == nil
            }
            try require(
                actual.type == expected.type && actual.date == date && actual.currency == expected.currency
                    && cents(actual.amount) == expected.amount && actual.shares == expected.shares
                    && actual.note == expected.note && actual.units.count == expected.units.count && units
                    && actual.ownerType == "account" && actual.ownerId == context.accountId
                    && actual.crossEntryId == nil && actual.securityId == nil && actual.exDate == nil,
                "C24 Originalbuchung \(sample.file): \(actual.note ?? "") / \(expected.note ?? "")")
            count += 1
        }
        let document = PortfolioDocument(
            accounts: [Account(id: context.accountId, name: "Test", currency: "EUR")],
            transactions: preview.transactions)
        let restored = try parsePortfolioXML(exportPortfolioXML(document))
        let actual = restored.transactions.sorted { $0.id < $1.id }
        let expected = document.transactions.sorted { $0.id < $1.id }
        try require(
            actual.count == expected.count && zip(actual, expected).allSatisfy {
                $0.id == $1.id && $0.ownerId == $1.ownerId && $0.type == $1.type
                    && $0.amount == $1.amount && $0.currency == $1.currency && $0.date == $1.date
                    && $0.note == $1.note && $0.units == $1.units
            }, "C24 XML-Rundlauf \(sample.file)")
        count += 1
    }

    let transfer = try text("Kontoauszug01.txt")
    let interest = try text("Kontoauszug02.txt")
    func reject(_ raw: String, _ label: String, target: ImportContext = context) throws {
        let result = parsePDFText(raw, context: target)
        try require(
            !result.errors.isEmpty && result.transactions.isEmpty && result.securities.isEmpty,
            "C24 lehnt \(label) atomar ab")
        count += 1
    }
    let foreignCurrency = transfer.replacingOccurrences(of: "+ 1.115,22 €", with: "+ 1.115,22 $")
    try reject(foreignCurrency, "Fremdwährungszeile im gemischten Beleg")
    try reject(
        transfer.replacingOccurrences(of: "+ 1.115,22 €", with: "+ 1.115,22"), "abgeschnittene Zeile")
    try reject(
        transfer.replacingOccurrences(of: "C24 Bank GmbH", with: "Andere Bank GmbH")
            .replacingOccurrences(of: "Tagesgeld", with: "C24 Bank GmbH"),
        "Gegenpartei als Absender")
    try reject(interest.replacingOccurrences(of: "31.05. 31.05. Steuern", with: "30.05. 30.05. Steuern"), "Steuer ohne taggleiche Zinsgutschrift")
    try reject(
        interest.replacingOccurrences(of: "Steuern - 2,29 €", with: "Steuern + 2,29 €"), "Steuererstattung")
    try reject(
        interest.replacingOccurrences(of: "31.05. 31.05. Zinsen + 1,93 €", with: "31.05. 31.05. Zinsen + 1,93 €\n31.05. 31.05. Zinsen + 1,93 €"),
        "doppelte Zinsgutschrift zum selben Steuerabzug")
    try reject(
        transfer.replacingOccurrences(of: "17.05. 17.05. Überweisung -", with: "17.04. 17.05. Überweisung -"),
        "Buchung außerhalb des Abrechnungsmonats")
    try reject(
        transfer.replacingOccurrences(of: "17.05. 17.05. Überweisung -", with: "17.05.\n17.05. Überweisung -"),
        "aufgeteilte Buchungszeile")
    try reject(
        interest.replacingOccurrences(of: "Steuern - 2,29 €", with: "Steuern Korrektur - 2,29 €"),
        "unbekannten Steuerzeilentyp")
    try reject(transfer + "\n" + transfer, "zusammengesetzten Auszug")
    try reject(transfer, "abweichende Kontowährung", target: ImportContext(accountId: "c24", accountCurrency: "USD"))

    let batch = parsePDFBatch([
        PDFImportInput(id: "valid", filename: "Auszug.pdf", text: transfer),
        PDFImportInput(id: "bad", filename: "Fehler.pdf", text: foreignCurrency),
    ], context: context)
    let both = assembleImportBatch(batch, including: ["valid", "bad"])
    let validOnly = assembleImportBatch(batch, including: ["valid"])
    try require(
        !both.preview.errors.isEmpty && validOnly.preview.errors.isEmpty
            && validOnly.preview.transactions.count == 2
            && Set(validOnly.transactionFileIds.values) == ["valid"],
        "C24 Belegauswahl lässt nur fehlerfreien Auszug zu")
    return count + 1
}

struct C24CheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.c24"
  static func run() async throws -> Int { try runC24Checks() }
}
