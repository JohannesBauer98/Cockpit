import ReferenceCases
import Foundation
import PortfolioCore
import PortfolioIO

func runBank11Checks() throws -> Int {
    struct Oracle: Decodable {
        struct Sample: Decodable {
            struct Row: Decodable {
                let type: String
                let date: String
                let currency: String
                let amount: String
                let shares: String
                let note: String?
                let units: [Unit]
                struct Unit: Decodable { let type: String }
            }
            let file: String
            let transactions: [Row]
            let errors: [String]
        }
        let cases: [Sample]
    }
    let folder = ReferenceCase.resolve("reference/bank11", isDirectory: true)
    let oracle = try JSONDecoder().decode(
        Oracle.self, from: Data(contentsOf: folder.appendingPathComponent("original.pp-0.90.0.json")))
    let context = ImportContext(accountId: "bank11", accountCurrency: "EUR")
    let locale = Locale(identifier: "en_US_POSIX")
    func text(_ name: String) throws -> String {
        String(decoding: try Data(contentsOf: folder.appendingPathComponent(name)), as: UTF8.self)
    }
    var count = 0
    for sample in oracle.cases {
        let preview = try parsePDFText(text(sample.file), context: context)
        try require(
            sample.errors.isEmpty && preview.errors.isEmpty && preview.warnings.isEmpty
                && preview.source == "Bank11 für Privatkunden und Handel GmbH"
                && preview.securities.isEmpty && (preview.skippedItems ?? []).isEmpty
                && preview.transactions.count == sample.transactions.count,
            "Bank11 Buchungsanzahl \(sample.file): \(preview.errors)")
        count += 1
        for (actual, expected) in zip(preview.transactions, sample.transactions) {
            let date = expected.date.count == 16 ? expected.date + ":00" : expected.date
            let cents = Decimal(string: actual.amount, locale: locale).map {
                NSDecimalNumber(decimal: $0 * 100).stringValue
            }
            try require(
                actual.type == expected.type && actual.date == date && actual.currency == expected.currency
                    && cents == expected.amount && actual.shares == expected.shares
                    && actual.note == expected.note && actual.units.isEmpty && expected.units.isEmpty
                    && actual.ownerType == "account" && actual.ownerId == context.accountId
                    && actual.crossEntryId == nil && actual.securityId == nil && actual.exDate == nil,
                "Bank11 Originalbuchung \(sample.file): \(actual.date)")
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
            }, "Bank11 XML-Rundlauf \(sample.file)")
        count += 1
    }

    let statement = try text("Kontoauszug01.txt")
    func reject(_ raw: String, _ label: String, target: ImportContext = context) throws {
        let result = parsePDFText(raw, context: target)
        try require(
            !result.errors.isEmpty && result.transactions.isEmpty && result.securities.isEmpty,
            "Bank11 lehnt \(label) atomar ab")
        count += 1
    }
    let inconsistent = statement.replacingOccurrences(of: "22.402,66 H", with: "22.402,67 H")
    try reject(inconsistent, "abweichenden Endsaldo")
    try reject(
        statement.replacingOccurrences(of: "22.402,66 H", with: "-22.402,66 H"),
        "widersprüchliches Saldo-Vorzeichen")
    try reject(
        statement.components(separatedBy: .newlines)
            .filter { !$0.hasPrefix("19.10. 19.10.") }.joined(separator: "\n"),
        "fehlende Buchungszeile")
    try reject(
        statement.replacingOccurrences(of: "18.500,00 H", with: "18.500,00 S"),
        "Gutschrift im Soll")
    try reject(
        statement.replacingOccurrences(of: "18.500,00 H", with: "18.500,00"),
        "abgeschnittene Buchung")
    try reject(
        statement.replacingOccurrences(of: "21.11. 21.11. Umbuchung", with: "21.11. 21.11. Unbekannt"),
        "unbekannte Buchungsart")
    try reject(
        statement.replacingOccurrences(of: "EUR-Konto Kontonummer", with: "USD-Konto Kontonummer"),
        "Fremdwährungsauszug")
    try reject(statement + "\n" + statement, "zusammengesetzten Auszug")
    try reject(
        statement.replacingOccurrences(of: "Bank11 für Privatkunden und Handel GmbH", with: "Andere Bank"),
        "Auszug ohne Bankkennung")
    try reject(
        statement, "abweichende Zielwährung",
        target: ImportContext(accountId: context.accountId, accountCurrency: "USD"))

    let batch = parsePDFBatch([
        PDFImportInput(id: "valid", filename: "Auszug.pdf", text: statement),
        PDFImportInput(id: "bad", filename: "Fehler.pdf", text: inconsistent),
    ], context: context)
    let both = assembleImportBatch(batch, including: ["valid", "bad"])
    let valid = assembleImportBatch(batch, including: ["valid"])
    try require(
        !both.preview.errors.isEmpty && valid.preview.errors.isEmpty
            && valid.preview.transactions.count == 14 && Set(valid.transactionFileIds.values) == ["valid"],
        "Bank11 fehlerfreier Auszug bleibt im Stapel einzeln auswählbar")
    return count + 1
}

struct Bank11CheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.pdf.bank11"
  static func run() async throws -> Int { try runBank11Checks() }
}
